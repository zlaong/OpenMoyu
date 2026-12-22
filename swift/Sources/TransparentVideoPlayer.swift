import Foundation
import AppKit
import AVFoundation
import Metal
import QuartzCore
import CoreVideo

/// 自定义透明视频播放器：AVAssetReader 解码 HEVC-alpha → IOSurface 零拷贝 → Metal 直接画到 CAMetalLayer。
/// 替代 AVPlayerLayer，避免 AVPlayer 调度与 CoreAnimation/vImage 的透明视频合成开销。
final class TransparentVideoPlayer: NSObject {
    let layer: CAMetalLayer
    var onActiveChange: ((Bool) -> Void)?

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private var textureCache: CVMetalTextureCache?

    private let decodeQueue = DispatchQueue(label: "com.zlaong.openmoyu.video.decode", qos: .userInteractive)
    private let cond = NSCondition()
    private var frames: [(buffer: CVPixelBuffer, time: Double)] = []
    private var pending: CVPixelBuffer?

    private var gen: Int = 0
    private var loopFlag = false
    private var duration: Double = 0
    private var clockStart: CFTimeInterval = 0
    private var clockStarted = false
    private var lastConsumedTime: Double = 0
    private var decodeDone = false
    private var paused = false
    private var active = false
    private var onEnded: (() -> Void)?

    private let maxQueuedFrames = 3
    private var cropRect = SIMD4<Float>(0, 0, 1, 1)

    override init() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            fatalError("Metal unavailable")
        }
        self.device = device
        self.commandQueue = queue
        let src = """
        #include <metal_stdlib>
        using namespace metal;
        struct VOut { float4 pos [[position]]; float2 uv; };
        vertex VOut vmain(uint vid [[vertex_id]], constant float4 &uvr [[buffer(0)]]) {
            float2 p[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };
            float2 t[4] = { float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0) };
            VOut o;
            o.pos = float4(p[vid], 0.0, 1.0);
            o.uv = float2(uvr.x + t[vid].x * uvr.z, uvr.y + t[vid].y * uvr.w);
            return o;
        }
        fragment float4 fmain(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]]) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            return tex.sample(s, in.uv);
        }
        """
        let library = try! device.makeLibrary(source: src, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "vmain")
        desc.fragmentFunction = library.makeFunction(name: "fmain")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        self.pipeline = try! device.makeRenderPipelineState(descriptor: desc)

        let l = CAMetalLayer()
        l.device = device
        l.pixelFormat = .bgra8Unorm
        l.framebufferOnly = true
        l.isOpaque = false
        l.backgroundColor = NSColor.clear.cgColor
        l.contentsGravity = .resize
        l.maximumDrawableCount = 3
        l.presentsWithTransaction = false
        l.allowsNextDrawableTimeout = true
        self.layer = l
        super.init()
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
    }

    func updateLayout(bounds: CGRect, scale: CGFloat, crop: CGRect) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let cx = max(0, min(1, crop.minX))
        let cy = max(0, min(1, crop.minY))
        let c = CGRect(
            origin: CGPoint(x: cx, y: cy),
            size: CGSize(width: max(0.01, min(1 - cx, crop.width)),
                         height: max(0.01, min(1 - cy, crop.height)))
        )
        cropRect = SIMD4<Float>(Float(c.minX), Float(c.minY), Float(c.width), Float(c.height))
        // crop 以左上角为原点；CALayer 坐标原点在左下角
        let frame = CGRect(
            origin: CGPoint(x: bounds.minX + c.minX * bounds.width,
                            y: bounds.minY + (1 - c.maxY) * bounds.height),
            size: CGSize(width: c.width * bounds.width,
                         height: c.height * bounds.height)
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = frame
        layer.contentsScale = scale
        let w = max(1, Int((frame.width * scale).rounded()))
        let h = max(1, Int((frame.height * scale).rounded()))
        if Int(layer.drawableSize.width) != w || Int(layer.drawableSize.height) != h {
            layer.drawableSize = CGSize(width: w, height: h)
        }
        CATransaction.commit()
    }

    func play(url: URL, loop: Bool, onEnded: @escaping () -> Void) {
        cond.lock()
        gen += 1
        let g = gen
        frames.removeAll()
        pending = nil
        loopFlag = loop
        duration = 0
        clockStart = 0
        clockStarted = false
        lastConsumedTime = 0
        decodeDone = false
        paused = false
        active = true
        self.onEnded = onEnded
        cond.broadcast()
        cond.unlock()
        onActiveChange?(true)
        decodeQueue.async { [weak self] in
            self?.decodeLoop(url: url, loop: loop, gen: g)
        }
    }

    func pause() {
        cond.lock()
        paused = true
        cond.unlock()
        onActiveChange?(false)
    }

    func resume() {
        cond.lock()
        let shouldRun = active && !decodeDone
        paused = false
        cond.unlock()
        if shouldRun { onActiveChange?(true) }
    }

    func stop() {
        cond.lock()
        gen += 1
        frames.removeAll()
        pending = nil
        active = false
        paused = true
        onEnded = nil
        cond.broadcast()
        cond.unlock()
        onActiveChange?(false)
    }

    private func isCurrent(_ g: Int) -> Bool {
        cond.lock()
        let ok = (g == gen)
        cond.unlock()
        return ok
    }

    private func finishDecode(gen g: Int) {
        cond.lock()
        if gen == g { decodeDone = true; cond.broadcast() }
        cond.unlock()
    }

    private func enqueue(_ pb: CVPixelBuffer, time: Double, gen g: Int) -> Bool {
        cond.lock()
        defer { cond.unlock() }
        while frames.count >= maxQueuedFrames {
            if gen != g { return false }
            cond.wait(until: Date().addingTimeInterval(0.05))
        }
        if gen != g { return false }
        frames.append((pb, time))
        cond.broadcast()
        return true
    }

    private func decodeLoop(url: URL, loop: Bool, gen g: Int) {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else {
            finishDecode(gen: g)
            return
        }
        var clipDuration = CMTimeGetSeconds(track.timeRange.duration)
        if !(clipDuration.isFinite && clipDuration > 0) {
            clipDuration = CMTimeGetSeconds(asset.duration)
        }
        if !(clipDuration.isFinite && clipDuration > 0) { clipDuration = 0 }
        cond.lock()
        if gen == g { duration = clipDuration }
        cond.unlock()

        var baseTime = 0.0
        while true {
            if !isCurrent(g) { return }
            do {
                let reader = try AVAssetReader(asset: asset)
                let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ])
                output.alwaysCopiesSampleData = false
                guard reader.canAdd(output) else { finishDecode(gen: g); return }
                reader.add(output)
                guard reader.startReading() else { finishDecode(gen: g); return }
                var firstPTS: Double?
                var lastRel = baseTime
                while true {
                    if !isCurrent(g) { reader.cancelReading(); return }
                    guard let sample = output.copyNextSampleBuffer() else { break }
                    guard let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
                    var pts = CMTimeGetSeconds(CMSampleBufferGetOutputPresentationTimeStamp(sample))
                    if !pts.isFinite {
                        pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
                    }
                    if firstPTS == nil { firstPTS = pts.isFinite ? pts : 0 }
                    let rel = baseTime + ((pts.isFinite ? pts : (firstPTS ?? 0)) - (firstPTS ?? 0))
                    lastRel = max(lastRel, rel)
                    if !enqueue(pb, time: rel, gen: g) {
                        reader.cancelReading()
                        return
                    }
                }
                if !loop {
                    finishDecode(gen: g)
                    return
                }
                let step = clipDuration > 0 ? clipDuration : max(0.04, lastRel - baseTime + 1.0 / 24.0)
                baseTime += step
            } catch {
                finishDecode(gen: g)
                return
            }
        }
    }

    func tick() {
        cond.lock()
        if paused || !active || gen == 0 {
            cond.unlock()
            return
        }
        let now = CACurrentMediaTime()
        if !clockStarted {
            if frames.isEmpty { cond.unlock(); return }
            clockStarted = true
            clockStart = now
        }
        let elapsed = now - clockStart
        // 落后时直接丢弃过期帧，只保留最新应显示的帧
        while frames.count >= 2 && frames[1].time <= elapsed + 0.001 {
            frames.removeFirst()
        }
        var toDraw = pending
        if toDraw == nil, let f = frames.first, f.time <= elapsed + 0.004 {
            pending = f.buffer
            frames.removeFirst()
            lastConsumedTime = f.time
            cond.broadcast()
            toDraw = f.buffer
        }
        var shouldEnd = false
        if !loopFlag && decodeDone && frames.isEmpty && pending == nil {
            let endAt = duration > 0 ? duration : lastConsumedTime + 0.05
            if elapsed >= endAt + 0.02 { shouldEnd = true }
        }
        let callback = onEnded
        let curGen = gen
        if shouldEnd {
            active = false
            onEnded = nil
            cond.unlock()
            onActiveChange?(false)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.cond.lock()
                let ok = (self.gen == curGen)
                self.cond.unlock()
                if ok { callback?() }
            }
            return
        }
        cond.unlock()
        if let pb = toDraw, render(pb) {
            cond.lock()
            if pending === pb { pending = nil }
            cond.unlock()
        }
    }

    private func render(_ pb: CVPixelBuffer) -> Bool {
        guard layer.drawableSize.width > 0, layer.drawableSize.height > 0,
              let cache = textureCache, let drawable = layer.nextDrawable() else { return false }
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        var cvTex: CVMetalTexture?
        let st = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pb, nil, .bgra8Unorm, w, h, 0, &cvTex)
        guard st == kCVReturnSuccess, let cvTex = cvTex, let tex = CVMetalTextureGetTexture(cvTex) else { return false }
        guard let cb = commandQueue.makeCommandBuffer() else { return false }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = drawable.texture
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return false }
        enc.setRenderPipelineState(pipeline)
        var rect = cropRect
        enc.setVertexBytes(&rect, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        enc.setFragmentTexture(tex, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        cb.present(drawable)
        cb.addCompletedHandler { _ in
            withExtendedLifetime((cvTex, pb)) {}
        }
        cb.commit()
        return true
    }
}
