import Cocoa
import AVFoundation
import QuartzCore

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 头顶状态气泡：深色方框 + 米白描边 + 小圆角 + 右下硬阴影 + 底部尖头尾巴，两行左对齐。
final class BubbleView: NSView {
    struct BuffItem {
        var icon: String = ""
        var label: String = ""
        var stack: Int = 0
        var more: Int = 0
    }

    var mainText: String = ""       // 非干活状态的第一行：状态文字
    var sessionTitle: String = ""   // 第二行：会话标题（过长时截断）
    var timeText: String = ""       // 第二行：时间（固定不被截断）
    var statusIcon: String? = nil   // 状态文字前的图标
    var mood: Mood = .connecting
    var items: [BuffItem] = []      // 干活中的第一行：子任务（图标 + 文字 + 数量）
    var visible: Bool = false
    var uiScale: CGFloat = 1.0
    var bubbleOpacity: CGFloat = 1.0

    private var animTimer: Timer?
    private var animMood: Mood?
    private var animInterval: TimeInterval = 0
    private var animStart: Double = 0
    private var textWidthCache: [String: CGFloat] = [:]
    private var lineHeightCache: [String: CGFloat] = [:]
    private let foreground = BubbleForegroundView()
    private var fgKey: String = ""
    private var lineContainer: CALayer?
    private var waveLayers: [(layer: CALayer, index: Int)] = []
    private var statusIconLayer: CALayer?
    private var confettiLayers: [(layer: CALayer, base: CGPoint, off: (CGFloat, CGFloat), index: Int)] = []
    private var glyphCache: [String: (CGImage, CGSize)] = [:]
    private var iconCache: [String: (CGImage, CGSize)] = [:]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        foreground.owner = self
        foreground.wantsLayer = true
        foreground.layer?.isGeometryFlipped = false
        foreground.frame = bounds
        foreground.autoresizingMask = [.width, .height]
        addSubview(foreground)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var needsDisplay: Bool {
        get { super.needsDisplay }
        set {
            super.needsDisplay = newValue
            if newValue {
                if foreground.frame != bounds { foreground.frame = bounds }
                rebuildForegroundLayersIfNeeded()
            }
        }
    }

    // 设计稿尺寸（1x 下的像素）
    private static let borderW: CGFloat = 2
    private static let padLeft: CGFloat = 11
    private static let padRight: CGFloat = 11
    private static let padTop: CGFloat = 9
    private static let padBottom: CGFloat = 9
    private static let line1H: CGFloat = 18
    private static let dividerTop: CGFloat = 6
    private static let dividerH: CGFloat = 1
    private static let dividerBottom: CGFloat = 6
    private static let line2H: CGFloat = 14
    private static let chipGap: CGFloat = 10
    private static let iconSize: CGFloat = 12
    private static let statusIconGap: CGFloat = 6
    private static let chipIconGap: CGFloat = 5
    private static let cornerRadius: CGFloat = 4
    static let outlineW: CGFloat = 1
    static let tailH: CGFloat = 11
    static let shadowDX: CGFloat = 2
    private static let shadowDY: CGFloat = 2
    static let headroom: CGFloat = 28
    private static let minWidth: CGFloat = 150
    private static let maxWidth: CGFloat = 260
    private static let tailHalfW: CGFloat = 8
    private static let tailInnerHalfW: CGFloat = 6
    private static let tailInnerH: CGFloat = 8

    private static let panelColor = NSColor(calibratedRed: 21/255, green: 19/255, blue: 43/255, alpha: 1)
    private static let inkColor = NSColor(calibratedRed: 244/255, green: 239/255, blue: 224/255, alpha: 1)
    private static let subColor = NSColor(calibratedRed: 174/255, green: 184/255, blue: 212/255, alpha: 1)
    private static let timeColor = NSColor(calibratedRed: 152/255, green: 166/255, blue: 201/255, alpha: 1)
    private static let dividerColor = NSColor(calibratedRed: 75/255, green: 83/255, blue: 120/255, alpha: 1)
    private static let confettiColors: [NSColor] = [
        NSColor(calibratedRed: 125/255, green: 255/255, blue: 138/255, alpha: 1),
        NSColor(calibratedRed: 255/255, green: 210/255, blue: 63/255, alpha: 1),
        NSColor(calibratedRed: 255/255, green: 107/255, blue: 139/255, alpha: 1),
        NSColor(calibratedRed: 126/255, green: 232/255, blue: 255/255, alpha: 1),
        NSColor(calibratedRed: 196/255, green: 168/255, blue: 255/255, alpha: 1),
    ]
    private static let confettiOffsets: [(x: CGFloat, y: CGFloat)] = [
        (-46, -26), (-30, -38), (-14, -30), (6, -42),
        (22, -32), (40, -40), (54, -22), (-58, -12),
    ]

    func panelHeight(_ s: CGFloat) -> CGFloat {
        let inner = BubbleView.padTop + BubbleView.line1H + BubbleView.dividerTop
            + BubbleView.dividerH + BubbleView.dividerBottom + BubbleView.line2H + BubbleView.padBottom
        return (BubbleView.borderW * 2 + inner) * s
    }

    private func statusFont(_ s: CGFloat) -> NSFont { NSFont.systemFont(ofSize: 13 * s, weight: .bold) }
    private func chipFont(_ s: CGFloat) -> NSFont { NSFont.systemFont(ofSize: 12 * s, weight: .bold) }
    private func moreFont(_ s: CGFloat) -> NSFont { NSFont.systemFont(ofSize: 12 * s, weight: .medium) }
    private func sessionFont(_ s: CGFloat) -> NSFont { NSFont.systemFont(ofSize: 11 * s, weight: .regular) }
    private func timeFont(_ s: CGFloat) -> NSFont {
        NSFont(name: "Menlo", size: 11 * s) ?? NSFont.monospacedSystemFont(ofSize: 11 * s, weight: .regular)
    }

    private func chipText(_ item: BuffItem) -> String {
        if item.more > 0 { return "+\(item.more)" }
        return item.stack > 1 ? "\(item.label)×\(item.stack)" : item.label
    }

    private func textSize(_ text: String, _ font: NSFont) -> NSSize {
        (text as NSString).size(withAttributes: [.font: font])
    }

    private func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
        let key = "\(font.fontName)|\(font.pointSize)|\(text)"
        if let w = textWidthCache[key] { return w }
        let w = textSize(text, font).width
        if textWidthCache.count > 600 { textWidthCache.removeAll() }
        textWidthCache[key] = w
        return w
    }

    private func lineHeight(_ font: NSFont) -> CGFloat {
        let key = "\(font.fontName)|\(font.pointSize)"
        if let h = lineHeightCache[key] { return h }
        let h = textSize("中", font).height
        lineHeightCache[key] = h
        return h
    }

    private func drawText(_ text: String, x: CGFloat, midY: CGFloat, font: NSFont, color: NSColor, lift: CGFloat = 0) {
        guard !text.isEmpty else { return }
        let h = lineHeight(font)
        (text as NSString).draw(
            at: NSPoint(x: x, y: midY - h / 2 + lift),
            withAttributes: [.font: font, .foregroundColor: color]
        )
    }

    /// 截断文字，超出 maxWidth 时末尾加省略号
    private func truncate(_ text: String, font: NSFont, maxWidth: CGFloat) -> String {
        guard textWidth(text, font) > maxWidth else { return text }
        var chars = Array(text)
        let ellipsis = "…"
        while !chars.isEmpty {
            chars.removeLast()
            let candidate = String(chars) + ellipsis
            if textWidth(candidate, font) <= maxWidth { return candidate }
        }
        return ellipsis
    }

    /// 第一行内容自然宽度：干活中是子任务串，其他状态是状态文字
    private func line1NaturalWidth(_ s: CGFloat) -> CGFloat {
        if !items.isEmpty {
            var w: CGFloat = 0
            for (i, it) in items.enumerated() {
                if i > 0 { w += BubbleView.chipGap * s }
                if it.more > 0 {
                    w += textWidth("+\(it.more)", moreFont(s))
                } else {
                    w += (BubbleView.iconSize + BubbleView.chipIconGap) * s
                    w += textWidth(chipText(it), chipFont(s))
                }
            }
            return w
        }
        let tw = textWidth(mainText, statusFont(s))
        return statusIcon != nil ? (BubbleView.iconSize + BubbleView.statusIconGap) * s + tw : tw
    }

    /// 第二行自然宽度：会话标题 + 分隔符 + 时间
    private func line2NaturalWidth(_ s: CGFloat) -> CGFloat {
        let titleW = textWidth(sessionTitle, sessionFont(s))
        let sep = (sessionTitle.isEmpty || timeText.isEmpty) ? "" : " · "
        let sepW = textWidth(sep, sessionFont(s))
        let timeW = timeText.isEmpty ? 0 : textWidth(timeText, timeFont(s))
        return titleW + sepW + timeW
    }

    /// 气泡需要的总宽度（含边框和内边距），最窄 150、最宽 260
    func measuredWidth(_ s: CGFloat) -> CGFloat {
        let content = max(line1NaturalWidth(s), line2NaturalWidth(s))
        let chrome = (BubbleView.borderW * 2 + BubbleView.padLeft + BubbleView.padRight) * s
        return min(BubbleView.maxWidth * s, max(BubbleView.minWidth * s, content + chrome))
    }

    private func accentColor() -> NSColor {
        switch mood {
        case .working:
            return NSColor(calibratedRed: 126/255, green: 232/255, blue: 255/255, alpha: 1)
        case .thinking:
            return NSColor(calibratedRed: 196/255, green: 168/255, blue: 255/255, alpha: 1)
        case .result:
            return NSColor(calibratedRed: 122/255, green: 240/255, blue: 200/255, alpha: 1)
        case .waiting:
            return NSColor(calibratedRed: 255/255, green: 210/255, blue: 63/255, alpha: 1)
        case .success:
            return NSColor(calibratedRed: 125/255, green: 255/255, blue: 138/255, alpha: 1)
        case .error, .offline:
            return NSColor(calibratedRed: 255/255, green: 107/255, blue: 139/255, alpha: 1)
        default:
            return NSColor(calibratedRed: 126/255, green: 232/255, blue: 255/255, alpha: 1)
        }
    }

    private func needsAnimation() -> Bool {
        switch mood {
        case .working, .thinking, .waiting, .error, .success: return true
        default: return false
        }
    }

    /// 气泡动效全部交给 Core Animation，主线程不再挂 24fps 定时器反复提交事务
    func syncAnimation() {}

    private func applyLayerAnimations() {
        guard visible, needsAnimation() else { return }
        let s = uiScale
        let sign: CGFloat = (foreground.layer?.isGeometryFlipped ?? false) ? -1 : 1
        let now = CACurrentMediaTime()

        for (layer, idx) in waveLayers {
            let anim = CAKeyframeAnimation(keyPath: "transform.translation.y")
            anim.values = [NSNumber(value: 0.0), NSNumber(value: Double(3 * s * sign)), NSNumber(value: 0.0), NSNumber(value: 0.0)]
            anim.keyTimes = [0.0, 0.3, 0.6, 1.0]
            anim.duration = 1.2
            anim.beginTime = now + Double(idx) * 0.08
            anim.repeatCount = .infinity
            anim.timingFunctions = [
                CAMediaTimingFunction(name: .easeInEaseOut),
                CAMediaTimingFunction(name: .easeInEaseOut),
                CAMediaTimingFunction(name: .linear),
            ]
            anim.fillMode = .both
            anim.isRemovedOnCompletion = false
            layer.add(anim, forKey: "wave")
        }

        if let icon = statusIconLayer {
            switch mood {
            case .working:
                let anim = CAKeyframeAnimation(keyPath: "transform.translation.y")
                anim.values = [0, 0.5 * s * sign, 1 * s * sign, 0.5 * s * sign]
                anim.keyTimes = [0, 0.25, 0.5, 0.75, 1]
                anim.calculationMode = .discrete
                anim.duration = 1.0
                anim.repeatCount = .infinity
                icon.add(anim, forKey: "bob")
            case .thinking, .waiting:
                let anim = CAKeyframeAnimation(keyPath: "opacity")
                anim.values = [1, 0.35, 1]
                anim.keyTimes = [0, 0.25, 0.75, 1]
                anim.calculationMode = .discrete
                anim.duration = 0.6
                anim.repeatCount = .infinity
                icon.add(anim, forKey: "blink")
            case .error:
                let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
                anim.values = [0, 1 * s, 0]
                anim.keyTimes = [0, 0.25, 0.75, 1]
                anim.calculationMode = .discrete
                anim.duration = 0.4
                anim.repeatCount = .infinity
                icon.add(anim, forKey: "shake")
            case .success:
                let anim = CAKeyframeAnimation(keyPath: "transform.translation.y")
                let vals: [CGFloat] = [0, 0.75, 1.5, 2.25, 3, 2.25, 1.5, 0.75]
                anim.values = vals.map { $0 * s * sign }
                anim.keyTimes = (0..<8).map { NSNumber(value: Double($0) / 8.0) } + [NSNumber(value: 1.0)]
                anim.calculationMode = .discrete
                anim.duration = 0.8
                anim.repeatCount = .infinity
                icon.add(anim, forKey: "hop")
            default:
                break
            }
        }

        for (layer, base, off, idx) in confettiLayers {
            let end = CGPoint(x: base.x + off.0 * 7.0 / 8.0, y: base.y + off.1 * 7.0 / 8.0)
            let move = CAKeyframeAnimation(keyPath: "position")
            move.values = [NSValue(point: base), NSValue(point: end), NSValue(point: end)]
            move.keyTimes = [0, 0.875, 1]
            move.duration = 1.6
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0]
            fade.keyTimes = [0, 0.7, 1]
            fade.duration = 1.6
            let group = CAAnimationGroup()
            group.animations = [move, fade]
            group.duration = 1.6
            group.beginTime = now + Double(idx) * 0.08
            group.repeatCount = .infinity
            group.isRemovedOnCompletion = false
            layer.position = base
            layer.opacity = 1
            layer.add(group, forKey: "confetti")
        }
    }

    // ---------- 动效计算（时间驱动，对应原型里的 CSS 关键帧） ----------

    private var animElapsed: Double { nowSec() - animStart }

    private func easeInOut(_ p: Double) -> Double {
        let x = min(max(p, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// 干活中扳手：0.5s 一步的上下浮动
    private func statusBobLift() -> CGFloat {
        let t = animElapsed.truncatingRemainder(dividingBy: 1.0)
        if t < 0.5 { return t < 0.25 ? 0 : 0.5 }
        return t < 0.75 ? 1.0 : 0.5
    }

    /// 子任务波浪：1.2s 周期、每个元素晚 0.08s，前 30% 升 3px，30%~60% 落回，之后停住
    private func waveLift(index: Int) -> CGFloat {
        let raw = animElapsed - Double(index) * 0.08
        if raw < 0 { return 0 }
        let t = raw.truncatingRemainder(dividingBy: 1.2)
        let f = t / 1.2
        if f < 0.3 { return CGFloat(easeInOut(f / 0.3)) * 3 }
        if f < 0.6 { return CGFloat(1 - easeInOut((f - 0.3) / 0.3)) * 3 }
        return 0
    }

    /// 思考中 / 等你确认：图标每 0.3s 闪一下
    private func blinkOpacity() -> CGFloat {
        let t = animElapsed.truncatingRemainder(dividingBy: 0.6)
        if t >= 0.15 && t < 0.45 { return 0.35 }
        return 1
    }

    /// 出错：图标左右抖 1px
    private func shakeDX() -> CGFloat {
        let t = animElapsed.truncatingRemainder(dividingBy: 0.4)
        return (t >= 0.1 && t < 0.3) ? 1 : 0
    }

    /// 搞定啦：对勾分 8 步跳起再落下（最高 3px）
    private func hopLift() -> CGFloat {
        let t = animElapsed.truncatingRemainder(dividingBy: 0.8)
        let step = Int(t / 0.1) % 8
        let values: [CGFloat] = [0, 0.75, 1.5, 2.25, 3, 2.25, 1.5, 0.75]
        return values[step]
    }

    private static let pix: [String: [String]] = [
        "terminal": ["........", "#.......", ".#......", "..#.....", ".#......", "#.......", "....####", "........"],
        "pencil":   ["......##", "........", "....###.", "...##...", "..##....", ".##.....", "##......", "#......."],
        "search":   ["..####..", ".#....#.", ".#....#.", ".#....#.", "..####.#", ".....#.#", "......##", "........"],
        "doc":      [".######.", ".#....#.", ".#.##.#.", ".#....#.", ".#.###.#", ".#....#.", ".######.", "........"],
        "check":    ["......##", ".....##.", "#...##..", "##.##...", ".###....", "..#.....", "........", "........"],
        "bang":     ["...##...", "...##...", "...##...", "...##...", "...##...", "........", "...##...", "...##..."],
        "cross":    ["##....##", "###..###", ".######.", "..####..", "..####..", ".######.", "###..###", "##....##"],
        "dots":     ["........", "........", "........", "##.##.##", "........", "........", "........", "........"],
        "gear":     ["...##...", ".#.##.#.", "..####..", "##.##.##", "##.##.##", "..####..", ".#.##.#.", "...##..."],
        "bulb":     ["..####..", ".######.", "########", "########", ".######.", "..####..", "..####..", "...##..."],
        "wrench":   ["............", "......###...", ".....###....", ".....##...#.", ".....###.##.", ".....######.", "....######..", "...###......", "..###.......", ".###........", "###.........", "##.........."],
        "flag":     ["..#.....", "..#.###.", "..#.#.#.", "..#.###.", "..#.....", "..#.....", "..#.....", "..#....."],
        "globe":    ["..####..", ".#....#.", "#.##.#.#", "#.#..#.#", "#.#..#.#", "#.##.#.#", ".#....#.", "..####.."],
        "star":     ["...##...", "...##...", "########", ".######.", "..####..", ".##..##.", ".#....#.", "........"],
    ]

    private func drawPixelIcon(_ name: String, in rect: NSRect, color: NSColor) {
        guard let rows = BubbleView.pix[name], let first = rows.first else { return }
        let rowCount = rows.count
        let colCount = first.count
        let cell = min(rect.width / CGFloat(colCount), rect.height / CGFloat(rowCount))
        let originX = rect.midX - cell * CGFloat(colCount) / 2
        let originY = rect.midY - cell * CGFloat(rowCount) / 2
        color.setFill()
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() where ch == "#" {
                let r = NSRect(
                    x: originX + CGFloat(x) * cell,
                    y: originY + CGFloat(rowCount - 1 - y) * cell,
                    width: cell + 0.35,
                    height: cell + 0.35
                )
                NSBezierPath(rect: r).fill()
            }
        }
    }

    /// 静态部分（阴影、轮廓、面板、描边、尾巴、分隔线、第二行）只画一次，缓存成位图，
    /// 动效帧只重绘第一行和彩带，降低 Intel 机器上的气泡重绘开销。
    private func drawStaticBackground(_ s: CGFloat) {
        let outline = BubbleView.outlineW * s
        let panelW = bounds.width - outline * 2 - BubbleView.shadowDX * s
        let tailH = BubbleView.tailH * s
        let panelH = panelHeight(s)
        let panelRect = NSRect(x: outline, y: tailH, width: panelW, height: panelH)
        let radius = BubbleView.cornerRadius * s
        let outerRect = panelRect.insetBy(dx: -outline, dy: -outline)

        // 右下 2px 纯黑硬阴影
        let shadowRect = outerRect.offsetBy(dx: BubbleView.shadowDX * s, dy: -BubbleView.shadowDY * s)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: shadowRect, xRadius: radius + outline, yRadius: radius + outline).fill()

        // 最外层 1px 黑色轮廓：让米白描边在白色背景上也能看清
        NSBezierPath(roundedRect: outerRect, xRadius: radius + outline, yRadius: radius + outline).fill()

        // 底部尖头尾巴的黑色轮廓三角
        let midX = panelRect.midX
        let baseY = panelRect.minY
        let darkTail = NSBezierPath()
        darkTail.move(to: NSPoint(x: midX - (BubbleView.tailHalfW + BubbleView.outlineW) * s, y: baseY))
        darkTail.line(to: NSPoint(x: midX + (BubbleView.tailHalfW + BubbleView.outlineW) * s, y: baseY))
        darkTail.line(to: NSPoint(x: midX, y: baseY - BubbleView.tailH * s))
        darkTail.close()
        darkTail.fill()

        // 尾口多边形：底边描边在尾口处断开，尾巴内部与面板连通
        let mouthY = baseY + BubbleView.borderW * s
        let innerW = BubbleView.tailInnerHalfW * s
        let mouth = NSBezierPath()
        mouth.move(to: NSPoint(x: midX - innerW, y: baseY))
        mouth.line(to: NSPoint(x: midX, y: baseY - BubbleView.tailInnerH * s))
        mouth.line(to: NSPoint(x: midX + innerW, y: baseY))
        mouth.line(to: NSPoint(x: midX + innerW, y: mouthY))
        mouth.line(to: NSPoint(x: midX - innerW, y: mouthY))
        mouth.close()

        // 面板 + 尾巴内部合并成一条路径，按设定透明度一次填色，避免透明图层合成开销
        let interior = NSBezierPath(roundedRect: panelRect, xRadius: radius, yRadius: radius)
        interior.append(mouth)
        interior.windingRule = .nonZero

        // 先抠出内部透明区域，避免阴影 / 黑轮廓从半透明底色后面透出来
        if let cg = NSGraphicsContext.current?.cgContext {
            cg.saveGState()
            cg.setBlendMode(.clear)
            NSColor.black.setFill()
            interior.fill()
            cg.restoreGState()
        }

        let opacity = max(0, min(1, bubbleOpacity))
        BubbleView.panelColor.withAlphaComponent(opacity).setFill()
        interior.fill()

        // 2px 米白描边（尾口处断开）
        let borderInset = BubbleView.borderW * s / 2
        let borderPath = NSBezierPath(
            roundedRect: panelRect.insetBy(dx: borderInset, dy: borderInset),
            xRadius: max(0, radius - borderInset),
            yRadius: max(0, radius - borderInset)
        )
        let borderClip = NSBezierPath(rect: bounds.insetBy(dx: -2, dy: -2))
        borderClip.append(mouth)
        borderClip.windingRule = .evenOdd
        NSGraphicsContext.saveGraphicsState()
        borderClip.addClip()
        BubbleView.inkColor.setStroke()
        borderPath.lineWidth = BubbleView.borderW * s
        borderPath.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // 底部尖头尾巴：米白三角做描边，内层由面板底色填充
        let creamTail = NSBezierPath()
        creamTail.move(to: NSPoint(x: midX - BubbleView.tailHalfW * s, y: baseY))
        creamTail.line(to: NSPoint(x: midX + BubbleView.tailHalfW * s, y: baseY))
        creamTail.line(to: NSPoint(x: midX, y: baseY - (BubbleView.tailH - BubbleView.outlineW) * s))
        creamTail.close()
        let tailClip = NSBezierPath(rect: bounds.insetBy(dx: -2, dy: -2))
        tailClip.append(mouth)
        tailClip.windingRule = .evenOdd
        NSGraphicsContext.saveGraphicsState()
        tailClip.addClip()
        BubbleView.inkColor.setFill()
        creamTail.fill()
        NSGraphicsContext.restoreGraphicsState()

        let contentLeft = panelRect.minX + (BubbleView.borderW + BubbleView.padLeft) * s
        let contentRight = panelRect.maxX - (BubbleView.borderW + BubbleView.padRight) * s
        let contentW = contentRight - contentLeft
        let innerTop = panelRect.maxY - BubbleView.borderW * s
        let line1Top = innerTop - BubbleView.padTop * s
        let dividerY = line1Top - BubbleView.line1H * s - BubbleView.dividerTop * s
        let line2Top = dividerY - (BubbleView.dividerH + BubbleView.dividerBottom) * s
        let line2MidY = line2Top - BubbleView.line2H * s / 2

        // 虚线分隔线
        let dash = NSBezierPath()
        let divY = dividerY - BubbleView.dividerH * s / 2
        dash.move(to: NSPoint(x: contentLeft, y: divY))
        dash.line(to: NSPoint(x: contentRight, y: divY))
        dash.lineWidth = BubbleView.dividerH * s
        dash.setLineDash([3 * s, 3 * s], count: 2, phase: 0)
        BubbleView.dividerColor.setStroke()
        dash.stroke()

        // 第二行：会话标题 · 时间（标题过长截断，时间固定保留）
        let sFont = sessionFont(s)
        let tFont = timeFont(s)
        let sep = (sessionTitle.isEmpty || timeText.isEmpty) ? "" : " · "
        let sepW = textWidth(sep, sFont)
        let timeW = timeText.isEmpty ? 0 : textWidth(timeText, tFont)
        let titleMaxW = max(0, contentW - sepW - timeW)
        let titleShown = truncate(sessionTitle, font: sFont, maxWidth: titleMaxW)
        var lx = contentLeft
        if !titleShown.isEmpty {
            drawText(titleShown, x: lx, midY: line2MidY, font: sFont, color: BubbleView.subColor)
            lx += textWidth(titleShown, sFont)
        }
        if !sep.isEmpty {
            drawText(sep, x: lx, midY: line2MidY, font: sFont, color: BubbleView.subColor)
            lx += sepW
        }
        if !timeText.isEmpty {
            drawText(timeText, x: lx, midY: line2MidY, font: tFont, color: BubbleView.timeColor)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard visible else { return }
        drawStaticBackground(uiScale)
        rebuildForegroundLayersIfNeeded()
    }

    private func foregroundKey(_ s: CGFloat) -> String {
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
        let itemsKey = items.map { "\($0.icon):\($0.label):\($0.stack):\($0.more)" }.joined(separator: ",")
        return "\(bounds.width)x\(bounds.height)|\(s)|\(backing)|\(mood.rawValue)|\(mainText)|\(statusIcon ?? "")|\(itemsKey)"
    }

    private func clearForegroundLayers() {
        foreground.layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
        lineContainer = nil
        waveLayers.removeAll()
        statusIconLayer = nil
        confettiLayers.removeAll()
    }

    private func makeImageLayer(_ image: CGImage, size: CGSize, origin: CGPoint, in container: CALayer, backing: CGFloat) -> CALayer {
        let layer = CALayer()
        layer.bounds = CGRect(origin: .zero, size: size)
        layer.position = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        layer.contents = image
        layer.contentsScale = backing
        layer.contentsGravity = .resize
        layer.isOpaque = false
        container.addSublayer(layer)
        return layer
    }

    private func glyphImage(_ text: String, font: NSFont, color: NSColor, backing: CGFloat) -> (CGImage, CGSize)? {
        let key = "\(text)|\(font.fontName)|\(font.pointSize)|\(color.description)|\(backing)"
        if let c = glyphCache[key] { return c }
        let w = textWidth(text, font)
        let h = lineHeight(font)
        let pad: CGFloat = 1
        let ptsW = ceil((w + pad * 2) * backing) / backing
        let ptsH = ceil((h + pad * 2) * backing) / backing
        let pxW = max(1, Int((ptsW * backing).rounded()))
        let pxH = max(1, Int((ptsH * backing).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: pxW, height: pxH, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.scaleBy(x: backing, y: backing)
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

    private func iconImage(_ name: String, size: CGFloat, color: NSColor, backing: CGFloat) -> (CGImage, CGSize)? {
        let key = "\(name)|\(size)|\(color.description)|\(backing)"
        if let c = iconCache[key] { return c }
        let pts = ceil(size * backing) / backing
        let px = max(1, Int((pts * backing).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        cg.scaleBy(x: backing, y: backing)
        let ns = NSGraphicsContext(cgContext: cg, flipped: false)
        let old = NSGraphicsContext.current
        NSGraphicsContext.current = ns
        drawPixelIcon(name, in: NSRect(x: 0, y: 0, width: pts, height: pts), color: color)
        NSGraphicsContext.current = old
        guard let img = cg.makeImage() else { return nil }
        let res = (img, CGSize(width: pts, height: pts))
        if iconCache.count > 100 { iconCache.removeAll() }
        iconCache[key] = res
        return res
    }

    private func rebuildForegroundLayersIfNeeded() {
        guard visible, bounds.width > 1, bounds.height > 1 else {
            clearForegroundLayers()
            fgKey = ""
            return
        }
        let s = uiScale
        let key = foregroundKey(s)
        if key == fgKey { return }
        guard let root = foreground.layer else { return }
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clearForegroundLayers()
        root.isGeometryFlipped = false
        let outline = BubbleView.outlineW * s
        let panelW = bounds.width - outline * 2 - BubbleView.shadowDX * s
        let panelRect = NSRect(x: outline, y: BubbleView.tailH * s, width: panelW, height: panelHeight(s))
        let innerTop = panelRect.maxY - BubbleView.borderW * s
        let contentLeft = panelRect.minX + (BubbleView.borderW + BubbleView.padLeft) * s
        let contentRight = panelRect.maxX - (BubbleView.borderW + BubbleView.padRight) * s
        let contentW = contentRight - contentLeft
        let line1Top = innerTop - BubbleView.padTop * s
        let line1H = BubbleView.line1H * s
        let line1Bottom = line1Top - line1H
        let line1MidY = line1Top - line1H / 2
        let clipPad = 4 * s
        let containerY = line1Bottom - clipPad
        let line = CALayer()
        line.frame = CGRect(x: contentLeft, y: containerY, width: contentW, height: line1H + clipPad * 2)
        line.masksToBounds = true
        line.isGeometryFlipped = false
        root.addSublayer(line)
        lineContainer = line

        let accent = accentColor()
        let pad: CGFloat = 1

        func addGlyph(_ text: String, font: NSFont, color: NSColor, x: CGFloat, liftIndex: Int?) -> CALayer? {
            guard let (img, size) = glyphImage(text, font: font, color: color, backing: backing) else { return nil }
            let h = lineHeight(font)
            let origin = CGPoint(x: x - pad - contentLeft, y: line1MidY - h / 2 - pad - containerY)
            let layer = makeImageLayer(img, size: size, origin: origin, in: line, backing: backing)
            if let idx = liftIndex { waveLayers.append((layer, idx)) }
            return layer
        }

        func addIcon(_ name: String, color: NSColor, x: CGFloat, liftIndex: Int?) -> CALayer? {
            let size = BubbleView.iconSize * s
            guard let (img, pts) = iconImage(name, size: size, color: color, backing: backing) else { return nil }
            let origin = CGPoint(x: x - contentLeft, y: line1MidY - size / 2 - containerY)
            let layer = makeImageLayer(img, size: pts, origin: origin, in: line, backing: backing)
            if let idx = liftIndex { waveLayers.append((layer, idx)) }
            return layer
        }

        if !items.isEmpty {
            let font = chipFont(s)
            let mFont = moreFont(s)
            var x = contentLeft
            var k = 0
            for (i, it) in items.enumerated() {
                if i > 0 { x += BubbleView.chipGap * s }
                if it.more > 0 {
                    let label = "+\(it.more)"
                    _ = addGlyph(label, font: mFont, color: BubbleView.subColor, x: x, liftIndex: nil)
                    x += textWidth(label, mFont)
                    continue
                }
                _ = addIcon(it.icon, color: accent, x: x, liftIndex: k)
                k += 1
                x += (BubbleView.iconSize + BubbleView.chipIconGap) * s
                for ch in chipText(it) {
                    let glyph = String(ch)
                    _ = addGlyph(glyph, font: font, color: BubbleView.inkColor, x: x, liftIndex: k)
                    k += 1
                    x += textWidth(glyph, font)
                }
            }
        } else {
            var x = contentLeft
            if let iconName = statusIcon {
                statusIconLayer = addIcon(iconName, color: accent, x: x, liftIndex: nil)
                x += (BubbleView.iconSize + BubbleView.statusIconGap) * s
            }
            _ = addGlyph(mainText, font: statusFont(s), color: accent, x: x, liftIndex: nil)
        }

        if mood == .success {
            let size = 4 * s
            let base = CGPoint(x: panelRect.midX + size / 2, y: innerTop - size / 2)
            let verticalScale: CGFloat = 0.8
            for (i, off) in BubbleView.confettiOffsets.enumerated() {
                let layer = CALayer()
                layer.bounds = CGRect(x: 0, y: 0, width: size, height: size)
                layer.position = base
                layer.backgroundColor = BubbleView.confettiColors[i % BubbleView.confettiColors.count].cgColor
                layer.opacity = 0
                layer.isGeometryFlipped = false
                root.addSublayer(layer)
                confettiLayers.append((layer, base, (off.x * s, (-off.y) * verticalScale * s), i))
            }
        }

        fgKey = key
        CATransaction.commit()
        applyLayerAnimations()
    }

    func updateLayerAnimations() {
        guard visible else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let s = uiScale
        let elapsed = animElapsed
        let sign: CGFloat = (foreground.layer?.isGeometryFlipped ?? false) ? -1 : 1
        for (layer, idx) in waveLayers {
            let lift = waveLift(index: idx) * s * sign
            layer.setAffineTransform(CGAffineTransform(translationX: 0, y: lift))
        }
        if let icon = statusIconLayer {
            var dx: CGFloat = 0
            var lift: CGFloat = 0
            var alpha: Float = 1
            switch mood {
            case .working:
                lift = statusBobLift() * s * sign
            case .thinking, .waiting:
                alpha = Float(blinkOpacity())
            case .error:
                dx = shakeDX() * s
            case .success:
                lift = hopLift() * s * sign
            default:
                break
            }
            icon.setAffineTransform(CGAffineTransform(translationX: dx, y: lift))
            icon.opacity = alpha
        }
        for (layer, base, off, idx) in confettiLayers {
            let local = elapsed - Double(idx) * 0.08
            if local < 0 { layer.opacity = 0; continue }
            let t = local.truncatingRemainder(dividingBy: 1.6)
            let p = min(7.0 / 8.0, floor(t / 1.6 * 8) / 8)
            var alpha: Float = 1
            let fadeStart = 1.6 * 0.7
            if t >= fadeStart {
                let fp = (t - fadeStart) / (1.6 - fadeStart)
                let fadeStep = floor(min(7.0, fp * 8)) / 8
                alpha = Float(1 - fadeStep)
            }
            layer.position = CGPoint(x: base.x + off.0 * CGFloat(p), y: base.y + off.1 * CGFloat(p))
            layer.opacity = alpha
        }
    }
}

private final class BubbleForegroundView: NSView {
    weak var owner: BubbleView?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class PetView: NSView {
    var onOpenSettings: (() -> Void)?
    var onOpenOpenCode: (() -> Void)?
    var onDragStarted: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onPlayClip: ((String?, Bool, (() -> Void)?) -> Void)?

    let bubbleView = BubbleView()
    let stageView = NSView()
    let characterHost = CALayer()
    let videoPlayer = TransparentVideoPlayer()
    var videoCrop = CGRect(x: 0, y: 0, width: 1, height: 1)

    var scale: CGFloat = 1.0
    var currentMood: Mood = .connecting
    var currentSkinId: String = ""
    var switchSequence: Int = 0
    var switchingTo: String? = nil
    var dragOrigin: NSPoint = .zero
    var mouseStart: NSPoint = .zero
    var dragging = false
    var lastClickAt: Double = 0
    var sleepStarted = false
    var workingVariant: String = "default"
    var pendingWorkingVariant: String?
    var pendingWorkingSince: Double = 0
    var workingClipStartedAt: Double = 0
    private var lastBubbleKey: String = ""
    private var lastGlowKey: String = ""
    private var rotationTimer: Timer?
    private var lastPoolAction: [String: String] = [:]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        stageView.wantsLayer = true
        stageView.layer?.backgroundColor = NSColor.clear.cgColor
        stageView.layer?.masksToBounds = false
        // 角色相对气泡默认放大到 120%，以底部中心为锚点向上生长
        characterHost.anchorPoint = CGPoint(x: 0.5, y: 0)
        characterHost.setAffineTransform(CGAffineTransform(scaleX: 1.2, y: 1.2))
        stageView.layer?.addSublayer(characterHost)
        videoPlayer.layer.frame = stageView.bounds
        characterHost.addSublayer(videoPlayer.layer)
        addSubview(stageView)

        bubbleView.wantsLayer = true
        bubbleView.alphaValue = 0
        addSubview(bubbleView)

    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncVideoLayout()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncVideoLayout()
    }

    private func syncVideoLayout() {
        guard stageView.bounds.width > 0, stageView.bounds.height > 0 else { return }
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        videoPlayer.updateContainerLayout(bounds: stageView.bounds, scale: backing * 1.2)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func applyLayout(scale: CGFloat) {
        self.scale = scale
        let w = 416 * scale
        let h = 340 * scale
        frame = NSRect(x: 0, y: 0, width: w, height: h)
        let stageRect = NSRect(x: 36 * scale, y: 6 * scale, width: 344 * scale, height: 194 * scale)
        stageView.frame = stageRect
        characterHost.bounds = stageView.bounds
        characterHost.position = CGPoint(x: stageView.bounds.midX, y: 0)
        syncVideoLayout()
        bubbleView.uiScale = scale
        layoutBubble()
    }

    /// 气泡：宽度随内容自适应（150~260px），水平居中；顶部留彩带空间
    private func layoutBubble() {
        let s = scale
        let panelW = bubbleView.measuredWidth(s)
        let width = panelW + (BubbleView.outlineW * 2 + BubbleView.shadowDX) * s
        let height = (BubbleView.tailH + BubbleView.headroom) * s + bubbleView.panelHeight(s)
        let bubbleX = (bounds.width - panelW) / 2 - BubbleView.outlineW * s
        let bubbleY = stageView.frame.maxY + 18 * s
        let newFrame = NSRect(x: bubbleX, y: bubbleY, width: width, height: height)
        if bubbleView.frame != newFrame {
            bubbleView.frame = newFrame
            bubbleView.needsDisplay = true
        }
    }

    func hitRects() -> [NSRect] {
        let s = scale
        let stage = stageView.frame
        let fishHit = NSRect(
            x: stage.minX + stage.width * 0.30,
            y: stage.minY + 8 * s,
            width: stage.width * 0.40,
            height: stage.height - 16 * s
        )
        var rects = [fishHit]
        if bubbleView.alphaValue > 0.05 {
            let f = bubbleView.frame
            let visibleW = f.width - BubbleView.shadowDX * s
            let visibleH = f.height - BubbleView.headroom * s
            rects.append(NSRect(x: f.minX, y: f.minY, width: visibleW, height: visibleH))
        }
        return rects
    }

    func isInHitArea(_ point: NSPoint) -> Bool {
        for r in hitRects() where r.contains(point) { return true }
        return false
    }

    private func applyGlow(skinId: String, intensity: Double, radius: Double) {
        let id = skinId.isEmpty ? "deepseek" : skinId
        let key = "\(id)|\(intensity)|\(radius)"
        guard key != lastGlowKey else { return }
        lastGlowKey = key
        let rgb: (CGFloat, CGFloat, CGFloat)
        switch id {
        case "claude": rgb = (1.0, 0.66, 0.46)
        case "gpt": rgb = (0.48, 0.90, 0.74)
        case "gemini": rgb = (0.74, 0.60, 1.0)
        default: rgb = (0.48, 0.72, 1.0)
        }
        let color = NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        videoPlayer.setGlow(color: color, radius: CGFloat(radius), opacity: Float(intensity))
    }

    func apply(state st: RuntimeState, manifest: SkinManifest) {
        let moodChanged = st.mood != currentMood
        currentMood = st.mood
        applyGlow(skinId: st.skinId, intensity: st.glowIntensity, radius: st.glowRadius)
        if abs(CGFloat(st.scale) - scale) > 0.001 {
            applyLayout(scale: CGFloat(st.scale))
            window?.setContentSize(NSSize(width: 416 * CGFloat(st.scale), height: 340 * CGFloat(st.scale)))
        }
        // bubble
        let showBubble: Bool
        switch st.mood {
        case .working, .thinking, .result, .waiting, .success, .error:
            showBubble = true
        default:
            showBubble = false
        }
        if showBubble {
            let statusText = bubbleMainText(st)
            let sessionText = bubbleSessionText(st)
            let timeText = bubbleTimeText(st)
            let statusIcon = bubbleStatusIcon(st)
            let newItems = bubbleItems(st)
            let itemsKey = newItems.map { "\($0.icon):\($0.label):\($0.stack):\($0.more)" }.joined(separator: ",")
            let bubbleKey = "\(statusText)|\(sessionText)|\(timeText)|\(statusIcon ?? "")|\(st.mood.rawValue)|\(st.bubbleOpacity)|\(itemsKey)"
            if bubbleKey != lastBubbleKey {
                lastBubbleKey = bubbleKey
                bubbleView.mainText = statusText
                bubbleView.sessionTitle = sessionText
                bubbleView.timeText = timeText
                bubbleView.statusIcon = statusIcon
                bubbleView.mood = st.mood
                bubbleView.bubbleOpacity = CGFloat(st.bubbleOpacity)
                bubbleView.items = newItems
                // 悬停提示：气泡里放不下的每个任务明细在这里逐条列出
                var tipParts: [String] = [statusText + (timeText.isEmpty ? "" : " · " + timeText)]
                if !sessionText.isEmpty { tipParts.append(sessionText) }
                if st.mood == .waiting && !st.waitDetail.isEmpty {
                    tipParts.append(st.waitDetail)
                }
                if st.mood == .working && !newItems.isEmpty {
                    let chips = newItems.map { it -> String in
                        if it.more > 0 { return "+\(it.more)" }
                        return it.stack > 1 ? "\(it.label)×\(it.stack)" : it.label
                    }
                    tipParts.append(chips.joined(separator: "、"))
                    if !st.tasks.isEmpty {
                        let lines = st.tasks.prefix(5).map { task -> String in
                            let c = task.toolCount > 1 ? "×\(task.toolCount)" : ""
                            let title = task.title.count > 24 ? String(task.title.prefix(24)) + "…" : task.title
                            let titlePart = title.isEmpty ? "" : " · " + title
                            return "· \(toolLabel(task.toolKey))\(c)\(titlePart)"
                        }
                        tipParts.append(lines.joined(separator: "\n"))
                        if st.tasks.count > 5 { tipParts.append("… 另有 \(st.tasks.count - 5) 个任务") }
                    }
                }
                bubbleView.toolTip = tipParts.joined(separator: "\n")
                bubbleView.visible = true
                layoutBubble()
                bubbleView.syncAnimation()
                bubbleView.needsDisplay = true
            }
            if bubbleView.alphaValue < 0.99 {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.15
                    bubbleView.animator().alphaValue = 1
                }
            }
        } else if bubbleView.alphaValue > 0.01 {
            lastBubbleKey = ""
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                bubbleView.animator().alphaValue = 0
            }
        } else if bubbleView.visible || !lastBubbleKey.isEmpty {
            lastBubbleKey = ""
            bubbleView.visible = false
            bubbleView.toolTip = nil
            bubbleView.syncAnimation()
            bubbleView.needsDisplay = true
        }

        let desiredWorking = st.mood == .working ? workingVariant(for: st.tasks) : nil
        if !st.skinId.isEmpty && st.skinId != currentSkinId && st.skinId != switchingTo {
            if let d = desiredWorking { workingVariant = d }
            pendingWorkingVariant = nil
            switchSkin(to: st.skinId, mood: st.mood, manifest: manifest)
        } else if currentSkinId.isEmpty {
            currentSkinId = st.skinId.isEmpty ? "deepseek" : st.skinId
            if let d = desiredWorking { workingVariant = d }
            if let def = manifest.skins[currentSkinId] {
                playMoodClip(st.mood, def: def, force: true)
            }
        } else if moodChanged && switchingTo == nil && !dragging {
            // 只有状态真正变化时才切动作；每秒的定时刷新不能重播当前视频，否则会不停闪
            pendingWorkingVariant = nil
            if let d = desiredWorking { workingVariant = d }
            if let def = manifest.skins[currentSkinId] {
                playMoodClip(st.mood, def: def, force: false)
            }
        } else if st.mood == .working && !moodChanged && switchingTo == nil && !dragging, let desired = desiredWorking {
            // 干活中按工具分类切换动作：新分类稳定 1.5 秒、当前动画至少播 3 秒后才换，避免来回抖动
            if desired != workingVariant {
                if pendingWorkingVariant != desired {
                    pendingWorkingVariant = desired
                    pendingWorkingSince = st.now
                } else if st.now - pendingWorkingSince >= 1.5 && st.now - workingClipStartedAt >= 3.0 {
                    workingVariant = desired
                    pendingWorkingVariant = nil
                    if let def = manifest.skins[currentSkinId] {
                        playMoodClip(.working, def: def, force: true)
                    }
                }
            } else {
                pendingWorkingVariant = nil
            }
        }
    }

    /// 干活中的三档动作：写/改文件 → write，搜索/查资料/开浏览器 → search，其余 → default
    private func workingVariant(for tasks: [ActiveTaskInfo]) -> String {
        var hasSearch = false
        for task in tasks {
            switch task.toolKey.lowercased() {
            case "edit", "write", "apply_patch", "patch", "multiedit", "replace", "edit_file", "write_file":
                return "write"
            case "grep", "glob", "list", "ls", "find", "webfetch", "websearch", "web_search", "fetch", "search", "browser", "browse":
                hasSearch = true
            default:
                break
            }
        }
        return hasSearch ? "search" : "default"
    }

    /// 把工具原始名归到动作类别（图标 + 文字）
    private func toolCategory(_ toolKey: String?) -> (key: String, icon: String, label: String) {
        switch (toolKey ?? "").lowercased() {
        case "shell", "bash", "terminal", "command", "pty", "shell_command":
            return ("terminal", "terminal", "跑命令")
        case "execute":
            return ("code", "terminal", "跑代码")
        case "edit", "write", "apply_patch", "patch", "multiedit", "replace", "edit_file", "write_file":
            return ("pencil", "pencil", "改文件")
        case "grep", "glob", "list", "ls", "find":
            return ("search", "search", "搜代码")
        case "webfetch", "websearch", "web_search", "fetch", "search":
            return ("web", "globe", "查资料")
        case "browser", "browse":
            return ("browser", "globe", "开浏览器")
        case "read", "read_file", "view", "cat", "open":
            return ("doc", "doc", "读文件")
        case "task", "subagent":
            return ("task", "flag", "派任务")
        case "skill":
            return ("skill", "star", "用技能")
        case "todowrite", "todo", "todo_write", "plan":
            return ("todo", "doc", "记待办")
        case "question", "ask", "ask_user":
            return ("bang", "bang", "问问题")
        default:
            let raw = (toolKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty || raw.lowercased() == "tool" {
                return ("gear", "gear", "干活")
            }
            return ("external", "gear", "外部工具")
        }
    }

    private func toolLabel(_ toolKey: String) -> String {
        let map: [String: String] = [
            "shell": "跑命令", "bash": "跑命令", "execute": "跑代码", "command": "跑命令", "pty": "跑命令", "terminal": "跑命令", "shell_command": "跑命令",
            "read": "读文件", "read_file": "读文件", "view": "看文件", "cat": "读文件", "open": "打开文件",
            "task": "派任务", "subagent": "派任务", "todowrite": "记待办", "todo": "记待办", "todo_write": "记待办", "plan": "做计划", "skill": "用技能",
            "edit": "改文件", "write": "写文件", "apply_patch": "改文件", "patch": "改文件",
            "multiedit": "改文件", "replace": "改文件", "edit_file": "改文件", "write_file": "写文件",
            "grep": "搜代码", "glob": "找文件", "list": "列目录", "ls": "列目录",
            "webfetch": "读网页", "websearch": "搜网页", "web_search": "搜网页", "search": "搜索",
            "find": "查找", "browser": "开浏览器", "browse": "开浏览器", "fetch": "抓网页",
            "question": "等你回答", "ask": "等你回答", "ask_user": "等你回答", "gear": "干活",
        ]
        let k = toolKey.lowercased()
        if let label = map[k] { return label }
        if k.isEmpty || k == "tool" { return "干活" }
        return "外部工具"
    }

    /// 第三行任务：只出现在干活中，按动作合并，图标 + 文字 + 数量
    private func bubbleItems(_ st: RuntimeState) -> [BubbleView.BuffItem] {
        guard st.mood == .working else { return [] }
        var counts: [String: Int] = [:]
        var cats: [String: (key: String, icon: String, label: String)] = [:]
        for task in st.tasks {
            let cat = toolCategory(task.toolKey)
            cats[cat.key] = cat
            counts[cat.key, default: 0] += 1
        }
        let priority = ["terminal", "code", "pencil", "task", "browser", "web", "search", "doc", "skill", "todo", "bang", "external", "gear"]
        let order = priority.filter { counts[$0] != nil }
        if order.isEmpty { return [] }
        var arr = order.prefix(3).map { key -> BubbleView.BuffItem in
            let cat = cats[key] ?? toolCategory(key)
            return BubbleView.BuffItem(icon: cat.icon, label: cat.label, stack: counts[key] ?? 1, more: 0)
        }
        if order.count > 3 {
            arr.append(BubbleView.BuffItem(icon: "", label: "", stack: 0, more: order.count - 3))
        }
        return arr
    }

    private func bubbleStatusIcon(_ st: RuntimeState) -> String? {
        switch st.mood {
        case .working: return "wrench"
        case .thinking: return "bulb"
        case .result: return "doc"
        case .waiting: return "bang"
        case .success: return "check"
        case .error, .offline: return "cross"
        default: return nil
        }
    }

    private func bubbleMainText(_ st: RuntimeState) -> String {
        switch st.mood {
        case .working: return "干活中"
        case .thinking: return "思考中…"
        case .result: return "整理中…"
        case .waiting: return st.waitLabel.isEmpty ? "等你确认…" : st.waitLabel
        case .success: return "搞定啦！"
        case .error: return "呜…出错了"
        case .idle: return "在一边打盹"
        case .offline: return "联系不上 Mac mini"
        case .connecting: return "连接中…"
        }
    }

    private func bubbleSessionText(_ st: RuntimeState) -> String {
        switch st.mood {
        case .working, .thinking, .result, .waiting:
            if st.count > 1 { return "\(st.count) 个对话" }
            let title = st.title
            return title.isEmpty ? "未命名对话" : title
        case .success:
            return st.title.isEmpty ? "刚刚完成" : st.title
        case .error:
            return st.title.isEmpty ? "看看会话里发生了什么" : st.title
        default:
            return ""
        }
    }

    private func bubbleTimeText(_ st: RuntimeState) -> String {
        switch st.mood {
        case .working, .thinking, .result, .waiting:
            return fmtDuration((st.now - st.since) * 1000)
        default:
            return ""
        }
    }

    /// 紧凑时长：12 秒 → 0:12，1 分 24 秒 → 1:24，1 小时 → 1:02:03
    private func fmtDuration(_ ms: Double) -> String {
        let total = max(0, Int(ms / 1000))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    private func switchSkin(to skinId: String, mood: Mood, manifest: SkinManifest) {
        switchingTo = skinId
        switchSequence += 1
        // 不做淡出/闪光过渡：新角色首帧准备好后由双缓冲层直接换上，避免任何闪屏
        currentSkinId = skinId
        switchingTo = nil
        sleepStarted = false
        guard let def = manifest.skins[skinId] else { return }
        playMoodClip(mood, def: def, force: true)
    }

    /// 休眠退场 / 唤醒登场：在角色舞台上做轻微缩放，配合窗口淡入淡出
    func playEnterTransition() {
        guard let layer = stageView.layer else { return }
        layer.removeAnimation(forKey: "petLeave")
        let anim = CAKeyframeAnimation(keyPath: "transform.scale")
        anim.values = [0.86, 1.04, 1.0]
        anim.keyTimes = [0, 0.62, 1]
        anim.duration = 0.34
        anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(anim, forKey: "petEnter")
    }

    func playLeaveTransition() {
        guard let layer = stageView.layer else { return }
        layer.removeAnimation(forKey: "petEnter")
        let anim = CABasicAnimation(keyPath: "transform.scale")
        anim.fromValue = 1.0
        anim.toValue = 0.88
        anim.duration = 0.24
        anim.timingFunction = CAMediaTimingFunction(name: .easeIn)
        anim.fillMode = .forwards
        anim.isRemovedOnCompletion = false
        layer.add(anim, forKey: "petLeave")
    }

    func stopRotationTimer() {
        rotationTimer?.invalidate()
        rotationTimer = nil
    }

    private func pickPoolAction(_ key: String, def: SkinDef) -> String? {
        guard let raw = def.clipPools?[key] else { return nil }
        let pool = raw.filter { def.files[$0] != nil }
        guard !pool.isEmpty else { return nil }
        var candidates = pool
        if pool.count > 1, let last = lastPoolAction[key], let idx = candidates.firstIndex(of: last) {
            candidates.remove(at: idx)
        }
        let chosen = candidates.randomElement() ?? pool[0]
        lastPoolAction[key] = chosen
        return chosen
    }

    private func startPoolLoop(key: String, mood: Mood, def: SkinDef, fallback: String?) {
        stopRotationTimer()
        let name = pickPoolAction(key, def: def) ?? fallback ?? def.clips.idle
        playClip(name, loop: true, onEnded: nil)
        schedulePoolRotation(key: key, mood: mood, def: def, name: name)
    }

    private func schedulePoolRotation(key: String, mood: Mood, def: SkinDef, name: String) {
        let count = (def.clipPools?[key] ?? []).filter { def.files[$0] != nil }.count
        guard count > 1 else { return }
        let dur = def.durations?[name] ?? 10.0
        let t = Timer(timeInterval: max(0.8, dur - 0.08), repeats: false) { [weak self, def] _ in
            guard let self = self, !self.dragging, self.currentMood == mood else { return }
            self.rotationTimer = nil
            self.rotatePoolOnce(key: key, mood: mood, def: def)
        }
        RunLoop.main.add(t, forMode: .common)
        rotationTimer = t
    }

    private func rotatePoolOnce(key: String, mood: Mood, def: SkinDef) {
        guard let next = pickPoolAction(key, def: def) else { return }
        playClip(next, loop: true, onEnded: nil)
        schedulePoolRotation(key: key, mood: mood, def: def, name: next)
    }

    func playMoodClip(_ mood: Mood, def: SkinDef, force: Bool = false) {
        if dragging && !force { return }
        switch mood {
        case .idle:
            sleepStarted = false
            startPoolLoop(key: "idle", mood: .idle, def: def, fallback: def.clips.idle)
        case .success:
            stopRotationTimer()
            let name = pickPoolAction("success", def: def) ?? def.clips.success ?? def.clips.idle
            playClip(name, loop: false) { [weak self] in
                guard let self = self else { return }
                if self.currentMood == .success && !self.dragging { self.playMoodClip(.idle, def: def, force: true) }
            }
        case .error:
            stopRotationTimer()
            let name = pickPoolAction("error", def: def) ?? def.clips.error ?? def.clips.idle
            playClip(name, loop: false) { [weak self] in
                guard let self = self else { return }
                if self.currentMood == .error && !self.dragging { self.playMoodClip(.idle, def: def, force: true) }
            }
        default:
            switch mood {
            case .working:
                workingClipStartedAt = nowSec()
                let key = workingVariant == "write" ? "workingEdit" : (workingVariant == "search" ? "workingSearch" : "working")
                startPoolLoop(key: key, mood: .working, def: def, fallback: def.clips.workingClip(for: workingVariant) ?? def.clips.idle)
            case .thinking:
                startPoolLoop(key: "thinking", mood: .thinking, def: def, fallback: def.clips.thinking ?? def.clips.idle)
            case .result:
                startPoolLoop(key: "result", mood: .result, def: def, fallback: def.clips.result ?? def.clips.idle)
            case .waiting:
                startPoolLoop(key: "waiting", mood: .waiting, def: def, fallback: def.clips.waiting ?? def.clips.idle)
            default:
                stopRotationTimer()
                let name = def.clips.clip(for: mood) ?? def.clips.idle
                let loop = (mood == .offline || mood == .connecting)
                playClip(name, loop: loop, onEnded: nil)
            }
        }
    }

    func playClip(_ name: String?, loop: Bool, onEnded: (() -> Void)?) {
        stopRotationTimer()
        if let cb = onPlayClip {
            cb(name, loop, onEnded)
        }
    }

    func playVideo(url: URL, alphaURL: URL?, loop: Bool, crop: CGRect?, onEnded: @escaping () -> Void) {
        videoPlayer.play(url: url, alphaURL: alphaURL, loop: loop,
                         crop: crop ?? CGRect(x: 0, y: 0, width: 1, height: 1), onEnded: onEnded)
    }

    func pauseVideo() {
        stopRotationTimer()
        videoPlayer.pause()
    }

    func resumeVideo() {
        videoPlayer.resume()
    }

    // ---------- 鼠标交互 ----------
    override func mouseDown(with event: NSEvent) {
        guard let win = window else { return }
        let p = convert(event.locationInWindow, from: nil)
        guard isInHitArea(p) else { return }

        // 交给系统原生窗口拖拽：由 WindowServer 接管移动，比在 mouseDragged 里逐帧 setFrameOrigin 平滑得多
        let startOrigin = win.frame.origin
        let wasMovable = win.isMovable
        var dragStarted = false
        let dragTimer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self, weak win] _ in
            guard let self = self, let win = win, !dragStarted else { return }
            let dx = win.frame.origin.x - startOrigin.x
            let dy = win.frame.origin.y - startOrigin.y
            if hypot(dx, dy) > 4 {
                dragStarted = true
                self.dragging = true
                self.onDragStarted?()
            }
        }
        RunLoop.main.add(dragTimer, forMode: .common)
        win.isMovable = true
        win.performDrag(with: event)
        dragTimer.invalidate()
        win.isMovable = wasMovable

        if !dragStarted {
            let dx = win.frame.origin.x - startOrigin.x
            let dy = win.frame.origin.y - startOrigin.y
            if hypot(dx, dy) > 4 {
                dragStarted = true
                dragging = true
                onDragStarted?()
            }
        }
        dragging = false
        if dragStarted {
            onDragEnded?()
            return
        }

        // 没移动就是一次点击
        let now = nowSec()
        if now - lastClickAt < 0.35 {
            lastClickAt = 0
            onOpenOpenCode?()
            return
        }
        lastClickAt = now
        // 单击互动：播放点击动作（由 controller 根据当前皮肤提供）
        NotificationCenter.default.post(name: .petClicked, object: nil)
    }

    override func mouseUp(with event: NSEvent) {
        // mouseDown 里的原生拖拽/点击逻辑已经覆盖，不再单独处理
    }

    override func rightMouseDown(with event: NSEvent) {
        // 右键不做任何事（菜单在顶部菜单栏）
    }
}

extension Notification.Name {
    static let petClicked = Notification.Name("petClicked")
}
