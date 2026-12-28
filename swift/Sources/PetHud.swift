import Cocoa
import QuartzCore

func hudColor(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xff) / 255.0,
        green: CGFloat((hex >> 8) & 0xff) / 255.0,
        blue: CGFloat(hex & 0xff) / 255.0,
        alpha: alpha
    )
}

/// 动森感圆体：优先系统圆角字形（中文自动回退到常规黑体）
func hudRoundedFont(_ size: CGFloat, weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) {
        return f
    }
    return base
}

// MARK: - 手绘贴纸风矢量图标（一套 24×24 单色模板，圆头粗线，可染任意颜色）

enum HudIcons {
    private struct CompiledShape {
        let path: CGPath
        let stroke: Bool
        let lineWidth: CGFloat
    }

    /// 路径数据严格对应设计稿 assets/design/icon-set-mock.html，保证形状一致
    private static let compiled: [String: [CompiledShape]] = {
        func stroke(_ d: String, _ w: CGFloat) -> CompiledShape {
            CompiledShape(path: parse(d), stroke: true, lineWidth: w)
        }
        func fill(_ d: String) -> CompiledShape {
            CompiledShape(path: parse(d), stroke: false, lineWidth: 0)
        }
        func dot(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> CompiledShape {
            let p = CGMutablePath()
            p.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            return CompiledShape(path: p, stroke: false, lineWidth: 0)
        }
        func ring(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ w: CGFloat) -> CompiledShape {
            let p = CGMutablePath()
            p.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            return CompiledShape(path: p, stroke: true, lineWidth: w)
        }
        return [
            "terminal": [
                stroke("M4.6 6.6 Q7.3 9.0 9.9 11.4 Q7.5 13.6 4.9 16.1", 2.5),
                stroke("M12.6 16.4 Q15.8 16.0 19.2 16.3", 2.8),
            ],
            "pencil": [
                stroke("M4.7 19.0 Q5.1 17.1 5.7 14.7 L15.7 5.0 C16.6 4.2 17.9 4.3 18.6 5.2 C19.2 6.0 19.2 7.2 18.4 7.9 L9.1 17.5 Q6.8 18.1 4.7 19.0 Z", 2.5),
                stroke("M14.0 6.8 Q15.5 8.2 17.1 9.9", 2.5),
            ],
            "search": [
                stroke("M15.4 10.5 C15.5 13.4 13.2 15.7 10.4 15.7 C7.5 15.7 5.2 13.4 5.2 10.5 C5.2 7.6 7.5 5.4 10.4 5.4 C13.3 5.3 15.4 7.5 15.4 10.5 Z", 2.5),
                stroke("M14.5 14.6 Q16.7 16.7 19.1 19.2", 2.5),
            ],
            "doc": [
                stroke("M6.5 3.9 Q10.5 4.2 14.6 3.9 L18.1 7.4 L18.0 19.4 Q12.2 19.7 6.3 19.3 Q5.9 12.0 6.5 3.9 Z", 2.35),
                stroke("M14.4 4.1 Q14.6 5.9 14.5 7.6 L17.9 7.7", 2.35),
                stroke("M9.2 12.2 Q11.6 12.5 14.1 12.1", 2.35),
                stroke("M9.2 15.4 Q11.2 15.7 13.4 15.3", 2.35),
            ],
            "check": [
                stroke("M4.8 12.7 Q7.0 14.3 9.2 17.4 Q12.8 11.6 19.2 6.3", 2.8),
            ],
            "bang": [
                stroke("M12.2 4.4 Q13.1 8.7 12.0 13.3", 3.0),
                dot(12.0, 17.7, 1.65),
            ],
            "cross": [
                stroke("M6.1 6.4 Q11.9 11.7 18.0 17.9", 2.75),
                stroke("M18.1 5.9 Q11.9 12.2 5.9 17.9", 2.75),
            ],
            "dots": [
                dot(6.2, 12.1, 1.75),
                dot(12.0, 11.9, 1.85),
                dot(17.9, 12.2, 1.7),
            ],
            "gear": [
                stroke("M10.2 3.7 Q11.9 4.1 13.7 4.2 L14.6 6.3 Q15.5 6.5 16.3 6.9 L18.3 6.1 Q19.4 7.4 20.2 9.0 L18.9 10.7 Q19.0 11.7 18.9 12.7 L20.4 14.3 Q19.6 15.9 18.5 17.1 L16.5 16.4 Q15.7 17.0 14.8 17.3 L14.0 19.3 Q12.1 19.6 10.3 19.2 L9.4 17.1 Q8.5 16.9 7.7 16.5 L5.7 17.3 Q4.6 16.0 3.8 14.4 L5.1 12.7 Q5.0 11.7 5.1 10.7 L3.6 9.1 Q4.4 7.5 5.5 6.3 L7.5 7.0 Q8.3 6.4 9.2 6.1 L10.2 3.7 Z", 2.25),
                ring(12.0, 11.5, 2.9, 2.25),
            ],
            "bulb": [
                stroke("M12.0 3.8 C8.8 3.9 6.6 6.2 6.7 9.0 C6.8 11.0 8.0 12.3 9.2 13.6 C9.6 14.1 9.8 14.7 9.9 15.3 L14.1 15.3 C14.2 14.5 14.6 13.8 15.2 13.2 C16.4 11.9 17.4 10.7 17.3 8.8 C17.1 6.0 15.1 3.7 12.0 3.8 Z", 2.3),
                stroke("M10.3 18.2 Q12.0 18.7 13.7 18.1", 2.3),
            ],
            "wrench": [
                stroke("M14.9 3.9 C12.7 4.0 11.1 5.6 11.0 7.7 C11.0 8.6 11.3 9.4 11.8 10.1 L5.1 16.7 C4.2 17.6 4.2 19.0 5.1 19.9 C6.0 20.8 7.4 20.8 8.3 19.9 L14.9 13.3 C15.6 13.7 16.4 13.9 17.2 13.9 C19.3 13.9 21.1 12.1 21.2 10.0 L19.2 11.7 L17.1 11.3 L16.7 9.2 L18.4 7.2 C17.6 5.3 16.3 4.0 14.9 3.9 Z", 2.35),
            ],
            "flag": [
                stroke("M6.5 20.2 Q6.2 12.0 6.4 4.2", 2.35),
                stroke("M6.8 5.2 C9.6 3.8 11.8 6.4 14.8 5.2 C16.3 4.6 17.5 4.5 18.6 5.0 L18.3 11.8 C16.8 11.1 15.4 11.2 13.9 11.8 C11.2 12.8 9.2 10.4 6.8 11.4 Z", 2.35),
            ],
            "globe": [
                stroke("M20.2 12.2 C20.2 16.7 16.6 20.3 12.1 20.3 C7.6 20.3 3.9 16.7 3.9 12.2 C3.9 7.7 7.6 4.1 12.1 4.0 C16.6 3.9 20.2 7.6 20.2 12.2 Z", 2.3),
                stroke("M4.2 12.1 Q12.0 11.4 20.0 12.0", 2.3),
                stroke("M12.0 3.9 C8.7 7.2 8.7 17.0 12.0 20.2 C15.3 17.0 15.3 7.2 12.0 3.9 Z", 2.3),
            ],
            "star": [
                stroke("M12.0 3.7 L14.5 8.8 L20.1 9.5 L16.1 13.4 L17.0 19.0 L12.0 16.4 L7.0 19.0 L7.9 13.4 L3.9 9.5 L9.5 8.8 Z", 2.3),
            ],
            "moon": [
                stroke("M15.8 4.5 C11.3 4.7 7.8 8.2 7.9 12.7 C8.0 17.0 11.5 20.3 15.8 20.1 C13.0 18.3 11.4 15.6 11.5 12.5 C11.6 9.4 13.3 6.6 15.8 4.5 Z", 2.4),
            ],
            "quote": [
                fill("M5.6 17.6 L5.6 12.9 C5.6 9.2 7.6 6.4 11.2 5.3 L11.9 7.4 C9.9 8.1 8.8 9.5 8.6 11.4 L11.2 11.4 L11.2 17.6 Z"),
                fill("M13.1 17.6 L13.1 12.9 C13.1 9.2 15.1 6.4 18.7 5.3 L19.4 7.4 C17.4 8.1 16.3 9.5 16.1 11.4 L18.7 11.4 L18.7 17.6 Z"),
            ],
            "sweat": [
                stroke("M12.2 4.1 C10.5 7.1 7.5 10.4 7.7 14.1 C7.8 16.9 9.8 19.0 12.4 19.0 C15.0 19.0 17.0 16.9 17.0 14.2 C17.0 10.7 13.9 7.1 12.2 4.1 Z", 2.35),
                stroke("M10.2 14.5 C10.3 15.7 11.0 16.5 12.0 16.7", 1.8),
            ],
            "heart": [
                stroke("M12.0 19.6 C9.8 17.5 5.4 14.4 5.4 10.4 C5.4 7.9 7.2 6.2 9.4 6.2 C10.7 6.2 11.6 6.9 12.0 7.8 C12.5 6.9 13.4 6.2 14.7 6.2 C16.9 6.2 18.7 7.9 18.7 10.4 C18.7 14.4 14.3 17.5 12.0 19.6 Z", 2.4),
            ],
        ]
    }()

    /// 极简 SVG path 解析：只支持设计稿里用到的绝对命令 M/L/Q/C/Z
    private static func parse(_ d: String) -> CGPath {
        let path = CGMutablePath()
        let chars = Array(d)
        var i = 0
        func skipSeparators() {
            while i < chars.count, chars[i] == " " || chars[i] == "," || chars[i] == "\n" || chars[i] == "\t" {
                i += 1
            }
        }
        func number() -> CGFloat {
            skipSeparators()
            var s = ""
            if i < chars.count, chars[i] == "-" || chars[i] == "+" {
                s.append(chars[i]); i += 1
            }
            var dotSeen = false
            while i < chars.count {
                let c = chars[i]
                if c.isNumber {
                    s.append(c); i += 1
                } else if c == "." && !dotSeen {
                    dotSeen = true; s.append(c); i += 1
                } else {
                    break
                }
            }
            return CGFloat(Double(s) ?? 0)
        }
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var cmd: Character = " "
        while true {
            skipSeparators()
            if i >= chars.count { break }
            let c = chars[i]
            if c.isLetter {
                cmd = c
                i += 1
            }
            switch cmd {
            case "M":
                let x = number(), y = number()
                current = CGPoint(x: x, y: y)
                subpathStart = current
                path.move(to: current)
                cmd = "L"
            case "L":
                let x = number(), y = number()
                current = CGPoint(x: x, y: y)
                path.addLine(to: current)
            case "Q":
                let cx = number(), cy = number(), x = number(), y = number()
                current = CGPoint(x: x, y: y)
                path.addQuadCurve(to: current, control: CGPoint(x: cx, y: cy))
            case "C":
                let c1x = number(), c1y = number(), c2x = number(), c2y = number(), x = number(), y = number()
                current = CGPoint(x: x, y: y)
                path.addCurve(to: current, control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
            case "Z", "z":
                path.closeSubpath()
                current = subpathStart
            default:
                break
            }
        }
        return path
    }

    private static func paint(_ name: String, in ctx: CGContext) {
        guard let shapes = compiled[name] else { return }
        for shape in shapes {
            ctx.addPath(shape.path)
            if shape.stroke {
                ctx.setLineWidth(shape.lineWidth)
                ctx.setLineCap(.round)
                ctx.setLineJoin(.round)
                ctx.strokePath()
            } else {
                ctx.fillPath()
            }
        }
    }

    static func draw(_ name: String, in rect: NSRect, color: NSColor) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let side = min(rect.width, rect.height)
        guard side > 0.1 else { return }
        let ox = rect.minX + (rect.width - side) / 2
        let oy = rect.minY + (rect.height - side) / 2
        ctx.saveGState()
        ctx.translateBy(x: ox, y: oy + side)
        ctx.scaleBy(x: side / 24, y: -side / 24)
        ctx.setFillColor(color.cgColor)
        ctx.setStrokeColor(color.cgColor)
        paint(name, in: ctx)
        ctx.restoreGState()
    }

    static func cgImage(name: String, size: CGFloat, color: NSColor, backing: CGFloat) -> CGImage? {
        let px = max(1, Int((size * backing).rounded(.up)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        cg.clear(CGRect(x: 0, y: 0, width: px, height: px))
        let f = CGFloat(px)
        cg.translateBy(x: 0, y: f)
        cg.scaleBy(x: f / 24, y: -f / 24)
        cg.setFillColor(color.cgColor)
        cg.setStrokeColor(color.cgColor)
        paint(name, in: cg)
        return cg.makeImage()
    }
}

// MARK: - 状态与情绪的配色 / 图标

struct MoodVisual {
    let label: String
    let icon: String
    /// 深色：图标、单状态文字
    let color: NSColor
    /// 浅色底：圆角徽章背景
    let tint: NSColor
    let isAlert: Bool

    static func of(_ mood: Mood) -> MoodVisual {
        switch mood {
        case .working: return MoodVisual(label: "干活中", icon: "wrench", color: hudColor(0x2c7fa3), tint: hudColor(0xe0f4fc), isAlert: false)
        case .thinking: return MoodVisual(label: "思考中", icon: "bulb", color: hudColor(0x7459b4), tint: hudColor(0xede7fa), isAlert: false)
        case .result: return MoodVisual(label: "整理中", icon: "doc", color: hudColor(0x2c8f6e), tint: hudColor(0xddf5ec), isAlert: false)
        case .waiting: return MoodVisual(label: "等你确认", icon: "bang", color: hudColor(0x96700f), tint: hudColor(0xfff0c2), isAlert: true)
        case .success: return MoodVisual(label: "搞定啦", icon: "check", color: hudColor(0x2f8a5b), tint: hudColor(0xd7f2dd), isAlert: false)
        case .error: return MoodVisual(label: "出错了", icon: "cross", color: hudColor(0xb24f3b), tint: hudColor(0xffe0d6), isAlert: false)
        case .idle: return MoodVisual(label: "空闲", icon: "moon", color: hudColor(0x7d6d58), tint: hudColor(0xefe8db), isAlert: false)
        case .connecting: return MoodVisual(label: "连接中", icon: "dots", color: hudColor(0x2c7fa3), tint: hudColor(0xd8f0fb), isAlert: false)
        case .offline: return MoodVisual(label: "离线", icon: "cross", color: hudColor(0x8f7560), tint: hudColor(0xefe8db), isAlert: false)
        }
    }
}

struct EmotionVisual {
    /// 豆形名牌底色（白字白图标）
    let color: NSColor
    let icon: String
    let word: String

    static func of(_ emotion: SpeechEmotion) -> EmotionVisual {
        switch emotion {
        case .normal: return EmotionVisual(color: hudColor(0x6bb5d8), icon: "quote", word: "平常")
        case .proud: return EmotionVisual(color: hudColor(0x9b86e0), icon: "star", word: "得意")
        case .complain: return EmotionVisual(color: hudColor(0xe57f97), icon: "sweat", word: "吐槽")
        case .worry: return EmotionVisual(color: hudColor(0xdfa63a), icon: "bang", word: "担心")
        case .comfort: return EmotionVisual(color: hudColor(0x5cbb8c), icon: "heart", word: "安慰")
        }
    }
}

// MARK: - 脚底状态牌（暖色纸签：24px 高 + 2px 硬阴影；干活中时展示多个子任务）

/// 脚底状态牌里的一项：干活中时的子任务（图标 + 中文动作 + 同组数量），或折叠的 +N
struct PlateItem: Equatable {
    var icon: String = ""
    var label: String = ""
    var stack: Int = 0
    var more: Int = 0

    /// 显示文字：跑命令 / 跑命令×2 / +2
    var text: String {
        if more > 0 { return "+\(more)" }
        return stack > 1 ? "\(label)×\(stack)" : label
    }
}

final class FootStatusPlateView: NSView {
    static let plateH: CGFloat = 28
    /// 没有尾巴，但底板与台词气泡的纸面底边保持同一水平线（等于气泡尾巴高度）
    static let tailGap: CGFloat = SpeechBubbleView.tailH
    static let marginX: CGFloat = 6
    static let marginY: CGFloat = 6
    static let totalHeight: CGFloat = plateH + marginY * 2
    private static let lineW: CGFloat = 1
    private static let padRight: CGFloat = 16
    private static let singlePadLeft: CGFloat = 7
    private static let multiPadLeft: CGFloat = 12
    private static let badgeSize: CGFloat = 20
    private static let iconSize: CGFloat = 13
    private static let iconGap: CGFloat = 6
    private static let chipIconGap: CGFloat = 5
    private static let chipGap: CGFloat = 12
    private static let radius: CGFloat = 13
    private static let maxWidth: CGFloat = 286
    private static let lineColor = hudColor(0xb89b7a, 0.42)
    private static let creamTop = hudColor(0xfffff8)
    private static let creamBottom = hudColor(0xfbf4e4)

    private(set) var currentMood: Mood = .connecting
    private(set) var items: [PlateItem] = []
    /// 仅作用于纸团底色/投影，文字与图标始终保持不透明清晰
    var bubbleOpacity: CGFloat = 1
    private var uiScale: CGFloat = 1
    private var iconBacking: CGFloat = 2
    private static let widthDur: CFTimeInterval = 0.30
    private static let contentDur: CFTimeInterval = 0.24
    private var lastKey: String = ""
    private let outgoingIconLayer = CALayer()
    private let iconLayer = CALayer()
    private var chipLayers: [CALayer] = []
    private var iconCache: [String: CGImage] = [:]
    private var glyphCache: [String: (CGImage, CGSize)] = [:]

    // 外框宽度平滑伸缩 + 新状态淡入上移
    private var displayTimer: Timer?
    private var layoutTarget: NSRect = .zero
    private var layoutFrom: NSRect = .zero
    private var layoutStart: CFTimeInterval = 0
    private var layoutActive = false
    private var hasLaidOut = false
    private var contentStart: CFTimeInterval = 0
    private var contentActive = false
    private var outgoingVisual: MoodVisual?

    /// 干活中且有子任务 → 显示多枚子任务；其余情况只显示单个状态词
    private var showsItems: Bool { currentMood == .working && !items.isEmpty }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        outgoingIconLayer.contentsGravity = .resize
        outgoingIconLayer.isOpaque = false
        outgoingIconLayer.isHidden = true
        layer?.addSublayer(outgoingIconLayer)
        iconLayer.contentsGravity = .resize
        iconLayer.isOpaque = false
        layer?.addSublayer(iconLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        if !showsItems { layoutIconLayer() }
    }

    private func labelFont(_ s: CGFloat) -> NSFont {
        hudRoundedFont(13.5 * s, weight: .bold)
    }

    private func chipFont(_ s: CGFloat) -> NSFont {
        hudRoundedFont(13 * s, weight: .bold)
    }

    private func moreFont(_ s: CGFloat) -> NSFont {
        hudRoundedFont(12.5 * s, weight: .semibold)
    }

    private func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private func chipWidth(_ item: PlateItem, scale s: CGFloat) -> CGFloat {
        if item.more > 0 { return textWidth(item.text, moreFont(s)) }
        return (Self.iconSize + Self.chipIconGap) * s + textWidth(item.text, chipFont(s))
    }

    func measuredWidth(scale s: CGFloat) -> CGFloat {
        let margins = Self.marginX * 2 * s
        if showsItems {
            var content: CGFloat = 0
            for (i, it) in items.enumerated() {
                if i > 0 { content += Self.chipGap * s }
                content += chipWidth(it, scale: s)
            }
            return min(Self.maxWidth * s, ceil(margins + (Self.multiPadLeft + Self.padRight) * s + content))
        }
        let vis = MoodVisual.of(currentMood)
        let singleChrome = (Self.singlePadLeft + Self.badgeSize + Self.iconGap + Self.padRight) * s
        return ceil(textWidth(vis.label, labelFont(s)) + singleChrome + margins)
    }

    /// 请求把状态牌摆到目标位置：宽度变化时从当前宽度平滑过渡并保持水平居中；首次或缩放时直接落位
    func setTargetFrame(_ target: NSRect, animated: Bool) {
        layoutTarget = target
        if !animated || !hasLaidOut || frame.width < 1 || abs(frame.width - target.width) < 0.35 {
            let first = !hasLaidOut
            let changed = frame != target
            frame = target
            hasLaidOut = true
            layoutActive = false
            // 每秒的定时刷新在状态没变时会反复走到这里，帧没变就不重画整个状态牌
            if first || changed { needsDisplay = true }
            if !contentActive { stopTimer() }
            return
        }
        layoutFrom = frame
        layoutStart = CACurrentMediaTime()
        layoutActive = true
        startTimer()
    }

    /// 更新状态、子任务与视觉；frame 由 PetView 的 layoutPlate 统一摆放
    func apply(mood: Mood, scale s: CGFloat, backing: CGFloat, items newItems: [PlateItem] = []) {
        let itemsKey = newItems.map { "\($0.icon):\($0.label):\($0.stack):\($0.more)" }.joined(separator: ",")
        let key = "\(mood.rawValue)|\(s)|\(backing)|\(itemsKey)"
        guard key != lastKey else { return }
        let first = lastKey.isEmpty
        let oldMood = currentMood
        let oldItems = items
        let oldScale = uiScale
        let oldBacking = iconBacking
        let oldShowsItems = oldMood == .working && !oldItems.isEmpty
        let oldItemsKey = oldItems.map { "\($0.icon):\($0.label):\($0.stack):\($0.more)" }.joined(separator: ",")
        let moodChanged = oldMood != mood
        lastKey = key
        currentMood = mood
        uiScale = s
        iconBacking = backing
        items = newItems

        let modeChanged = oldShowsItems != showsItems
        let visualTransition = !first && (moodChanged || modeChanged)
        let chipsChanged = !first && showsItems && (itemsKey != oldItemsKey || moodChanged)

        if visualTransition {
            outgoingVisual = oldShowsItems ? nil : MoodVisual.of(oldMood)
            if moodChanged && !oldShowsItems {
                captureOutgoingIcon(MoodVisual.of(oldMood), scale: oldScale, backing: oldBacking)
            }
        } else {
            outgoingVisual = nil
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateLayers(enterChips: chipsChanged)
        CATransaction.commit()
        needsDisplay = true
        syncPulseAnimation()

        if visualTransition {
            contentStart = CACurrentMediaTime()
            contentActive = true
            if moodChanged && !showsItems {
                animateIconEnter(scale: s)
            }
            startTimer()
        }

        guard !first, moodChanged else { return }
        layer?.removeAnimation(forKey: "bump")
        layer?.removeAnimation(forKey: "shake")
        if mood == .error {
            let a = CAKeyframeAnimation(keyPath: "transform.translation.x")
            let d = 3 * s
            a.values = [0, -d, d, -d * 0.66, d * 0.66, 0]
            a.duration = 0.4
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer?.add(a, forKey: "shake")
        } else {
            let a = CAKeyframeAnimation(keyPath: "transform.scale")
            a.values = [1, 1.08, 1]
            a.keyTimes = [0, 0.45, 1]
            a.duration = 0.22
            a.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer?.add(a, forKey: "bump")
        }
    }

    private static func easeInOut(_ t: CGFloat) -> CGFloat {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    private static func easeOut(_ t: CGFloat) -> CGFloat {
        1 - pow(1 - t, 3)
    }

    private func startTimer() {
        guard displayTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        displayTimer = timer
    }

    private func stopTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }

    private func finishContentTransition() {
        contentActive = false
        outgoingVisual = nil
        outgoingIconLayer.removeAllAnimations()
        outgoingIconLayer.isHidden = true
        needsDisplay = true
    }

    private func tick() {
        let now = CACurrentMediaTime()
        var needsDraw = false
        if layoutActive {
            let raw = min(1, max(0, CGFloat((now - layoutStart) / Self.widthDur)))
            let e = Self.easeInOut(raw)
            let w = layoutFrom.width + (layoutTarget.width - layoutFrom.width) * e
            frame = NSRect(x: layoutTarget.midX - w / 2, y: layoutTarget.minY, width: w, height: layoutTarget.height)
            needsDraw = true
            if raw >= 1 {
                frame = layoutTarget
                layoutActive = false
            }
        }
        if contentActive {
            let raw = (now - contentStart) / Self.contentDur
            needsDraw = true
            if raw >= 1 { finishContentTransition() }
        }
        if needsDraw { needsDisplay = true }
        if !layoutActive && !contentActive { stopTimer() }
    }

    private func captureOutgoingIcon(_ vis: MoodVisual, scale: CGFloat, backing: CGFloat) {
        guard let img = iconImage(name: vis.icon, color: vis.color, scale: scale, backing: backing) else { return }
        let size = Self.iconSize * scale
        outgoingIconLayer.removeAllAnimations()
        outgoingIconLayer.contents = img
        outgoingIconLayer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        outgoingIconLayer.position = CGPoint(
            x: (Self.marginX + Self.singlePadLeft + Self.badgeSize / 2) * scale,
            y: (Self.marginY + Self.plateH / 2) * scale
        )
        outgoingIconLayer.isHidden = false
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.0
        fade.duration = 0.18
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        outgoingIconLayer.add(fade, forKey: "fadeOut")
    }

    private func animateIconEnter(scale s: CGFloat) {
        iconLayer.removeAnimation(forKey: "enterFade")
        iconLayer.removeAnimation(forKey: "enterRise")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.20
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        iconLayer.add(fade, forKey: "enterFade")
        let rise = CABasicAnimation(keyPath: "transform.translation.y")
        rise.fromValue = NSNumber(value: Double(-3 * s))
        rise.toValue = NSNumber(value: 0.0)
        rise.duration = 0.24
        rise.timingFunction = CAMediaTimingFunction(name: .easeOut)
        iconLayer.add(rise, forKey: "enterRise")
    }

    private func updateLayers(enterChips: Bool) {
        if showsItems {
            // 多子任务：单状态图标让位给子任务芯片层
            iconLayer.contents = nil
            iconLayer.isHidden = true
            iconLayer.removeAnimation(forKey: "pulse")
            rebuildChipLayers(animateEntry: enterChips)
        } else {
            chipLayers.forEach(retireChipLayer)
            chipLayers.removeAll()
            iconLayer.isHidden = false
            updateIconContents()
            layoutIconLayer()
        }
    }

    /// 退出中的子任务芯片淡出后再移除，避免状态切换时整排字瞬间消失
    private func retireChipLayer(_ l: CALayer) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = (l.presentation()?.opacity ?? 1.0)
        fade.toValue = 0.0
        fade.duration = 0.14
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        l.opacity = 0
        CATransaction.commit()
        l.add(fade, forKey: "fadeOut")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak l] in l?.removeFromSuperlayer() }
    }

    private func iconImage(name: String, color: NSColor, scale s: CGFloat, backing: CGFloat) -> CGImage? {
        let c = color.usingColorSpace(.sRGB) ?? color
        let key = "\(name)|\(s)|\(backing)|\(c.redComponent),\(c.greenComponent),\(c.blueComponent),\(c.alphaComponent)"
        if let cached = iconCache[key] { return cached }
        if let img = HudIcons.cgImage(name: name, size: Self.iconSize * s, color: color, backing: backing) {
            if iconCache.count > 80 { iconCache.removeAll() }
            iconCache[key] = img
            return img
        }
        return nil
    }

    private func updateIconContents() {
        let vis = MoodVisual.of(currentMood)
        if let img = iconImage(name: vis.icon, color: vis.color, scale: uiScale, backing: iconBacking) {
            iconLayer.contents = img
        }
    }

    private func layoutIconLayer() {
        let s = uiScale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let size = Self.iconSize * s
        iconLayer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
        iconLayer.position = CGPoint(
            x: (Self.marginX + Self.singlePadLeft + Self.badgeSize / 2) * s,
            y: (Self.marginY + Self.plateH / 2) * s
        )
        CATransaction.commit()
    }

    /// 把单个字（或符号）画成小位图，按层缓存；每个字一层才能做出从左到右的波浪弹跳
    private func glyphImage(_ text: String, font: NSFont, color: NSColor) -> (CGImage, CGSize)? {
        let backing = iconBacking
        let key = "\(text)|\(font.fontName)|\(font.pointSize)|\(color.description)|\(backing)"
        if let cached = glyphCache[key] { return cached }
        let w = textWidth(text, font)
        let h = ceil((text as NSString).size(withAttributes: [.font: font]).height)
        let pad: CGFloat = 1
        let ptsW = ceil((w + pad * 2) * backing) / backing
        let ptsH = ceil((h + pad * 2) * backing) / backing
        let pxW = max(1, Int((ptsW * backing).rounded()))
        let pxH = max(1, Int((ptsH * backing).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        cg.scaleBy(x: backing, y: backing)
        cg.clear(CGRect(x: 0, y: 0, width: pxW, height: pxH))
        let ns = NSGraphicsContext(cgContext: cg, flipped: false)
        let old = NSGraphicsContext.current
        NSGraphicsContext.current = ns
        (text as NSString).draw(at: NSPoint(x: pad, y: pad), withAttributes: [.font: font, .foregroundColor: color])
        NSGraphicsContext.current = old
        guard let img = cg.makeImage() else { return nil }
        let res = (img, CGSize(width: ptsW, height: ptsH))
        if glyphCache.count > 400 { glyphCache.removeAll() }
        glyphCache[key] = res
        return res
    }

    /// 照搬旧版头顶气泡的波浪：图标和每一个字各占一层，从左到右依次晚 0.08s 弹起 3px
    private func rebuildChipLayers(animateEntry: Bool) {
        chipLayers.forEach(retireChipLayer)
        chipLayers.removeAll()
        guard showsItems, let host = layer else { return }
        let s = uiScale
        let centerY = (Self.marginY + Self.plateH / 2) * s
        var x = (Self.marginX + Self.multiPadLeft) * s
        let now = CACurrentMediaTime()
        let chipColor = MoodVisual.of(.working).color
        let textColor = hudColor(0x6b5440)
        let moreColor = hudColor(0x8f7560)
        var waveIndex = 0

        func addWaveLayer(_ img: CGImage, _ size: CGSize, centerX: CGFloat) {
            let l = CALayer()
            l.bounds = CGRect(origin: .zero, size: size)
            l.position = CGPoint(x: centerX, y: centerY)
            l.contents = img
            l.contentsScale = iconBacking
            l.contentsGravity = .resize
            l.isOpaque = false
            host.addSublayer(l)
            chipLayers.append(l)

            if animateEntry {
                let fadeIn = CABasicAnimation(keyPath: "opacity")
                fadeIn.fromValue = 0.0
                fadeIn.toValue = 1.0
                fadeIn.duration = 0.18
                fadeIn.timingFunction = CAMediaTimingFunction(name: .easeOut)
                l.add(fadeIn, forKey: "enterFade")
            }

            let wave = CAKeyframeAnimation(keyPath: "transform.translation.y")
            let lift = 3 * s
            wave.values = [NSNumber(value: 0.0), NSNumber(value: Double(lift)), NSNumber(value: 0.0), NSNumber(value: 0.0)]
            wave.keyTimes = [0, 0.3, 0.6, 1]
            wave.duration = 1.2
            wave.beginTime = now + Double(waveIndex) * 0.08
            wave.repeatCount = .infinity
            wave.timingFunctions = [
                CAMediaTimingFunction(name: .easeInEaseOut),
                CAMediaTimingFunction(name: .easeInEaseOut),
                CAMediaTimingFunction(name: .linear),
            ]
            wave.fillMode = .both
            wave.isRemovedOnCompletion = false
            l.add(wave, forKey: "wave")
            waveIndex += 1
        }

        for (i, item) in items.enumerated() {
            if i > 0 { x += Self.chipGap * s }
            if item.more > 0 {
                let font = moreFont(s)
                for ch in item.text {
                    let g = String(ch)
                    guard let (img, size) = glyphImage(g, font: font, color: moreColor) else { continue }
                    let w = textWidth(g, font)
                    addWaveLayer(img, size, centerX: x + w / 2)
                    x += w
                }
                continue
            }
            let iconSide = Self.iconSize * s
            if let img = HudIcons.cgImage(name: item.icon, size: iconSide, color: chipColor, backing: iconBacking) {
                addWaveLayer(img, CGSize(width: iconSide, height: iconSide), centerX: x + iconSide / 2)
            }
            x += (Self.iconSize + Self.chipIconGap) * s
            let font = chipFont(s)
            for ch in item.text {
                let g = String(ch)
                guard let (img, size) = glyphImage(g, font: font, color: textColor) else { continue }
                let w = textWidth(g, font)
                addWaveLayer(img, size, centerX: x + w / 2)
                x += w
            }
        }
    }

    private func syncPulseAnimation() {
        iconLayer.removeAnimation(forKey: "pulse")
        guard currentMood == .waiting, !showsItems else { return }
        let op = CAKeyframeAnimation(keyPath: "opacity")
        op.values = [1, 0.55, 1]
        op.keyTimes = [0, 0.5, 1]
        let sc = CAKeyframeAnimation(keyPath: "transform.scale")
        sc.values = [1, 1.2, 1]
        sc.keyTimes = [0, 0.5, 1]
        let g = CAAnimationGroup()
        g.animations = [op, sc]
        g.duration = 1.15
        g.repeatCount = .infinity
        g.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        iconLayer.add(g, forKey: "pulse")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let s = uiScale
        let vis = MoodVisual.of(currentMood)
        let alpha: CGFloat = currentMood == .offline ? 0.78 : (currentMood == .connecting ? 0.86 : 1)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.setAlpha(alpha)

        let now = CACurrentMediaTime()
        let p: CGFloat = contentActive
            ? Self.easeOut(CGFloat(min(1, max(0, (now - contentStart) / Self.contentDur))))
            : 1
        let oldVis = outgoingVisual ?? vis

        let marginX = Self.marginX * s
        let marginY = Self.marginY * s
        let plateH = Self.plateH * s
        let plateRect = NSRect(x: marginX, y: marginY, width: bounds.width - marginX * 2, height: plateH)
        let radius = Self.radius * s
        let bgOpacity = max(0, min(1, bubbleOpacity))

        // 动森感纸团胶囊：无尾巴（尾巴只属于说话气泡），纸面与台词气泡同一套质感
        let panelPath = NSBezierPath(roundedRect: plateRect, xRadius: radius, yRadius: radius)
        let creamTopA = Self.creamTop.withAlphaComponent(bgOpacity)
        let creamBottomA = Self.creamBottom.withAlphaComponent(bgOpacity)
        let lineA = Self.lineColor.withAlphaComponent(0.42 * bgOpacity)
        // 柔和暖棕投影（不用黑色硬阴影）
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1.8 * s), blur: 6 * s, color: hudColor(0x5e462c, 0.22 * bgOpacity).cgColor)
        creamBottomA.setFill()
        panelPath.fill()
        ctx.restoreGState()

        // 米白纸面渐变：上亮下暖
        if let grad = NSGradient(starting: creamTopA, ending: creamBottomA) {
            grad.draw(in: panelPath, angle: -90)
        }
        // 极浅暖棕细线（替代原来的深棕硬描边）
        lineA.setStroke()
        panelPath.lineWidth = Self.lineW * s
        panelPath.stroke()

        // 等你确认：外圈带一圈很淡的琥珀提示光（柔和发光，不是硬边框）
        if vis.isAlert {
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 3.5 * s, color: vis.color.withAlphaComponent(0.34).cgColor)
            vis.color.withAlphaComponent(0.28).setStroke()
            panelPath.lineWidth = 1.6 * s
            panelPath.stroke()
            ctx.restoreGState()
        }

        // 单状态左侧圆徽章：浅色底 + 深色像素图标
        if !showsItems {
            let badgeSide = Self.badgeSize * s
            let badgeRect = NSRect(
                x: marginX + Self.singlePadLeft * s,
                y: marginY + (plateH - badgeSide) / 2,
                width: badgeSide,
                height: badgeSide
            )
            let oldTint = oldVis.tint
            let newTint = vis.tint
            let tint = oldTint.blended(withFraction: p, of: newTint) ?? newTint
            tint.setFill()
            NSBezierPath(ovalIn: badgeRect).fill()
        }

        // 单状态词：旧词上移淡出，新词从下方淡入上移；按牌面裁切，配合外框伸缩像卷帘一样露出文字
        // （干活中且有多枚子任务时由芯片层负责显示）
        ctx.saveGState()
        let clipRect = plateRect.insetBy(dx: 1 * s, dy: 1 * s)
        NSBezierPath(roundedRect: clipRect, xRadius: max(0, radius - 1 * s), yRadius: max(0, radius - 1 * s)).addClip()
        let font = labelFont(s)
        let tx = marginX + (Self.singlePadLeft + Self.badgeSize + Self.iconGap) * s
        let midY = plateRect.midY
        if let out = outgoingVisual, p < 0.999 {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: out.color.withAlphaComponent(1 - p)]
            let text = out.label as NSString
            let th = text.size(withAttributes: attrs).height
            text.draw(at: NSPoint(x: tx, y: midY - th / 2 + 2 * s * p), withAttributes: attrs)
        }
        if !showsItems {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: vis.color.withAlphaComponent(p)]
            let text = vis.label as NSString
            let th = text.size(withAttributes: attrs).height
            text.draw(at: NSPoint(x: tx, y: midY - th / 2 - (1 - p) * 3 * s), withAttributes: attrs)
        }
        ctx.restoreGState()
        ctx.restoreGState()
    }


}

// MARK: - 完成彩屑/彩带（图层池复用，用完整批图层隐藏待命，不随状态牌隐藏而消失）

final class ConfettiEmitter {
    private var confettiPieces: [CALayer] = []
    private var confettiRibbons: [CALayer] = []
    private var sparksGeneration = 0

    func play(host: CALayer, rect: CGRect, scale s: CGFloat) {
        guard rect.width > 1 else { return }
        let colors: [NSColor] = [
            hudColor(0x7dd9c4), hudColor(0xffd27a), hudColor(0xff9bb0),
            hudColor(0x8fd0ee), hudColor(0xc4b0ff), hudColor(0xffb27a),
        ]
        let plateW = rect.width
        let originY = rect.minY + (FootStatusPlateView.marginY + FootStatusPlateView.plateH * 0.72) * s
        let leftX = rect.minX + max(12 * s, plateW * 0.16)
        let rightX = rect.minX + plateW - max(12 * s, plateW * 0.16)
        let gen = sparksGeneration + 1
        sparksGeneration = gen

        func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat.random(in: a...b) }

        /// 抛物线轨迹：起始向上向外喷，随后受重力落下
        func path(origin: CGPoint, angleDeg: CGFloat, speed: CGFloat, gravity: CGFloat, duration: Double, wobble: CGFloat, phase: CGFloat) -> [CGPoint] {
            let a = angleDeg * .pi / 180
            let vx = cos(a) * speed
            let vy = sin(a) * speed
            let steps = 18
            var pts: [CGPoint] = []
            for k in 0...steps {
                let t = CGFloat(k) / CGFloat(steps) * CGFloat(duration)
                let x = origin.x + vx * t + sin(CGFloat(k) * 0.85 + phase) * wobble * min(1, t)
                let y = origin.y + vy * t - 0.5 * gravity * t * t
                pts.append(CGPoint(x: x, y: y))
            }
            return pts
        }

        func attach(_ box: CALayer, duration: Double) {
            // 终态写进模型层：透明度模型值已是 0，动画结束后即使清理回调被耽误或被新一次礼花打断，也不会残留可见图层
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0.85, 0]
            fade.keyTimes = [0, 0.6, 0.82, 1]
            fade.duration = duration
            box.add(fade, forKey: "fade")
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.12) { [weak self, weak box] in
                guard let self, self.sparksGeneration == gen else { return }
                box?.sublayers?.forEach { $0.removeAllAnimations() }
                box?.removeAllAnimations()
                box?.isHidden = true
            }
        }

        // 首次触发时把整套彩屑/彩带图层建好，之后只重置属性与动画、复用同一批图层
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while confettiPieces.count < 24 {
            let box = CALayer()
            let piece = CALayer()
            box.addSublayer(piece)
            box.isHidden = true
            host.addSublayer(box)
            confettiPieces.append(box)
        }
        while confettiRibbons.count < 7 {
            let box = CALayer()
            let rib = CAShapeLayer()
            box.addSublayer(rib)
            box.isHidden = true
            host.addSublayer(box)
            confettiRibbons.append(box)
        }
        CATransaction.commit()

        // 彩色碎屑：小方片 / 圆片，边飞边翻转
        for i in 0..<24 {
            let box = confettiPieces[i]
            let piece = box.sublayers?.first as? CALayer
            let fromLeft = i % 2 == 0
            let origin = CGPoint(x: fromLeft ? leftX : rightX, y: originY)
            let angle = fromLeft ? rnd(76, 128) : rnd(52, 104)
            let speed = rnd(210, 370) * s
            let gravity = rnd(420, 540) * s
            let duration = Double(rnd(0.95, 1.35))
            let size = CGSize(width: rnd(4.2, 7.2) * s, height: rnd(3.2, 6.4) * s)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            box.removeAllAnimations()
            piece?.removeAllAnimations()
            let flyPoints = path(origin: origin, angleDeg: angle, speed: speed, gravity: gravity, duration: duration, wobble: 0, phase: 0)
            box.isHidden = false
            box.opacity = 0
            box.transform = CATransform3DIdentity
            box.bounds = CGRect(origin: .zero, size: size)
            box.position = flyPoints.last ?? origin
            piece?.bounds = box.bounds
            piece?.position = CGPoint(x: size.width / 2, y: size.height / 2)
            piece?.backgroundColor = colors[i % colors.count].cgColor
            piece?.cornerRadius = (i % 4 == 0) ? min(size.width, size.height) / 2 : 1.1 * s
            CATransaction.commit()

            let fly = CAKeyframeAnimation(keyPath: "position")
            fly.values = flyPoints.map { NSValue(point: $0) }
            fly.duration = duration
            fly.timingFunction = CAMediaTimingFunction(name: .linear)
            box.add(fly, forKey: "fly")

            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0.0
            spin.toValue = Double(rnd(-5.5, 5.5))
            spin.duration = duration
            box.add(spin, forKey: "spin")

            let flutter = CAKeyframeAnimation(keyPath: "transform.scale.x")
            flutter.values = [1.0, 0.3, 1.0, 0.45, 1.0]
            flutter.duration = Double(rnd(0.22, 0.4))
            flutter.repeatCount = .infinity
            piece?.add(flutter, forKey: "flutter")

            attach(box, duration: duration)
        }

        // 彩带：弯曲细条，更轻更慢，边扭转边飘落
        for i in 0..<7 {
            let box = confettiRibbons[i]
            let rib = box.sublayers?.first as? CAShapeLayer
            let fromLeft = i % 2 == 0
            let origin = CGPoint(x: fromLeft ? leftX : rightX, y: originY)
            let angle = fromLeft ? rnd(74, 118) : rnd(62, 106)
            let speed = rnd(260, 410) * s
            let gravity = rnd(300, 390) * s
            let duration = Double(rnd(1.25, 1.75))
            let w = 10 * s
            let h = rnd(17, 27) * s
            let phase = rnd(0, 6.28)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            box.removeAllAnimations()
            rib?.removeAllAnimations()
            let flyPoints = path(origin: origin, angleDeg: angle, speed: speed, gravity: gravity, duration: duration, wobble: 5 * s, phase: phase)
            box.isHidden = false
            box.opacity = 0
            box.transform = CATransform3DIdentity
            box.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            box.position = flyPoints.last ?? origin
            let p = CGMutablePath()
            let steps = 12
            for k in 0...steps {
                let t = CGFloat(k) / CGFloat(steps)
                let x = w / 2 + sin(t * .pi * 2.4 + phase) * w * 0.32
                let y = t * h
                if k == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            rib?.frame = box.bounds
            rib?.path = p
            rib?.fillColor = nil
            rib?.strokeColor = colors[(i + 2) % colors.count].cgColor
            rib?.lineWidth = rnd(2.8, 3.8) * s
            rib?.lineCap = .round
            rib?.lineJoin = .round
            CATransaction.commit()

            let fly = CAKeyframeAnimation(keyPath: "position")
            fly.values = flyPoints.map { NSValue(point: $0) }
            fly.duration = duration
            fly.timingFunction = CAMediaTimingFunction(name: .linear)
            box.add(fly, forKey: "fly")

            let twirl = CABasicAnimation(keyPath: "transform.rotation.z")
            twirl.fromValue = 0.0
            twirl.toValue = Double(rnd(-3.4, 3.4))
            twirl.duration = duration
            box.add(twirl, forKey: "twirl")

            let twist = CAKeyframeAnimation(keyPath: "transform.scale.x")
            twist.values = [1.0, 0.25, 0.85, 0.35, 1.0]
            twist.duration = Double(rnd(0.32, 0.5))
            twist.repeatCount = .infinity
            rib?.add(twist, forKey: "twist")

            attach(box, duration: duration)
        }
    }
}

// MARK: - 头顶台词气泡（动森风：暖米白纸团 + 左上豆形情绪名牌 + 圆润小尾巴）

/// 台词文字单独一层：逐字显现时只重绘这块文字图层，纸面/投影/名牌不跟着重画
private final class BubbleTextView: NSView {
    var fullAttr: NSAttributedString = NSAttributedString()
    var prefixLengths: [Int] = [0]
    var plainCount: Int = 0
    var revealedCount: Int = Int.max {
        didSet { if oldValue != revealedCount { needsDisplay = true } }
    }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard fullAttr.length > 0 else { return }
        let attr: NSAttributedString
        if revealedCount < plainCount {
            let n = max(0, min(revealedCount, prefixLengths.count - 1))
            let len = prefixLengths[n]
            attr = len > 0 ? fullAttr.attributedSubstring(from: NSRange(location: 0, length: len)) : NSAttributedString()
        } else {
            attr = fullAttr
        }
        if attr.length > 0 {
            attr.draw(with: bounds, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine], context: nil)
        }
    }
}

final class SpeechBubbleView: NSView {
    static let maxPanelW: CGFloat = 280
    static let minPanelW: CGFloat = 96
    static let maxLines: Int = 3
    static let tailH: CGFloat = 6
    static let marginX: CGFloat = 8
    static let topExtra: CGFloat = 14
    private static let padLeft: CGFloat = 16
    private static let padRight: CGFloat = 16
    private static let padTop: CGFloat = 19
    private static let padBottom: CGFloat = 12
    private static let lineSpacing: CGFloat = 3.5
    private static let lineW: CGFloat = 1
    private static let ink = hudColor(0x6b5440)
    private static let creamTop = hudColor(0xfffff8)
    private static let creamBottom = hudColor(0xfbf4e4)
    private static let lineColor = hudColor(0xb89b7a, 0.42)
    private static let emphasisColor = hudColor(0x2c8f9e)
    private static let maxTextW: CGFloat = maxPanelW - padLeft - padRight

    var line: String = ""
    var emotion: SpeechEmotion = .normal
    var uiScale: CGFloat = 1
    var bubbleOpacity: CGFloat = 1
    var visible = false
    /// 当前逐字显现到第几个可见字符（Int.max 表示整句直接显示）
    var revealedCount: Int = Int.max
    private var revealWork: DispatchWorkItem?
    private var revealToken = 0

    // 换台词 / 情绪 / 缩放 / 透明度 / 尺寸时重算一次整句排版；纸面只在那时重画一次
    private struct RenderCache {
        var key: String = ""
        var panelRect: NSRect = .zero
        var textRect: NSRect = .zero
        var plainCount: Int = 0
        var fullAttr: NSAttributedString = NSAttributedString()
        /// 每个可见字符（组合字符）结束处的 UTF-16 偏移，下标 0 为空前缀
        var prefixLengths: [Int] = [0]
    }
    private var cache = RenderCache()
    private let textView = BubbleTextView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        textView.wantsLayer = true
        addSubview(textView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func textFont(_ s: CGFloat) -> NSFont {
        hudRoundedFont(13.5 * s, weight: .bold)
    }

    private func beanFont(_ s: CGFloat) -> NSFont {
        hudRoundedFont(10.5 * s, weight: .heavy)
    }

    private func lineHeight(_ s: CGFloat) -> CGFloat {
        let f = textFont(s)
        return ceil(f.ascender - f.descender + f.leading)
    }

    private func attributes(_ s: CGFloat, lineBreak: NSLineBreakMode) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = Self.lineSpacing * s
        style.lineBreakMode = lineBreak
        return [.font: textFont(s), .foregroundColor: Self.ink, .paragraphStyle: style]
    }

    private func chromeWidth(_ s: CGFloat) -> CGFloat {
        (Self.padLeft + Self.padRight) * s
    }

    /// 去掉 AI 强调标记 [[...]] 后的纯文本（用于量宽高，标记本身不占位）
    private var plainLine: String {
        line.replacingOccurrences(of: "[[", with: "").replacingOccurrences(of: "]]", with: "")
    }

    /// 把 [[重点]] 解析成青蓝色强调文案，其余保持暖棕
    private func styledText(scale s: CGFloat) -> NSAttributedString {
        let base = attributes(s, lineBreak: .byWordWrapping)
        let plain = plainLine
        let result = NSMutableAttributedString()
        var idx = line.startIndex
        while idx < line.endIndex {
            if let open = line.range(of: "[[", range: idx..<line.endIndex) {
                if open.lowerBound > idx {
                    result.append(NSAttributedString(string: String(line[idx..<open.lowerBound]), attributes: base))
                }
                let afterOpen = open.upperBound
                if let close = line.range(of: "]]", range: afterOpen..<line.endIndex) {
                    let inner = String(line[afterOpen..<close.lowerBound])
                    if !inner.isEmpty {
                        var hi = base
                        hi[.foregroundColor] = Self.emphasisColor
                        result.append(NSAttributedString(string: inner, attributes: hi))
                    }
                    idx = close.upperBound
                } else {
                    let rest = String(line[afterOpen...]).replacingOccurrences(of: "]]", with: "")
                    if !rest.isEmpty { result.append(NSAttributedString(string: rest, attributes: base)) }
                    break
                }
            } else {
                let rest = String(line[idx...]).replacingOccurrences(of: "]]", with: "")
                if !rest.isEmpty { result.append(NSAttributedString(string: rest, attributes: base)) }
                break
            }
        }
        if result.length == 0 {
            return NSAttributedString(string: plain.isEmpty ? "…" : plain, attributes: base)
        }
        return result
    }

    func measuredPanelWidth(_ s: CGFloat) -> CGFloat {
        let text = plainLine.isEmpty ? "…" : plainLine
        let natural = ceil((text as NSString).size(withAttributes: [.font: textFont(s)]).width)
        let textW = min(Self.maxTextW * s, max(20 * s, natural))
        return ceil(min(Self.maxPanelW * s, max(Self.minPanelW * s, chromeWidth(s) + textW)))
    }

    private func textAreaSize(panelW: CGFloat, s: CGFloat) -> CGSize {
        let textW = max(10, panelW - chromeWidth(s))
        let attr = styledText(scale: s)
        let maxH = lineHeight(s) * CGFloat(Self.maxLines) + Self.lineSpacing * s * CGFloat(Self.maxLines - 1)
        let rect = attr.boundingRect(with: CGSize(width: textW, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        let h = min(ceil(rect.height), maxH)
        return CGSize(width: textW, height: max(lineHeight(s), h))
    }

    func measuredPanelHeight(panelW: CGFloat, scale s: CGFloat) -> CGFloat {
        let ts = textAreaSize(panelW: panelW, s: s)
        return ceil((Self.padTop + Self.padBottom) * s + ts.height)
    }

    /// 整个视图尺寸（含左右投影留白、头顶名牌凸出、底部小尾巴）
    func frameSize(scale s: CGFloat) -> NSSize {
        let panelW = measuredPanelWidth(s)
        let panelH = measuredPanelHeight(panelW: panelW, scale: s)
        return NSSize(width: panelW + Self.marginX * 2 * s, height: Self.tailH * s + panelH + Self.topExtra * s)
    }

    /// 本地逐字显现：气泡外框已按完整台词固定，只逐步揭示文字，不改变宽高和换行
    func startTypewriter() {
        revealWork?.cancel()
        revealWork = nil
        revealToken += 1
        let token = revealToken
        let total = plainLine.count
        guard total > 0 else {
            revealedCount = 0
            textView.revealedCount = 0
            needsDisplay = true
            return
        }
        revealedCount = 0
        textView.revealedCount = 0
        needsDisplay = true
        scheduleReveal(token: token, delay: revealInterval(total: total))
    }

    func stopTypewriter(showAll: Bool = true) {
        revealToken += 1
        revealWork?.cancel()
        revealWork = nil
        if showAll {
            revealedCount = Int.max
            textView.revealedCount = Int.max
        }
    }

    private func revealInterval(total: Int) -> Double {
        max(0.022, min(0.035, 0.5 / Double(max(1, total))))
    }

    private func scheduleReveal(token: Int, delay: Double) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.revealToken == token else { return }
            let total = self.plainLine.count
            guard self.revealedCount < total else {
                self.revealWork = nil
                return
            }
            self.revealedCount += 1
            // 只重绘文字图层，纸面与名牌保持原样
            self.textView.revealedCount = self.revealedCount
            var extra = 0.0
            let plain = self.plainLine
            if let idx = plain.index(plain.startIndex, offsetBy: self.revealedCount - 1, limitedBy: plain.endIndex), idx < plain.endIndex {
                let ch = plain[idx]
                if "，。！？…、；：～,!?.;:".contains(ch) { extra = 0.08 }
            }
            self.scheduleReveal(token: token, delay: self.revealInterval(total: max(1, total)) + extra)
        }
        revealWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// 缓存键变化（换台词 / 情绪 / 缩放 / 透明度 / 尺寸）时重算一次整句排版并同步文字图层
    private func prepareCacheIfNeeded() {
        let s = uiScale
        let opacity = max(0, min(1, bubbleOpacity))
        let key = "\(line)|\(emotion.rawValue)|\(s)|\(opacity)|\(bounds.width)x\(bounds.height)"
        guard key != cache.key else { return }
        let marginX = Self.marginX * s
        let panelW = bounds.width - marginX * 2
        let panelH = measuredPanelHeight(panelW: panelW, scale: s)
        let panelRect = NSRect(x: marginX, y: Self.tailH * s, width: panelW, height: panelH)
        let textRect = NSRect(
            x: panelRect.minX + Self.padLeft * s,
            y: panelRect.minY + Self.padBottom * s,
            width: panelRect.width - (Self.padLeft + Self.padRight) * s,
            height: panelRect.height - Self.padTop * s - Self.padBottom * s
        )
        let fullAttr = styledText(scale: s)
        var ends: [Int] = [0]
        let ns = fullAttr.string as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byComposedCharacterSequences) { _, range, _, _ in
            ends.append(range.location + range.length)
        }
        var next = RenderCache()
        next.key = key
        next.panelRect = panelRect
        next.textRect = textRect
        next.plainCount = plainLine.count
        next.fullAttr = fullAttr
        next.prefixLengths = ends
        cache = next
        textView.frame = textRect
        textView.fullAttr = fullAttr
        textView.prefixLengths = ends
        textView.plainCount = next.plainCount
        textView.revealedCount = revealedCount
        textView.needsDisplay = true
    }

    /// 纸面、投影、渐变描边和情绪名牌只在新台词/换状态时画一次，逐字显现不经过这里
    private func drawChrome(ctx: CGContext, panelRect: NSRect, s: CGFloat, opacity: CGFloat) {
        let radius = 20 * s
        let midX = bounds.midX
        let creamTopA = Self.creamTop.withAlphaComponent(opacity)
        let creamBottomA = Self.creamBottom.withAlphaComponent(opacity)
        let lineA = Self.lineColor.withAlphaComponent(0.42 * opacity)

        ctx.saveGState()

        // 纸团：圆角面板 + 圆润小尖尾；尾巴两条描边起点严格落在气泡底边上，接缝齐平无台阶
        let panelPath = NSBezierPath(roundedRect: panelRect, xRadius: radius, yRadius: radius)
        let baseY = panelRect.minY
        let tipY = 0.6 * s
        let baseHalf = 8.5 * s
        // 填色路径：顶部略伸进纸面，盖住底边描边中间那一段
        let tailFill = NSBezierPath()
        tailFill.move(to: NSPoint(x: midX - baseHalf, y: baseY + 1.6 * s))
        tailFill.curve(to: NSPoint(x: midX + 0.4 * s, y: tipY),
                       controlPoint1: NSPoint(x: midX - baseHalf * 0.42, y: baseY - 1.6 * s),
                       controlPoint2: NSPoint(x: midX - 1.3 * s, y: tipY + 0.9 * s))
        tailFill.curve(to: NSPoint(x: midX + baseHalf, y: baseY + 1.6 * s),
                       controlPoint1: NSPoint(x: midX + 1.8 * s, y: tipY + 0.9 * s),
                       controlPoint2: NSPoint(x: midX + baseHalf * 0.42, y: baseY - 1.6 * s))
        tailFill.close()
        // 描边路径：起点/终点正好压在气泡底边（y == baseY），和底边线条自然衔接
        let tailEdge = NSBezierPath()
        tailEdge.move(to: NSPoint(x: midX - baseHalf, y: baseY))
        tailEdge.curve(to: NSPoint(x: midX + 0.4 * s, y: tipY),
                       controlPoint1: NSPoint(x: midX - baseHalf * 0.42, y: baseY - 1.6 * s),
                       controlPoint2: NSPoint(x: midX - 1.3 * s, y: tipY + 0.9 * s))
        tailEdge.curve(to: NSPoint(x: midX + baseHalf, y: baseY),
                       controlPoint1: NSPoint(x: midX + 1.8 * s, y: tipY + 0.9 * s),
                       controlPoint2: NSPoint(x: midX + baseHalf * 0.42, y: baseY - 1.6 * s))

        // 柔和暖棕投影（无黑色硬边）；透明度只作用于纸面，文字和名牌始终保持清晰
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2.2 * s), blur: 7.5 * s, color: hudColor(0x5e462c, 0.22 * opacity).cgColor)
        creamBottomA.setFill()
        panelPath.fill()
        tailFill.fill()
        ctx.restoreGState()

        // 米白纸面渐变
        if let grad = NSGradient(starting: creamTopA, ending: creamBottomA) {
            grad.draw(in: panelPath, angle: -90)
        }
        lineA.setStroke()
        panelPath.lineWidth = Self.lineW * s
        panelPath.stroke()
        // 尾巴填色盖住胶囊底边中间一段，再只描尾巴两侧曲线
        creamBottomA.setFill()
        tailFill.fill()
        lineA.setStroke()
        tailEdge.lineWidth = Self.lineW * s
        tailEdge.stroke()

        // 左上豆形情绪名牌（借自动森角色名条：斜贴、白字白图标）
        drawBeanTag(ctx: ctx, panelRect: panelRect, s: s)
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard visible, !line.isEmpty, bounds.width > 1, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let opacity = max(0, min(1, bubbleOpacity))
        guard opacity > 0.001 else { return }
        prepareCacheIfNeeded()
        drawChrome(ctx: ctx, panelRect: cache.panelRect, s: uiScale, opacity: opacity)
    }

    private func drawBeanTag(ctx: CGContext, panelRect: NSRect, s: CGFloat) {
        let ev = EmotionVisual.of(emotion)
        let font = beanFont(s)
        let word = ev.word as NSString
        let wordSize = word.size(withAttributes: [.font: font])
        let beanH = 19 * s
        let iconSide = 10 * s
        let padL = 9 * s
        let padR = 11 * s
        let gap = 4 * s
        let beanW = padL + iconSide + gap + ceil(wordSize.width) + padR
        // 贴在气泡左上角、略高于顶边
        let center = CGPoint(x: panelRect.minX + 16 * s + beanW / 2, y: panelRect.maxY - 1 * s)

        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        // 动森名牌：向左上微翘（屏幕逆时针 4°），左下角保持小圆角的非对称纸签形状
        ctx.rotate(by: 0.07)
        let x0 = -beanW / 2, y0 = -beanH / 2, x1 = beanW / 2, y1 = beanH / 2
        let rTL = beanH / 2, rTR = beanH / 2, rBR = beanH / 2
        // 设计稿左下角是尖角：只留极小圆角保留柔和感，其余三角仍是全圆角
        let rBL = 2 * s
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x0 + rTL, y: y1))
        path.addLine(to: CGPoint(x: x1 - rTR, y: y1))
        path.addArc(tangent1End: CGPoint(x: x1, y: y1), tangent2End: CGPoint(x: x1, y: y0 + rBR), radius: rTR)
        path.addLine(to: CGPoint(x: x1, y: y0 + rBR))
        path.addArc(tangent1End: CGPoint(x: x1, y: y0), tangent2End: CGPoint(x: x0 + rBL, y: y0), radius: rBR)
        path.addLine(to: CGPoint(x: x0 + rBL, y: y0))
        path.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x0, y: y1 - rTL), radius: rBL)
        path.addLine(to: CGPoint(x: x0, y: y1 - rTL))
        path.addArc(tangent1End: CGPoint(x: x0, y: y1), tangent2End: CGPoint(x: x1 - rTR, y: y1), radius: rTL)
        path.closeSubpath()

        ctx.setShadow(offset: CGSize(width: 0, height: -1.3 * s), blur: 2.5 * s, color: hudColor(0x5e462c, 0.25).cgColor)
        ctx.addPath(path)
        ctx.setFillColor(ev.color.cgColor)
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)

        let iconRect = NSRect(x: -beanW / 2 + padL, y: -iconSide / 2, width: iconSide, height: iconSide)
        HudIcons.draw(ev.icon, in: iconRect, color: .white)
        let textY = -ceil(wordSize.height) / 2
        word.draw(at: NSPoint(x: -beanW / 2 + padL + iconSide + gap, y: textY),
                  withAttributes: [.font: font, .foregroundColor: NSColor.white])
        ctx.restoreGState()
    }
}
