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
private struct GlowUniforms {
    var rect: SIMD4<Float>
    var step: SIMD4<Float>
    var color: SIMD4<Float>
    var place: SIMD4<Float>
    var ground: SIMD4<Float>
}

/// CADisplayLink 会强持有 target，用弱引用代理避免和播放器形成引用环
private final class VideoDisplayLinkProxy: NSObject {
    weak var player: TransparentVideoPlayer?
    init(_ player: TransparentVideoPlayer) { self.player = player }
    @objc func fire(_ link: CADisplayLink) { player?.displayLinkFired(link) }
}

final class TransparentVideoPlayer: NSObject {
    /// 容器层：内部维护两块 CAMetalLayer 做双缓冲，切动画时新画面渲染完成后再原子替换，避免旧画面被新裁剪框拉伸抖动
    let layer: CALayer

    private struct QueuedFrame {
        let color: CVPixelBuffer
        let alpha: CVPixelBuffer?
        let combined: Bool
        let time: Double
    }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineLegacy: MTLRenderPipelineState
    private let pipelineYUV: MTLRenderPipelineState
    private let pipelineYUVCombined: MTLRenderPipelineState
    private var textureCache: CVMetalTextureCache?

    private let decodeQueue = DispatchQueue(label: "com.zlaong.openmoyu.video.decode", qos: .userInteractive)
    private let renderQueue = DispatchQueue(label: "com.zlaong.openmoyu.video.render", qos: .userInteractive)
    private let scheduleLock = NSLock()
    private var tickScheduled = false
    private var displayLink: CADisplayLink?
    private var displayLinkProxy: VideoDisplayLinkProxy?
    private weak var displayLinkView: NSView?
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
    private var pausedAt: CFTimeInterval = 0
    private var lastTickWall: CFTimeInterval = 0
    private var active = false
    private var playbackFinished = false
    private var onEnded: (() -> Void)?

    private let maxQueuedFrames = 6
    private var renderedFrames = 0
    private var metalLayers: [CAMetalLayer] = []
    private var layerCrops: [CGRect] = [CGRect(x: 0, y: 0, width: 1, height: 1), CGRect(x: 0, y: 0, width: 1, height: 1)]
    private var stageBounds: CGRect = .zero
    private var stageScale: CGFloat = 1
    private var activeIndex: Int = -1
    private var renderIndex: Int = 0
    private var swapToken: Int = 0
    private var revealPending: [Bool] = [false, false]
    private var layerRects: [SIMD4<Float>] = [SIMD4<Float>(0, 0, 1, 1), SIMD4<Float>(0, 0, 1, 1)]
    private var layerSteps: [SIMD2<Float>] = [SIMD2<Float>(0.06, 0.06), SIMD2<Float>(0.06, 0.06)]
    private var layerPlaces: [SIMD4<Float>] = [SIMD4<Float>(0, 0, 1, 1), SIMD4<Float>(0, 0, 1, 1)]
    private let glowLock = NSLock()
    private var glowColor = SIMD4<Float>(0.48, 0.72, 1.0, 1.0)
    private var glowStrength: Float = 0.0
    private var glowRadiusPt: Float = 10.0
    private var simpleShadow = false
    private var lowFrameRate = false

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
        struct GlowU { float4 rect; float4 step; float4 color; float4 place; float4 ground; };
        constant float2 kGlowDirs[8] = {
            float2(1.0, 0.0), float2(-1.0, 0.0), float2(0.0, 1.0), float2(0.0, -1.0),
            float2(0.7071, 0.7071), float2(-0.7071, 0.7071), float2(0.7071, -0.7071), float2(-0.7071, -0.7071)
        };
        vertex VOut vmain(uint vid [[vertex_id]]) {
            float2 p[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };
            float2 t[4] = { float2(0.0, 1.0), float2(1.0, 1.0), float2(0.0, 0.0), float2(1.0, 0.0) };
            VOut o;
            o.pos = float4(p[vid], 0.0, 1.0);
            o.uv = t[vid];
            return o;
        }
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        inline bool uvIn(float2 uv) {
            return all(uv >= float2(0.0)) && all(uv <= float2(1.0));
        }
        inline float alphaLegacy(texture2d<float> tex, float2 uv) {
            if (!uvIn(uv)) { return 0.0; }
            return tex.sample(s, uv).a;
        }
        inline float alphaYUV(texture2d<float> texA, float2 uv) {
            if (!uvIn(uv)) { return 0.0; }
            return clamp((texA.sample(s, uv).r - 16.0 / 255.0) * (255.0 / 219.0), 0.0, 1.0);
        }
        inline float alphaStageLegacy(texture2d<float> tex, float2 stageUv, float4 place) {
            float px = 0.5 + (stageUv.x - 0.5) / 1.2;
            float py = stageUv.y / 1.2;
            float2 cuv = float2((px - place.x) / place.z, 1.0 - (py - place.y) / place.w);
            if (!uvIn(cuv)) { return 0.0; }
            return tex.sample(s, cuv).a;
        }
        inline float alphaStageYUV(texture2d<float> texA, float2 stageUv, float4 place) {
            float px = 0.5 + (stageUv.x - 0.5) / 1.2;
            float py = stageUv.y / 1.2;
            float2 cuv = float2((px - place.x) / place.z, 1.0 - (py - place.y) / place.w);
            return alphaYUV(texA, cuv);
        }
        inline float glowLegacy(texture2d<float> tex, float2 uv, float2 step) {
            float acc = 0.0;
            for (int i = 0; i < 8; i++) {
                float2 o = kGlowDirs[i] * step;
                acc += alphaLegacy(tex, uv + o * 0.55);
                acc += alphaLegacy(tex, uv + o);
            }
            return acc / 16.0;
        }
        inline float glowYUV(texture2d<float> texA, float2 uv, float2 step) {
            float acc = 0.0;
            for (int i = 0; i < 8; i++) {
                float2 o = kGlowDirs[i] * step;
                acc += alphaYUV(texA, uv + o * 0.55);
                acc += alphaYUV(texA, uv + o);
            }
            return acc / 16.0;
        }
        inline float4 composeGlow(float4 base, float ga, GlowU u) {
            float g = clamp(ga * u.step.z, 0.0, 1.0) * u.color.a;
            float4 glow = float4(u.color.rgb * g, g);
            float4 outc = base + glow * (1.0 - clamp(base.a, 0.0, 1.0));
            outc.rgb = min(outc.rgb, 1.0);
            return outc;
        }
        inline float groundAlpha(float2 uv, GlowU u, bool yuv, texture2d<float> tex, texture2d<float> texA) {
            float2 p = u.place.xy + float2(uv.x * u.place.z, (1.0 - uv.y) * u.place.w);
            float2 d = float2(0.5 + (p.x - 0.5) * 1.2, p.y * 1.2);
            float2 q = (d - u.ground.xy) / u.ground.zw;
            float r2 = dot(q, q);
            if (r2 >= 1.0) { return 0.0; }
            float mask = (1.0 - r2) * (1.0 - r2);
            // 脚底贴地程度：在双脚区域采样 alpha，双脚合并成一个整体，跳起时自然变淡
            float foot = 0.0;
            if (u.step.w > 0.5) {
                // 简化模式：只采 5 个点（中心 + 上下左右），减少纹理采样次数
                float sx = 9.0 / 344.0;
                float sy = 4.0 / 194.0;
                float2 c = u.ground.xy;
                float acc = 0.0;
                if (yuv) {
                    acc += alphaStageYUV(texA, c, u.place);
                    acc += alphaStageYUV(texA, float2(c.x + sx, c.y), u.place);
                    acc += alphaStageYUV(texA, float2(c.x - sx, c.y), u.place);
                    acc += alphaStageYUV(texA, float2(c.x, c.y + sy), u.place);
                    acc += alphaStageYUV(texA, float2(c.x, c.y - sy), u.place);
                } else {
                    acc += alphaStageLegacy(tex, c, u.place);
                    acc += alphaStageLegacy(tex, float2(c.x + sx, c.y), u.place);
                    acc += alphaStageLegacy(tex, float2(c.x - sx, c.y), u.place);
                    acc += alphaStageLegacy(tex, float2(c.x, c.y + sy), u.place);
                    acc += alphaStageLegacy(tex, float2(c.x, c.y - sy), u.place);
                }
                foot = acc / 5.0;
            } else {
                float acc = 0.0;
                for (int iy = -1; iy <= 1; iy++) {
                    for (int ix = -2; ix <= 2; ix++) {
                        float2 sp = float2(u.ground.x + float(ix) * (9.0 / 344.0),
                                           u.ground.y + float(iy) * (4.0 / 194.0));
                        if (yuv) { acc += alphaStageYUV(texA, sp, u.place); }
                        else { acc += alphaStageLegacy(tex, sp, u.place); }
                    }
                }
                foot = acc / 15.0;
            }
            return clamp(mask * foot * 0.85, 0.0, 0.30);
        }
        fragment float4 flegacy(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], constant GlowU &u [[buffer(0)]]) {
            float2 uv = (in.uv - u.rect.xy) / u.rect.zw;
            float4 base = uvIn(uv) ? tex.sample(s, uv) : float4(0.0);
            float ga = 0.0;
            if (u.step.z > 0.0) { ga = glowLegacy(tex, uv, u.step.xy); }
            float4 outc = composeGlow(base, ga, u);
            float gs = groundAlpha(uv, u, false, tex, tex);
            float4 sh = float4(0.16 * gs, 0.12 * gs, 0.09 * gs, gs);
            return sh + outc * (1.0 - sh.a);
        }
        fragment float4 fyuv(VOut in [[stage_in]],
                             texture2d<float> texY [[texture(0)]],
                             texture2d<float> texUV [[texture(1)]],
                             texture2d<float> texA [[texture(2)]],
                             constant GlowU &u [[buffer(0)]]) {
            float2 uv = (in.uv - u.rect.xy) / u.rect.zw;
            float4 base = float4(0.0);
            if (uvIn(uv)) {
                float y = texY.sample(s, uv).r;
                float2 cbcr = texUV.sample(s, uv).rg;
                float yy = (y - 16.0 / 255.0) * (255.0 / 219.0);
                float cb = (cbcr.x - 128.0 / 255.0) * (255.0 / 224.0);
                float cr = (cbcr.y - 128.0 / 255.0) * (255.0 / 224.0);
                float3 rgb;
                rgb.r = yy + 1.5748 * cr;
                rgb.g = yy - 0.1873 * cb - 0.4681 * cr;
                rgb.b = yy + 1.8556 * cb;
                float a = clamp((texA.sample(s, uv).r - 16.0 / 255.0) * (255.0 / 219.0), 0.0, 1.0);
                base = float4(clamp(rgb, 0.0, 1.0) * a, a);
            }
            float ga = 0.0;
            if (u.step.z > 0.0) { ga = glowYUV(texA, uv, u.step.xy); }
            float4 outc = composeGlow(base, ga, u);
            float gs = groundAlpha(uv, u, true, texY, texA);
            float4 sh = float4(0.16 * gs, 0.12 * gs, 0.09 * gs, gs);
            return sh + outc * (1.0 - sh.a);
        }

        inline float alphaYUVCombined(texture2d<float> texY, float2 uv) {
            if (!uvIn(uv)) { return 0.0; }
            float2 p = float2(0.5 + 0.5 * uv.x, uv.y);
            return clamp((texY.sample(s, p).r - 16.0 / 255.0) * (255.0 / 219.0), 0.0, 1.0);
        }
        inline float alphaStageYUVCombined(texture2d<float> texY, float2 stageUv, float4 place) {
            float px = 0.5 + (stageUv.x - 0.5) / 1.2;
            float py = stageUv.y / 1.2;
            float2 cuv = float2((px - place.x) / place.z, 1.0 - (py - place.y) / place.w);
            return alphaYUVCombined(texY, cuv);
        }
        inline float glowYUVCombined(texture2d<float> texY, float2 uv, float2 step) {
            float acc = 0.0;
            for (int i = 0; i < 8; i++) {
                float2 o = kGlowDirs[i] * step;
                acc += alphaYUVCombined(texY, uv + o * 0.55);
                acc += alphaYUVCombined(texY, uv + o);
            }
            return acc / 16.0;
        }
        inline float groundAlphaCombined(float2 uv, GlowU u, texture2d<float> texY) {
            float2 p = u.place.xy + float2(uv.x * u.place.z, (1.0 - uv.y) * u.place.w);
            float2 d = float2(0.5 + (p.x - 0.5) * 1.2, p.y * 1.2);
            float2 q = (d - u.ground.xy) / u.ground.zw;
            float r2 = dot(q, q);
            if (r2 >= 1.0) { return 0.0; }
            float mask = (1.0 - r2) * (1.0 - r2);
            float foot = 0.0;
            if (u.step.w > 0.5) {
                float sx = 9.0 / 344.0;
                float sy = 4.0 / 194.0;
                float2 c = u.ground.xy;
                float acc = 0.0;
                acc += alphaStageYUVCombined(texY, c, u.place);
                acc += alphaStageYUVCombined(texY, float2(c.x + sx, c.y), u.place);
                acc += alphaStageYUVCombined(texY, float2(c.x - sx, c.y), u.place);
                acc += alphaStageYUVCombined(texY, float2(c.x, c.y + sy), u.place);
                acc += alphaStageYUVCombined(texY, float2(c.x, c.y - sy), u.place);
                foot = acc / 5.0;
            } else {
                float acc = 0.0;
                for (int iy = -1; iy <= 1; iy++) {
                    for (int ix = -2; ix <= 2; ix++) {
                        float2 sp = float2(u.ground.x + float(ix) * (9.0 / 344.0),
                                           u.ground.y + float(iy) * (4.0 / 194.0));
                        acc += alphaStageYUVCombined(texY, sp, u.place);
                    }
                }
                foot = acc / 15.0;
            }
            return clamp(mask * foot * 0.85, 0.0, 0.30);
        }
        fragment float4 fyuvCombined(VOut in [[stage_in]],
                                     texture2d<float> texY [[texture(0)]],
                                     texture2d<float> texUV [[texture(1)]],
                                     constant GlowU &u [[buffer(0)]]) {
            float2 uv = (in.uv - u.rect.xy) / u.rect.zw;
            float4 base = float4(0.0);
            if (uvIn(uv)) {
                float2 cuv = float2(uv.x * 0.5, uv.y);
                float y = texY.sample(s, cuv).r;
                float2 cbcr = texUV.sample(s, cuv).rg;
                float yy = (y - 16.0 / 255.0) * (255.0 / 219.0);
                float cb = (cbcr.x - 128.0 / 255.0) * (255.0 / 224.0);
                float cr = (cbcr.y - 128.0 / 255.0) * (255.0 / 224.0);
                float3 rgb;
                rgb.r = yy + 1.5748 * cr;
                rgb.g = yy - 0.1873 * cb - 0.4681 * cr;
                rgb.b = yy + 1.8556 * cb;
                float a = alphaYUVCombined(texY, uv);
                base = float4(clamp(rgb, 0.0, 1.0) * a, a);
            }
            float ga = 0.0;
            if (u.step.z > 0.0) { ga = glowYUVCombined(texY, uv, u.step.xy); }
            float4 outc = composeGlow(base, ga, u);
            float gs = groundAlphaCombined(uv, u, texY);
            float4 sh = float4(0.16 * gs, 0.12 * gs, 0.09 * gs, gs);
            return sh + outc * (1.0 - sh.a);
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
        self.pipelineYUVCombined = makePipeline("fyuvCombined")

        let container = CALayer()
        container.isOpaque = false
        container.backgroundColor = NSColor.clear.cgColor
        container.masksToBounds = false
        self.layer = container
        var created: [CAMetalLayer] = []
        for _ in 0..<2 {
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
            l.isHidden = true
            container.addSublayer(l)
            created.append(l)
        }
        self.metalLayers = created
        super.init()
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
    }

    deinit {
        displayLink?.invalidate()
        displayLink = nil
    }

    /// 绑定到桌宠视图：使用视图自带的显示时钟，跟随屏幕刷新同步
    func attach(to view: NSView) {
        if displayLinkView === view, displayLink != nil {
            updateFrameRate(for: view.window?.screen)
            return
        }
        displayLink?.invalidate()
        displayLink = nil
        displayLinkView = view
        let proxy = VideoDisplayLinkProxy(self)
        let link = view.displayLink(target: proxy, selector: #selector(VideoDisplayLinkProxy.fire(_:)))
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        displayLinkProxy = proxy
        displayLink = link
        applyFrameRate(for: view.window?.screen, to: link)
        cond.lock()
        let shouldRun = active && !paused
        cond.unlock()
        if shouldRun { startDisplayLink() }
    }

    func updateFrameRate(for screen: NSScreen?) {
        guard let link = displayLink else { return }
        applyFrameRate(for: screen, to: link)
    }

    private func applyFrameRate(for screen: NSScreen?, to link: CADisplayLink) {
        let refresh = screen?.maximumFramesPerSecond ?? 60
        // 24fps 素材只有在屏幕刷新率能整除 24（120/144/240Hz）时才能等间隔显示；
        // 60Hz 屏强制 24 会被系统夹到 30Hz，24fps 落到 30Hz 网格上会变成不均匀的 4:2 节奏，
        // 不如保持 60Hz 跟随 vsync，保留原本的 3:2 顺滑节奏（低帧率模式仍由 tick 丢帧到约 12fps）。
        let rate: Float = (refresh > 0 && refresh % 24 == 0) ? 24 : Float(max(24, refresh))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    func detach() {
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
        displayLinkView = nil
    }

    private func startDisplayLink() {
        guard let dl = displayLink else { return }
        if dl.isPaused { dl.isPaused = false }
    }

    private func stopDisplayLink() {
        guard let dl = displayLink else { return }
        if !dl.isPaused { dl.isPaused = true }
    }

    fileprivate func displayLinkFired(_ link: CADisplayLink) {
        let target = link.targetTimestamp > 0 ? link.targetTimestamp : (link.timestamp + link.duration)
        scheduleTick(targetTime: target)
    }

    private func scheduleTick(targetTime target: Double) {
        let now = CACurrentMediaTime()
        let lead = max(0, min(0.02, target - now))
        // 视频只有 24fps，不必每个 vsync 都派发渲染任务：只有真有帧到点（或需要结束收尾）才调度
        cond.lock()
        var needed = false
        if !paused && active && gen != 0 {
            if !clockStarted {
                needed = !frames.isEmpty
            } else if pending != nil {
                needed = true
            } else if let f = frames.first {
                needed = f.time <= (now - clockStart) + lead + 0.004
            } else if !loopFlag && decodeDone {
                needed = true
            }
        }
        cond.unlock()
        guard needed else { return }
        scheduleLock.lock()
        if tickScheduled { scheduleLock.unlock(); return }
        tickScheduled = true
        scheduleLock.unlock()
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

    private func normalizedCrop(_ crop: CGRect) -> CGRect {
        let cx = max(0, min(1, crop.minX))
        let cy = max(0, min(1, crop.minY))
        return CGRect(origin: CGPoint(x: cx, y: cy),
                      size: CGSize(width: max(0.01, min(1 - cx, crop.width)),
                                   height: max(0.01, min(1 - cy, crop.height))))
    }

    private func configureLayer(_ index: Int, crop: CGRect) {
        guard index >= 0, index < metalLayers.count else { return }
        let c = normalizedCrop(crop)
        layerCrops[index] = c
        guard stageBounds.width > 0, stageBounds.height > 0 else { return }
        // 画布四周扩出阴影/外发光留白，视频内容仍按原裁剪框贴在中间
        let padX = (14.0 / 344.0) * stageBounds.width
        let padY = (14.0 / 194.0) * stageBounds.height
        let contentW = c.width * stageBounds.width
        let contentH = c.height * stageBounds.height
        let frame = CGRect(
            origin: CGPoint(x: stageBounds.minX + c.minX * stageBounds.width - padX,
                            y: stageBounds.minY + (1 - c.maxY) * stageBounds.height - padY),
            size: CGSize(width: contentW + padX * 2,
                         height: contentH + padY * 2)
        )
        let padFracX = Float(padX / frame.width)
        let padFracY = Float(padY / frame.height)
        layerRects[index] = SIMD4<Float>(padFracX, padFracY, 1 - 2 * padFracX, 1 - 2 * padFracY)
        glowLock.lock()
        let gr = glowRadiusPt
        glowLock.unlock()
        let stepX = gr / Float(max(1, contentW))
        let stepY = gr / Float(max(1, contentH))
        layerSteps[index] = SIMD2<Float>(stepX, stepY)
        layerPlaces[index] = SIMD4<Float>(Float(c.minX), Float(1 - c.maxY), Float(c.width), Float(c.height))
        let l = metalLayers[index]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.frame = frame
        l.contentsScale = stageScale
        let w = max(1, Int((frame.width * stageScale).rounded()))
        let h = max(1, Int((frame.height * stageScale).rounded()))
        if Int(l.drawableSize.width) != w || Int(l.drawableSize.height) != h {
            l.drawableSize = CGSize(width: w, height: h)
        }
        CATransaction.commit()
    }

    /// 外发光参数：在 Metal 同一渲染通道里按 alpha 邻域采样生成，不再走 Core Animation 离屏阴影
    func setGlow(color: NSColor, radius: CGFloat, opacity: Float) {
        let c = color.usingColorSpace(.sRGB) ?? color
        glowLock.lock()
        glowColor = SIMD4<Float>(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent), 1.0)
        glowStrength = opacity * 2.0
        glowRadiusPt = Float(radius * 1.2)
        glowLock.unlock()
        for i in 0..<min(layerCrops.count, 2) {
            configureLayer(i, crop: layerCrops[i])
        }
    }

    /// 简化脚底阴影采样（5 点替代 15 点）
    func setSimpleShadow(_ enabled: Bool) {
        glowLock.lock()
        simpleShadow = enabled
        glowLock.unlock()
    }

    /// 低帧率模式：24 帧素材隔帧播放，降低绘制与合成压力
    func setLowFrameRate(_ enabled: Bool) {
        cond.lock()
        lowFrameRate = enabled
        cond.unlock()
    }

    func updateContainerLayout(bounds: CGRect, scale: CGFloat) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        stageBounds = bounds
        stageScale = scale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = bounds
        layer.contentsScale = scale
        for i in 0..<metalLayers.count {
            configureLayer(i, crop: layerCrops[i])
        }
        CATransaction.commit()
    }

    func play(url: URL, alphaURL: URL?, loop: Bool, crop: CGRect, combined: Bool = false, onEnded: @escaping () -> Void) {
        // 在隐藏的备用层上按新裁剪框排版并渲染首帧，首帧真正呈现后再替换当前可见层
        let target = activeIndex < 0 ? 0 : (1 - activeIndex)
        configureLayer(target, crop: crop)
        metalLayers[target].isHidden = true
        cond.lock()
        revealPending[target] = true
        cond.unlock()
        swapToken += 1
        cond.lock()
        gen += 1
        let g = gen
        renderIndex = target
        frames.removeAll()
        pending = nil
        loopFlag = loop
        duration = 0
        clockStart = 0
        clockStarted = false
        lastConsumedTime = -1
        decodeDone = false
        playbackFinished = false
        paused = false
        pausedAt = 0
        lastTickWall = 0
        active = true
        self.onEnded = onEnded
        cond.broadcast()
        cond.unlock()
        startDisplayLink()
        decodeQueue.async { [weak self] in
            autoreleasepool {
                guard let self = self else { return }
                if combined {
                    self.decodeLoopCombined(url: url, loop: loop, gen: g)
                } else if let a = alphaURL {
                    self.decodeLoopTwoStream(colorURL: url, alphaURL: a, loop: loop, gen: g)
                } else {
                    self.decodeLoopLegacy(url: url, loop: loop, gen: g)
                }
            }
        }
    }

    func pause() {
        cond.lock()
        if !paused {
            paused = true
            if clockStarted && pausedAt == 0 { pausedAt = CACurrentMediaTime() }
        }
        cond.unlock()
        stopDisplayLink()
    }

    func resume() {
        cond.lock()
        let shouldRun = active && !playbackFinished
        if paused {
            let now = CACurrentMediaTime()
            if clockStarted && pausedAt > 0 {
                // 暂停期间冻结时间线，恢复后从原位置继续，不再快进补播暂停期间累计的帧
                clockStart += now - pausedAt
            }
            pausedAt = 0
            lastTickWall = now
            paused = false
        }
        cond.unlock()
        if shouldRun { startDisplayLink() }
    }

    func stop() {
        cond.lock()
        gen += 1
        frames.removeAll()
        pending = nil
        active = false
        playbackFinished = true
        paused = true
        pausedAt = 0
        lastTickWall = 0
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
            // 队列满时一直睡到被消费/停止/换片唤醒，不再每 50ms 轮询空转
            cond.wait()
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
                        if !enqueue(QueuedFrame(color: pb, alpha: nil, combined: false, time: rel), gen: g) {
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
                        if !enqueue(QueuedFrame(color: cpb, alpha: apb, combined: false, time: rel), gen: g) {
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


    private func decodeLoopCombined(url: URL, loop: Bool, gen g: Int) {
        let fmt = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        guard let (asset, track, dur) = loadTrack(url) else {
            finishDecode(gen: g)
            return
        }
        let clipDuration = dur
        cond.lock()
        if gen == g { duration = clipDuration }
        cond.unlock()
        var baseTime = 0.0
        var keepRunning = true
        while keepRunning {
            if !isCurrent(g) { return }
            keepRunning = autoreleasepool {
                guard let (reader, out) = makeReader(asset: asset, track: track, format: fmt) else {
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
                        guard let sample = out.copyNextSampleBuffer() else {
                            ended = true
                            return
                        }
                        guard let pb = CMSampleBufferGetImageBuffer(sample) else { return }
                        var pts = CMTimeGetSeconds(CMSampleBufferGetOutputPresentationTimeStamp(sample))
                        if !pts.isFinite { pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample)) }
                        if firstPTS == nil { firstPTS = pts.isFinite ? pts : 0 }
                        let rel = baseTime + ((pts.isFinite ? pts : (firstPTS ?? 0)) - (firstPTS ?? 0))
                        lastRel = max(lastRel, rel)
                        if !enqueue(QueuedFrame(color: pb, alpha: nil, combined: true, time: rel), gen: g) {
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
            lastTickWall = now
        } else if lastTickWall > 0 && now - lastTickWall > 0.35 {
            // 窗口被遮挡/系统挂起时显示链会停摆；恢复后把停摆时间从时间线里扣除，避免快进追帧
            clockStart += now - lastTickWall
        }
        lastTickWall = now
        let elapsed = now - clockStart
        // 落后时直接丢弃过期帧，只保留最新应显示的帧
        var droppedStale = false
        while frames.count >= 2 && frames[1].time <= elapsed + 0.001 {
            frames.removeFirst()
            droppedStale = true
        }
        if droppedStale { cond.broadcast() }
        // 低帧率模式：距上一帧不足约 1/15 秒间隔的帧直接丢弃（24 帧素材变成隔帧约 12 帧/秒）
        if lowFrameRate, lastConsumedTime >= 0 {
            let minGap = 1.0 / 15.0 - 0.004
            while let f = frames.first, f.time - lastConsumedTime < minGap {
                frames.removeFirst()
                cond.broadcast()
            }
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
            let endAt = duration > 0 ? duration : max(0, lastConsumedTime) + 0.05
            if elapsed >= endAt + 0.02 { shouldEnd = true }
        }
        let callback = onEnded
        let curGen = gen
        let targetIdx = renderIndex
        if shouldEnd {
            active = false
            playbackFinished = true
            onEnded = nil
            cond.unlock()
            // displayLink 只在主线程操作；切到主线程并确认没有新片段接管后再停
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.cond.lock()
                let ok = (self.gen == curGen)
                let stillInactive = !self.active
                self.cond.unlock()
                if ok && stillInactive { self.stopDisplayLink() }
                if ok { callback?() }
            }
            return
        }
        cond.unlock()
        if let frame = toDraw, render(frame, layerIndex: targetIdx, gen: curGen) {
            cond.lock()
            if let p = pending, p.color === frame.color { pending = nil }
            cond.unlock()
        }
    }

    private func notifyFrameDone(layerIndex: Int, gen g: Int) {
        cond.lock()
        let needReveal = revealPending[layerIndex] && gen == g && renderIndex == layerIndex && activeIndex != layerIndex
        if needReveal { revealPending[layerIndex] = false }
        cond.unlock()
        guard needReveal else { return }
        DispatchQueue.main.async { [weak self] in self?.revealIfReady(index: layerIndex, gen: g) }
    }

    private func revealIfReady(index: Int, gen g: Int) {
        cond.lock()
        let ok = (gen == g && renderIndex == index && activeIndex != index)
        cond.unlock()
        guard ok else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayers[index].isHidden = false
        if activeIndex >= 0, activeIndex < metalLayers.count {
            metalLayers[activeIndex].isHidden = true
        }
        activeIndex = index
        CATransaction.commit()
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

    private func render(_ frame: QueuedFrame, layerIndex: Int, gen g: Int) -> Bool {
        guard layerIndex >= 0, layerIndex < metalLayers.count else { return false }
        let targetLayer = metalLayers[layerIndex]
        guard targetLayer.drawableSize.width > 0, targetLayer.drawableSize.height > 0,
              let cache = textureCache, let drawable = targetLayer.nextDrawable() else { return false }
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = drawable.texture
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let cb = commandQueue.makeCommandBuffer(),
              let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return false }
        glowLock.lock()
        let step = layerSteps[layerIndex]
        let shadowFlag: Float = simpleShadow ? 1 : 0
        var uniforms = GlowUniforms(
            rect: layerRects[layerIndex],
            step: SIMD4<Float>(step.x, step.y, glowStrength, shadowFlag),
            color: glowColor,
            place: layerPlaces[layerIndex],
            ground: SIMD4<Float>(0.5, 26.0 / 194.0, 50.0 / 344.0, 12.0 / 194.0)
        )
        glowLock.unlock()
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<GlowUniforms>.stride, index: 0)

        if frame.combined {
            guard let (cy, yTex) = planeTexture(cache, frame.color, plane: 0, format: .r8Unorm),
                  let (cuv, uvTex) = planeTexture(cache, frame.color, plane: 1, format: .rg8Unorm) else {
                enc.endEncoding()
                return false
            }
            enc.setRenderPipelineState(pipelineYUVCombined)
            enc.setFragmentTexture(yTex, index: 0)
            enc.setFragmentTexture(uvTex, index: 1)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
            cb.present(drawable)
            let keep = (cy, cuv, frame.color)
            cb.addCompletedHandler { [weak self] _ in
                withExtendedLifetime(keep) {}
                self?.notifyFrameDone(layerIndex: layerIndex, gen: g)
            }
            cb.commit()
            renderedFrames += 1
            if renderedFrames % 120 == 0 { CVMetalTextureCacheFlush(cache, 0) }
            return true
        }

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
            cb.addCompletedHandler { [weak self] _ in
                withExtendedLifetime(keep) {}
                self?.notifyFrameDone(layerIndex: layerIndex, gen: g)
            }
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
        cb.addCompletedHandler { [weak self] _ in
            withExtendedLifetime(keep) {}
            self?.notifyFrameDone(layerIndex: layerIndex, gen: g)
        }
        cb.commit()
        renderedFrames += 1
        if renderedFrames % 120 == 0 { CVMetalTextureCacheFlush(cache, 0) }
        return true
    }
}
