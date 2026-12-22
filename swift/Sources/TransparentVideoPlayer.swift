import Foundation
import AppKit
import AVFoundation
import Metal
import QuartzCore
import CoreVideo

/// 自定义透明视频播放器：
/// - 新版高清素材：不透明 HEVC 颜色层（420v）+ 独立灰度 alpha 层（420v），AVAssetReader 原生硬解后
///   由 Metal shader 直接做 YUV→RGB + alpha 合成，避开 HEVC-alpha 慢路径和 BGRA 软件转换；
/// - 旧版素材：AVAssetReader 解 HEVC-alpha 输出 BGRA，同样经 Metal 直出 CAMetalLayer。
final class TransparentVideoPlayer: NSObject {
    let layer: CAMetalLayer

    private struct QueuedFrame {
        let color: CVPixelBuffer
        let alpha: CVPixelBuffer?
        let time: Double
    }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineLegacy: MTLRenderPipelineState
    private let pipelineYUV: MTLRenderPipelineState
    private var textureCache: CVMetalTextureCache?

    private let decodeQueue = DispatchQueue(label: "com.zlaong.openmoyu.video.decode", qos: .userInteractive)
    private let renderQueue = DispatchQueue(label: "com.zlaong.openmoyu.video.render", qos: .userInteractive)
    private let scheduleLock = NSLock()
    private var tickScheduled = false
    private var displayLink: CVDisplayLink?
    private let cond = NSCondition()
    private var frames: [QueuedFrame] = []
    private var pending: QueuedFrame?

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

    private let maxQueuedFrames = 6
    private var renderedFrames = 0

    override init() {
        // 双显卡 Intel Mac 上 MTLCreateSystemDefaultDevice() 会默认拿独显，唤醒独显耗电发热明显。
        // 640×360 的视频用集显完全够，优先挑低功耗/核显设备，找不到再退回系统默认。
        let allDevices = MTLCopyAllDevices()
        let picked = allDevices.first(where: { $0.isLowPower })
            ?? allDevices.first(where: { $0.hasUnifiedMemory })
            ?? MTLCreateSystemDefaultDevice()
        guard let device = picked,
              let queue = device.makeCommandQueue() else {
            fatalError("Metal unavailable")
        }
        self.device = device
        self.commandQueue = queue
        let src = """
        #include <metal_stdlib>
        using namespace metal;
        struct VOut { float4 pos [[position]]; float2 uv; };
        vertex VOut vmain(uint vid [[vertex_id]]) {
            float2 p[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };
            float2 t[4] = { float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0) };
            VOut o;
            o.pos = float4(p[vid], 0.0, 1.0);
            o.uv = t[vid];
            return o;
        }
        fragment float4 flegacy(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]]) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            return tex.sample(s, in.uv);
        }
        fragment float4 fyuv(VOut in [[stage_in]],
                             texture2d<float> texY [[texture(0)]],
                             texture2d<float> texUV [[texture(1)]],
                             texture2d<float> texA [[texture(2)]]) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            float y = texY.sample(s, in.uv).r;
            float2 cbcr = texUV.sample(s, in.uv).rg;
            float yy = (y - 16.0 / 255.0) * (255.0 / 219.0);
            float cb = (cbcr.x - 128.0 / 255.0) * (255.0 / 224.0);
            float cr = (cbcr.y - 128.0 / 255.0) * (255.0 / 224.0);
            float3 rgb;
            rgb.r = yy + 1.5748 * cr;
            rgb.g = yy - 0.1873 * cb - 0.4681 * cr;
            rgb.b = yy + 1.8556 * cb;
            float a = clamp((texA.sample(s, in.uv).r - 16.0 / 255.0) * (255.0 / 219.0), 0.0, 1.0);
            rgb = clamp(rgb, 0.0, 1.0) * a;
            return float4(rgb, a);
        }
        """
        let library = try! device.makeLibrary(source: src, options: nil)
        let vfn = library.makeFunction(name: "vmain")
        func makePipeline(_ frag: String) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vfn
            d.fragmentFunction = library.makeFunction(name: frag)
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            return try! device.makeRenderPipelineState(descriptor: d)
        }
        self.pipelineLegacy = makePipeline("flegacy")
        self.pipelineYUV = makePipeline("fyuv")

        let l = CAMetalLayer()
        l.device = device
        l.pixelFormat = .bgra8Unorm
        l.framebufferOnly = true
        l.isOpaque = false
        l.backgroundColor = NSColor.clear.cgColor
        l.contentsGravity = .resize
        l.maximumDrawableCount = 3
        l.presentsWithTransaction = false
        l.allowsNextDrawableTimeout = false
        self.layer = l
        super.init()
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
        var link: CVDisplayLink?
        CVDisplayLinkCreateWithActiveCGDisplays(&link)
        if let link = link {
            CVDisplayLinkSetOutputCallback(link, { _, _, inOutputTime, _, _, ctx -> CVReturn in
                guard let ctx = ctx else { return kCVReturnSuccess }
                let player = Unmanaged<TransparentVideoPlayer>.fromOpaque(ctx).takeUnretainedValue()
                player.scheduleTick(outputTime: inOutputTime.pointee)
                return kCVReturnSuccess
            }, Unmanaged.passUnretained(self).toOpaque())
            self.displayLink = link
        }
    }

    deinit {
        if let dl = displayLink, CVDisplayLinkIsRunning(dl) { CVDisplayLinkStop(dl) }
    }

    private func startDisplayLink() {
        guard let dl = displayLink else { return }
        if !CVDisplayLinkIsRunning(dl) { CVDisplayLinkStart(dl) }
    }

    private func stopDisplayLink() {
        guard let dl = displayLink else { return }
        if CVDisplayLinkIsRunning(dl) { CVDisplayLinkStop(dl) }
    }

    private func scheduleTick(outputTime ts: CVTimeStamp) {
        scheduleLock.lock()
        if tickScheduled { scheduleLock.unlock(); return }
        tickScheduled = true
        scheduleLock.unlock()
        var target: Double
        if ts.hostTime != 0 {
            target = Double(ts.hostTime) / CVGetHostClockFrequency()
        } else if ts.videoTimeScale != 0 {
            target = Double(ts.videoTime) / Double(ts.videoTimeScale)
        } else {
            target = CACurrentMediaTime() + 0.008
        }
        let lead = max(0, min(0.02, target - CACurrentMediaTime()))
        renderQueue.async { [weak self] in
            autoreleasepool {
                guard let self = self else { return }
                self.scheduleLock.lock()
                self.tickScheduled = false
                self.scheduleLock.unlock()
                self.tick(lead: lead)
            }
        }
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
        // crop 以左上角为原点；CALayer 坐标原点在左下角。视频本身已按裁剪框预裁，这里只负责摆回原画布位置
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

    func play(url: URL, alphaURL: URL?, loop: Bool, onEnded: @escaping () -> Void) {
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
        startDisplayLink()
        decodeQueue.async { [weak self] in
            autoreleasepool {
                guard let self = self else { return }
                if let a = alphaURL {
                    self.decodeLoopTwoStream(colorURL: url, alphaURL: a, loop: loop, gen: g)
                } else {
                    self.decodeLoopLegacy(url: url, loop: loop, gen: g)
                }
            }
        }
    }

    func pause() {
        cond.lock()
        paused = true
        cond.unlock()
        stopDisplayLink()
    }

    func resume() {
        cond.lock()
        let shouldRun = active && !decodeDone
        paused = false
        cond.unlock()
        if shouldRun { startDisplayLink() }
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
        stopDisplayLink()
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

    private func enqueue(_ frame: QueuedFrame, gen g: Int) -> Bool {
        cond.lock()
        defer { cond.unlock() }
        while frames.count >= maxQueuedFrames {
            if gen != g { return false }
            cond.wait(until: Date().addingTimeInterval(0.05))
        }
        if gen != g { return false }
        frames.append(frame)
        cond.broadcast()
        return true
    }

    private func loadTrack(_ url: URL) -> (AVURLAsset, AVAssetTrack, Double)? {
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .video).first else { return nil }
        var dur = CMTimeGetSeconds(track.timeRange.duration)
        if !(dur.isFinite && dur > 0) { dur = CMTimeGetSeconds(asset.duration) }
        return (asset, track, dur.isFinite && dur > 0 ? dur : 0)
    }

    private func makeReader(asset: AVURLAsset, track: AVAssetTrack, format: OSType) -> (AVAssetReader, AVAssetReaderTrackOutput)? {
        guard let reader = try? AVAssetReader(asset: asset) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: format
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        return (reader, output)
    }

    private func decodeLoopLegacy(url: URL, loop: Bool, gen g: Int) {
        // 资源/轨道只加载一次，循环时只重建 reader；每轮 + 每帧都用 autoreleasepool 释放 CoreMedia 对象，避免线程/句柄/显存泄漏
        guard let (asset, track, dur) = loadTrack(url) else {
            finishDecode(gen: g)
            return
        }
        let clipDuration = dur
        cond.lock()
        if gen == g { duration = clipDuration }
        cond.unlock()
        var baseTime = 0.0
        let fmt = kCVPixelFormatType_32BGRA
        var keepRunning = true
        while keepRunning {
            if !isCurrent(g) { return }
            keepRunning = autoreleasepool {
                guard let (reader, output) = makeReader(asset: asset, track: track, format: fmt) else {
                    finishDecode(gen: g)
                    return false
                }
                defer { if reader.status == .reading { reader.cancelReading() } }
                var firstPTS: Double?
                var lastRel = baseTime
                while true {
                    if !isCurrent(g) { return false }
                    var ended = false
                    var aborted = false
                    autoreleasepool {
                        guard let sample = output.copyNextSampleBuffer() else {
                            ended = true
                            return
                        }
                        guard let pb = CMSampleBufferGetImageBuffer(sample) else { return }
                        var pts = CMTimeGetSeconds(CMSampleBufferGetOutputPresentationTimeStamp(sample))
                        if !pts.isFinite { pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample)) }
                        if firstPTS == nil { firstPTS = pts.isFinite ? pts : 0 }
                        let rel = baseTime + ((pts.isFinite ? pts : (firstPTS ?? 0)) - (firstPTS ?? 0))
                        lastRel = max(lastRel, rel)
                        if !enqueue(QueuedFrame(color: pb, alpha: nil, time: rel), gen: g) {
                            aborted = true
                        }
                    }
                    if ended { break }
                    if aborted { return false }
                }
                if !loop {
                    finishDecode(gen: g)
                    return false
                }
                let step = clipDuration > 0 ? clipDuration : max(0.04, lastRel - baseTime + 1.0 / 24.0)
                baseTime += step
                return true
            }
        }
    }

    private func decodeLoopTwoStream(colorURL: URL, alphaURL: URL, loop: Bool, gen g: Int) {
        let fmt = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        guard let (cAsset, cTrack, cDur) = loadTrack(colorURL),
              let (aAsset, aTrack, aDur) = loadTrack(alphaURL) else {
            finishDecode(gen: g)
            return
        }
        let clipDuration = cDur > 0 ? cDur : aDur
        cond.lock()
        if gen == g { duration = clipDuration }
        cond.unlock()
        var baseTime = 0.0
        var keepRunning = true
        while keepRunning {
            if !isCurrent(g) { return }
            keepRunning = autoreleasepool {
                guard let (cReader, cOut) = makeReader(asset: cAsset, track: cTrack, format: fmt),
                      let (aReader, aOut) = makeReader(asset: aAsset, track: aTrack, format: fmt) else {
                    finishDecode(gen: g)
                    return false
                }
                defer {
                    if cReader.status == .reading { cReader.cancelReading() }
                    if aReader.status == .reading { aReader.cancelReading() }
                }
                var firstPTS: Double?
                var lastRel = baseTime
                while true {
                    if !isCurrent(g) { return false }
                    var ended = false
                    var aborted = false
                    autoreleasepool {
                        guard let cSample = cOut.copyNextSampleBuffer(),
                              let aSample = aOut.copyNextSampleBuffer() else {
                            ended = true
                            return
                        }
                        guard let cpb = CMSampleBufferGetImageBuffer(cSample),
                              let apb = CMSampleBufferGetImageBuffer(aSample) else { return }
                        var pts = CMTimeGetSeconds(CMSampleBufferGetOutputPresentationTimeStamp(cSample))
                        if !pts.isFinite { pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(cSample)) }
                        if firstPTS == nil { firstPTS = pts.isFinite ? pts : 0 }
                        let rel = baseTime + ((pts.isFinite ? pts : (firstPTS ?? 0)) - (firstPTS ?? 0))
                        lastRel = max(lastRel, rel)
                        if !enqueue(QueuedFrame(color: cpb, alpha: apb, time: rel), gen: g) {
                            aborted = true
                        }
                    }
                    if ended { break }
                    if aborted { return false }
                }
                if !loop {
                    finishDecode(gen: g)
                    return false
                }
                let step = clipDuration > 0 ? clipDuration : max(0.04, lastRel - baseTime + 1.0 / 24.0)
                baseTime += step
                return true
            }
        }
    }

    func tick(lead: TimeInterval = 0) {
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
        if toDraw == nil, let f = frames.first, f.time <= elapsed + lead + 0.004 {
            pending = f
            frames.removeFirst()
            lastConsumedTime = f.time
            cond.broadcast()
            toDraw = f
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
            stopDisplayLink()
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
        if let frame = toDraw, render(frame) {
            cond.lock()
            if let p = pending, p.color === frame.color { pending = nil }
            cond.unlock()
        }
    }

    private func planeTexture(_ cache: CVMetalTextureCache, _ pb: CVPixelBuffer,
                              plane: Int, format: MTLPixelFormat) -> (CVMetalTexture, MTLTexture)? {
        let w = CVPixelBufferGetWidthOfPlane(pb, plane)
        let h = CVPixelBufferGetHeightOfPlane(pb, plane)
        guard w > 0, h > 0 else { return nil }
        var cv: CVMetalTexture?
        let st = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, pb, nil, format, w, h, plane, &cv)
        guard st == kCVReturnSuccess, let cv = cv, let tex = CVMetalTextureGetTexture(cv) else { return nil }
        return (cv, tex)
    }

    private func render(_ frame: QueuedFrame) -> Bool {
        guard layer.drawableSize.width > 0, layer.drawableSize.height > 0,
              let cache = textureCache, let drawable = layer.nextDrawable() else { return false }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = drawable.texture
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let cb = commandQueue.makeCommandBuffer(),
              let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return false }

        if let aBuf = frame.alpha {
            guard let (cy, yTex) = planeTexture(cache, frame.color, plane: 0, format: .r8Unorm),
                  let (cuv, uvTex) = planeTexture(cache, frame.color, plane: 1, format: .rg8Unorm),
                  let (ca, aTex) = planeTexture(cache, aBuf, plane: 0, format: .r8Unorm) else {
                enc.endEncoding()
                return false
            }
            enc.setRenderPipelineState(pipelineYUV)
            enc.setFragmentTexture(yTex, index: 0)
            enc.setFragmentTexture(uvTex, index: 1)
            enc.setFragmentTexture(aTex, index: 2)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
            cb.present(drawable)
            let keep = (cy, cuv, ca, frame.color, aBuf)
            cb.addCompletedHandler { _ in withExtendedLifetime(keep) {} }
            cb.commit()
            renderedFrames += 1
            if renderedFrames % 120 == 0 { CVMetalTextureCacheFlush(cache, 0) }
            return true
        }

        let w = CVPixelBufferGetWidth(frame.color)
        let h = CVPixelBufferGetHeight(frame.color)
        var cvLegacy: CVMetalTexture?
        let st = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, frame.color, nil, .bgra8Unorm, w, h, 0, &cvLegacy)
        guard st == kCVReturnSuccess, let ctex = cvLegacy, let tex = CVMetalTextureGetTexture(ctex) else {
            enc.endEncoding()
            return false
        }
        enc.setRenderPipelineState(pipelineLegacy)
        enc.setFragmentTexture(tex, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        cb.present(drawable)
        let keep = (ctex, frame.color)
        cb.addCompletedHandler { _ in withExtendedLifetime(keep) {} }
        cb.commit()
        renderedFrames += 1
        if renderedFrames % 120 == 0 { CVMetalTextureCacheFlush(cache, 0) }
        return true
    }
}
