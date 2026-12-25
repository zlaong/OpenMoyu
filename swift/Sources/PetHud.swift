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

// MARK: - 8×8 像素图标点阵（与 Electron 版、旧气泡同一套）

enum PixelIcons {
    static let maps: [String: [String]] = [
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
        "moon":     ["...####.", "..##....", ".##.....", ".##.....", ".##.....", ".##.....", "..##....", "...####."],
        "quote":    [".##..##.", ".##..##.", "........", "........", "........", "........", "........", "........"],
        "sweat":    ["...##...", "...##...", "..####..", "..####..", ".######.", ".######.", "..####..", "...##..."],
        "heart":    [".##..##.", "########", "########", "########", ".######.", "..####..", "...##...", "........"],
    ]

    static func draw(_ name: String, in rect: NSRect, color: NSColor) {
        guard let rows = maps[name], let first = rows.first else { return }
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

    static func cgImage(name: String, size: CGFloat, color: NSColor, backing: CGFloat) -> CGImage? {
        let px = max(1, Int((size * backing).rounded(.up)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        cg.scaleBy(x: backing, y: backing)
        cg.clear(CGRect(x: 0, y: 0, width: px, height: px))
        let ns = NSGraphicsContext(cgContext: cg, flipped: false)
        let old = NSGraphicsContext.current
        NSGraphicsContext.current = ns
        draw(name, in: NSRect(x: 0, y: 0, width: size, height: size), color: color)
        NSGraphicsContext.current = old
        return cg.makeImage()
    }
}

// MARK: - 状态与情绪的配色 / 图标

struct MoodVisual {
    let label: String
    let icon: String
    let color: NSColor
    let isAlert: Bool

    static func of(_ mood: Mood) -> MoodVisual {
        switch mood {
        case .working: return MoodVisual(label: "干活中", icon: "wrench", color: hudColor(0x4aa8e0), isAlert: false)
        case .thinking: return MoodVisual(label: "思考中", icon: "bulb", color: hudColor(0x8d7ae6), isAlert: false)
        case .result: return MoodVisual(label: "整理中", icon: "doc", color: hudColor(0x3fb59a), isAlert: false)
        case .waiting: return MoodVisual(label: "等你确认", icon: "bang", color: hudColor(0xd6982b), isAlert: true)
        case .success: return MoodVisual(label: "搞定啦", icon: "check", color: hudColor(0x4fb457), isAlert: false)
        case .error: return MoodVisual(label: "出错了", icon: "cross", color: hudColor(0xe35a74), isAlert: false)
        case .idle: return MoodVisual(label: "空闲", icon: "moon", color: hudColor(0xa1938a), isAlert: false)
        case .connecting: return MoodVisual(label: "连接中", icon: "dots", color: hudColor(0x8fa3b8), isAlert: false)
        case .offline: return MoodVisual(label: "离线", icon: "cross", color: hudColor(0xb3a69a), isAlert: false)
        }
    }
}

struct EmotionVisual {
    let color: NSColor
    let icon: String

    static func of(_ emotion: SpeechEmotion) -> EmotionVisual {
        switch emotion {
        case .normal: return EmotionVisual(color: hudColor(0x7ee8ff), icon: "quote")
        case .proud: return EmotionVisual(color: hudColor(0xc9adff), icon: "star")
        case .complain: return EmotionVisual(color: hudColor(0xff8aa0), icon: "sweat")
        case .worry: return EmotionVisual(color: hudColor(0xffd23f), icon: "bang")
        case .comfort: return EmotionVisual(color: hudColor(0x8dff9c), icon: "heart")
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
    static let plateH: CGFloat = 24
    static let shadowDY: CGFloat = 2
    static let totalHeight: CGFloat = 26
    private static let borderW: CGFloat = 1.5
    private static let padLeft: CGFloat = 8
    private static let padRight: CGFloat = 11
    private static let iconSize: CGFloat = 12
    private static let iconGap: CGFloat = 6
    private static let chipIconGap: CGFloat = 5
    private static let chipGap: CGFloat = 10
    private static let radius: CGFloat = 9
    private static let maxWidth: CGFloat = 262

    private(set) var currentMood: Mood = .connecting
    private(set) var items: [PlateItem] = []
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
        NSFont.systemFont(ofSize: 12 * s, weight: .bold)
    }

    private func chipFont(_ s: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: 12 * s, weight: .bold)
    }

    private func moreFont(_ s: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: 11.5 * s, weight: .semibold)
    }

    private func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private func chipWidth(_ item: PlateItem, scale s: CGFloat) -> CGFloat {
        if item.more > 0 { return textWidth(item.text, moreFont(s)) }
        return (Self.iconSize + Self.chipIconGap) * s + textWidth(item.text, chipFont(s))
    }

    func measuredWidth(scale s: CGFloat) -> CGFloat {
        let chrome = (Self.borderW * 2 + Self.padLeft + Self.padRight) * s
        if showsItems {
            var content: CGFloat = 0
            for (i, it) in items.enumerated() {
                if i > 0 { content += Self.chipGap * s }
                content += chipWidth(it, scale: s)
            }
            return min(Self.maxWidth * s, ceil(chrome + content))
        }
        let vis = MoodVisual.of(currentMood)
        let singleChrome = chrome + (Self.iconSize + Self.iconGap) * s
        return ceil(textWidth(vis.label, labelFont(s)) + singleChrome)
    }

    /// 请求把状态牌摆到目标位置：宽度变化时从当前宽度平滑过渡并保持水平居中；首次或缩放时直接落位
    func setTargetFrame(_ target: NSRect, animated: Bool) {
        layoutTarget = target
        if !animated || !hasLaidOut || frame.width < 1 || abs(frame.width - target.width) < 0.35 {
            frame = target
            hasLaidOut = true
            layoutActive = false
            needsDisplay = true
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
            x: (Self.borderW + Self.padLeft) * scale + size / 2,
            y: (Self.shadowDY + (Self.plateH - Self.iconSize) / 2) * scale + size / 2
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
        let key = "\(name)|\(s)|\(backing)"
        if let cached = iconCache[key] { return cached }
        if let img = PixelIcons.cgImage(name: name, size: Self.iconSize * s, color: color, backing: backing) {
            if iconCache.count > 40 { iconCache.removeAll() }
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
            x: (Self.borderW + Self.padLeft) * s + size / 2,
            y: (Self.shadowDY + (Self.plateH - Self.iconSize) / 2) * s + size / 2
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
        let centerY = (Self.shadowDY + Self.plateH / 2) * s
        var x = (Self.borderW + Self.padLeft) * s
        let now = CACurrentMediaTime()
        let chipColor = MoodVisual.of(.working).color
        let textColor = hudColor(0x6b5140)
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
            if let img = PixelIcons.cgImage(name: item.icon, size: iconSide, color: chipColor, backing: iconBacking) {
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
        let alpha: CGFloat = currentMood == .offline ? 0.72 : (currentMood == .connecting ? 0.82 : 1)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.setAlpha(alpha)

        let now = CACurrentMediaTime()
        let p: CGFloat = contentActive
            ? Self.easeOut(CGFloat(min(1, max(0, (now - contentStart) / Self.contentDur))))
            : 1
        let oldVis = outgoingVisual ?? vis

        let border = Self.borderW * s
        let inset = border / 2
        let shadowDY = Self.shadowDY * s
        let plateRect = NSRect(x: inset, y: shadowDY + inset, width: bounds.width - border, height: Self.plateH * s - border)
        let radius = Self.radius * s

        // 脚边硬阴影
        let shadowRect = plateRect.offsetBy(dx: 0, dy: -shadowDY)
        hudColor(0x4a3420, 0.26).setFill()
        NSBezierPath(roundedRect: shadowRect, xRadius: radius, yRadius: radius).fill()

        // 纸签底：随新状态淡入混色
        let path = NSBezierPath(roundedRect: plateRect, xRadius: radius, yRadius: radius)
        let oldFill = oldVis.isAlert ? hudColor(0xfff6dc) : hudColor(0xfffaf0)
        let newFill = vis.isAlert ? hudColor(0xfff6dc) : hudColor(0xfffaf0)
        let fill = oldFill.blended(withFraction: p, of: newFill) ?? newFill
        fill.setFill()
        path.fill()

        // 棕边（等你确认 → 琥珀色；离线 → 虚线）
        path.lineWidth = border
        if currentMood == .offline {
            path.setLineDash([3 * s, 2.5 * s], count: 2, phase: 0)
        }
        let oldStroke = oldVis.isAlert ? oldVis.color : hudColor(0x6b5140)
        let newStroke = vis.isAlert ? vis.color : hudColor(0x6b5140)
        let stroke = oldStroke.blended(withFraction: p, of: newStroke) ?? newStroke
        stroke.setStroke()
        path.stroke()

        // 单状态词：旧词上移淡出，新词从下方淡入上移；按牌面裁切，配合外框伸缩像卷帘一样露出文字
        // （干活中且有多枚子任务时由芯片层负责显示）
        ctx.saveGState()
        let clipRect = plateRect.insetBy(dx: border, dy: border)
        NSBezierPath(roundedRect: clipRect, xRadius: max(0, radius - border), yRadius: max(0, radius - border)).addClip()
        let font = labelFont(s)
        let tx = (Self.borderW + Self.padLeft + Self.iconSize + Self.iconGap) * s
        if let out = outgoingVisual, p < 0.999 {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: hudColor(0x6b5140, 1 - p)]
            let text = out.label as NSString
            let th = text.size(withAttributes: attrs).height
            text.draw(at: NSPoint(x: tx, y: plateRect.midY - th / 2 + 2 * s * p), withAttributes: attrs)
        }
        if !showsItems {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: hudColor(0x6b5140, p)]
            let text = vis.label as NSString
            let th = text.size(withAttributes: attrs).height
            text.draw(at: NSPoint(x: tx, y: plateRect.midY - th / 2 - (1 - p) * 3 * s), withAttributes: attrs)
        }
        ctx.restoreGState()
        ctx.restoreGState()
    }

    /// 「搞定啦」：从状态牌左右两侧喷出彩色碎屑和彩带
    func playSuccessSparks() {
        guard bounds.width > 1, let host = layer else { return }
        let s = uiScale
        let colors: [NSColor] = [
            hudColor(0x7dff8a), hudColor(0xffd23f), hudColor(0xff6b8b),
            hudColor(0x7ee8ff), hudColor(0xc4a8ff), hudColor(0xffa45c),
        ]
        let plateW = max(bounds.width, layoutTarget.width)
        let originY = (Self.shadowDY + Self.plateH * 0.72) * s
        let leftX = max(12 * s, plateW * 0.16)
        let rightX = plateW - leftX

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
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0.85, 0]
            fade.keyTimes = [0, 0.6, 0.82, 1]
            fade.duration = duration
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            box.add(fade, forKey: "fade")
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.12) { [weak box] in
                box?.removeFromSuperlayer()
            }
        }

        // 彩色碎屑：小方片 / 圆片，边飞边翻转
        for i in 0..<24 {
            let fromLeft = i % 2 == 0
            let origin = CGPoint(x: fromLeft ? leftX : rightX, y: originY)
            let angle = fromLeft ? rnd(76, 128) : rnd(52, 104)
            let speed = rnd(210, 370) * s
            let gravity = rnd(420, 540) * s
            let duration = Double(rnd(0.95, 1.35))
            let size = CGSize(width: rnd(4.2, 7.2) * s, height: rnd(3.2, 6.4) * s)
            let box = CALayer()
            box.bounds = CGRect(origin: .zero, size: size)
            box.position = origin
            host.addSublayer(box)

            let piece = CALayer()
            piece.bounds = box.bounds
            piece.position = CGPoint(x: size.width / 2, y: size.height / 2)
            piece.backgroundColor = colors[i % colors.count].cgColor
            piece.cornerRadius = (i % 4 == 0) ? min(size.width, size.height) / 2 : 1.1 * s
            box.addSublayer(piece)

            let fly = CAKeyframeAnimation(keyPath: "position")
            fly.values = path(origin: origin, angleDeg: angle, speed: speed, gravity: gravity, duration: duration, wobble: 0, phase: 0).map { NSValue(point: $0) }
            fly.duration = duration
            fly.timingFunction = CAMediaTimingFunction(name: .linear)
            fly.fillMode = .forwards
            fly.isRemovedOnCompletion = false
            box.add(fly, forKey: "fly")

            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0.0
            spin.toValue = Double(rnd(-5.5, 5.5))
            spin.duration = duration
            spin.fillMode = .forwards
            spin.isRemovedOnCompletion = false
            box.add(spin, forKey: "spin")

            let flutter = CAKeyframeAnimation(keyPath: "transform.scale.x")
            flutter.values = [1.0, 0.3, 1.0, 0.45, 1.0]
            flutter.duration = Double(rnd(0.22, 0.4))
            flutter.repeatCount = .infinity
            piece.add(flutter, forKey: "flutter")

            attach(box, duration: duration)
        }

        // 彩带：弯曲细条，更轻更慢，边扭转边飘落
        for i in 0..<7 {
            let fromLeft = i % 2 == 0
            let origin = CGPoint(x: fromLeft ? leftX : rightX, y: originY)
            let angle = fromLeft ? rnd(74, 118) : rnd(62, 106)
            let speed = rnd(260, 410) * s
            let gravity = rnd(300, 390) * s
            let duration = Double(rnd(1.25, 1.75))
            let w = 10 * s
            let h = rnd(17, 27) * s
            let phase = rnd(0, 6.28)
            let box = CALayer()
            box.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            box.position = origin
            host.addSublayer(box)

            let rib = CAShapeLayer()
            rib.frame = box.bounds
            let p = CGMutablePath()
            let steps = 12
            for k in 0...steps {
                let t = CGFloat(k) / CGFloat(steps)
                let x = w / 2 + sin(t * .pi * 2.4 + phase) * w * 0.32
                let y = t * h
                if k == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            rib.path = p
            rib.fillColor = nil
            rib.strokeColor = colors[(i + 2) % colors.count].cgColor
            rib.lineWidth = rnd(2.8, 3.8) * s
            rib.lineCap = .round
            rib.lineJoin = .round
            box.addSublayer(rib)

            let fly = CAKeyframeAnimation(keyPath: "position")
            fly.values = path(origin: origin, angleDeg: angle, speed: speed, gravity: gravity, duration: duration, wobble: 5 * s, phase: phase).map { NSValue(point: $0) }
            fly.duration = duration
            fly.timingFunction = CAMediaTimingFunction(name: .linear)
            fly.fillMode = .forwards
            fly.isRemovedOnCompletion = false
            box.add(fly, forKey: "fly")

            let twirl = CABasicAnimation(keyPath: "transform.rotation.z")
            twirl.fromValue = 0.0
            twirl.toValue = Double(rnd(-3.4, 3.4))
            twirl.duration = duration
            twirl.fillMode = .forwards
            twirl.isRemovedOnCompletion = false
            box.add(twirl, forKey: "twirl")

            let twist = CAKeyframeAnimation(keyPath: "transform.scale.x")
            twist.values = [1.0, 0.25, 0.85, 0.35, 1.0]
            twist.duration = Double(rnd(0.32, 0.5))
            twist.repeatCount = .infinity
            rib.add(twist, forKey: "twist")

            attach(box, duration: duration)
        }
    }
}

// MARK: - 头顶台词气泡（沿用深蓝像素气泡的骨架：深蓝底 + 米白描边 + 硬阴影 + 底部尖尾）

final class SpeechBubbleView: NSView {
    static let outlineW: CGFloat = 1
    static let borderW: CGFloat = 2
    static let cornerRadius: CGFloat = 6
    static let shadowDX: CGFloat = 3
    static let shadowDY: CGFloat = 3
    static let tailH: CGFloat = 8
    static let tailHalfW: CGFloat = 8
    static let tailInnerHalfW: CGFloat = 6
    static let tailInnerH: CGFloat = 6
    static let padLeft: CGFloat = 12
    static let padRight: CGFloat = 13
    static let padTop: CGFloat = 9
    static let padBottom: CGFloat = 10
    static let iconSize: CGFloat = 14
    static let iconGap: CGFloat = 7
    static let maxPanelW: CGFloat = 262
    static let minPanelW: CGFloat = 96
    static let maxLines: Int = 3
    /// 文字区域最大宽度（面板 262 扣掉描边、内边距和图标）
    static let maxTextW: CGFloat = maxPanelW - (borderW * 2 + padLeft + padRight + iconSize + iconGap)
    private static let lineSpacing: CGFloat = 3.5
    private static let panelColor = hudColor(0x15122b)
    private static let inkColor = hudColor(0xf4efe0)

    var line: String = ""
    var emotion: SpeechEmotion = .normal
    var uiScale: CGFloat = 1
    var bubbleOpacity: CGFloat = 1
    var visible = false

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func textFont(_ s: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: 13.5 * s, weight: .bold)
    }

    private func lineHeight(_ s: CGFloat) -> CGFloat {
        let f = textFont(s)
        return ceil(f.ascender - f.descender + f.leading)
    }

    private func attributes(_ s: CGFloat, lineBreak: NSLineBreakMode) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = Self.lineSpacing * s
        style.lineBreakMode = lineBreak
        return [.font: textFont(s), .foregroundColor: Self.inkColor, .paragraphStyle: style]
    }

    private func chromeWidth(_ s: CGFloat) -> CGFloat {
        (Self.borderW * 2 + Self.padLeft + Self.padRight + Self.iconSize + Self.iconGap) * s
    }

    func measuredPanelWidth(_ s: CGFloat) -> CGFloat {
        let text = line.isEmpty ? "…" : line
        let natural = ceil((text as NSString).size(withAttributes: [.font: textFont(s)]).width)
        let textW = min(Self.maxTextW * s, max(20 * s, natural))
        return ceil(min(Self.maxPanelW * s, max(Self.minPanelW * s, chromeWidth(s) + textW)))
    }

    private func textAreaSize(panelW: CGFloat, s: CGFloat) -> CGSize {
        let textW = max(10, panelW - chromeWidth(s))
        let text = line.isEmpty ? "…" : line
        let attr = NSAttributedString(string: text, attributes: attributes(s, lineBreak: .byWordWrapping))
        let maxH = lineHeight(s) * CGFloat(Self.maxLines) + Self.lineSpacing * s * CGFloat(Self.maxLines - 1)
        let rect = attr.boundingRect(with: CGSize(width: textW, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        let h = min(ceil(rect.height), maxH)
        return CGSize(width: textW, height: max(lineHeight(s), h))
    }

    func measuredPanelHeight(panelW: CGFloat, scale s: CGFloat) -> CGFloat {
        let ts = textAreaSize(panelW: panelW, s: s)
        return ceil((Self.borderW * 2 + Self.padTop + Self.padBottom) * s + ts.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard visible, !line.isEmpty, bounds.width > 1, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let s = uiScale
        let panelW = measuredPanelWidth(s)
        let panelH = measuredPanelHeight(panelW: panelW, scale: s)
        let outline = Self.outlineW * s
        let border = Self.borderW * s
        let panelRect = NSRect(x: outline, y: Self.tailH * s, width: panelW, height: panelH)
        let outerRect = panelRect.insetBy(dx: -outline, dy: -outline)
        let radius = Self.cornerRadius * s
        let midX = panelRect.midX
        let baseY = panelRect.minY

        // 右下硬阴影 + 最外层黑色轮廓，让米白描边在浅色桌面也看得清
        let shadowRect = outerRect.offsetBy(dx: Self.shadowDX * s, dy: -Self.shadowDY * s)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: shadowRect, xRadius: radius + outline, yRadius: radius + outline).fill()
        NSBezierPath(roundedRect: outerRect, xRadius: radius + outline, yRadius: radius + outline).fill()

        // 底部尖头尾巴的黑色轮廓 + 尾口
        let darkTail = NSBezierPath()
        darkTail.move(to: NSPoint(x: midX - (Self.tailHalfW + Self.outlineW) * s, y: baseY))
        darkTail.line(to: NSPoint(x: midX + (Self.tailHalfW + Self.outlineW) * s, y: baseY))
        darkTail.line(to: NSPoint(x: midX, y: baseY - Self.tailH * s))
        darkTail.close()
        darkTail.fill()

        let mouthY = baseY + border
        let innerW = Self.tailInnerHalfW * s
        let mouth = NSBezierPath()
        mouth.move(to: NSPoint(x: midX - innerW, y: baseY))
        mouth.line(to: NSPoint(x: midX, y: baseY - Self.tailInnerH * s))
        mouth.line(to: NSPoint(x: midX + innerW, y: baseY))
        mouth.line(to: NSPoint(x: midX + innerW, y: mouthY))
        mouth.line(to: NSPoint(x: midX - innerW, y: mouthY))
        mouth.close()

        // 面板 + 尾巴内部合并成一条路径，按气泡透明度一次填色
        let interior = NSBezierPath(roundedRect: panelRect, xRadius: radius, yRadius: radius)
        interior.append(mouth)
        interior.windingRule = .nonZero
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        NSColor.black.setFill()
        interior.fill()
        ctx.restoreGState()
        let opacity = max(0, min(1, bubbleOpacity))
        Self.panelColor.withAlphaComponent(opacity).setFill()
        interior.fill()

        // 2px 米白描边（尾口处断开）
        let borderInset = border / 2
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
        Self.inkColor.setStroke()
        borderPath.lineWidth = border
        borderPath.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // 米白尾巴
        let creamTail = NSBezierPath()
        creamTail.move(to: NSPoint(x: midX - Self.tailHalfW * s, y: baseY))
        creamTail.line(to: NSPoint(x: midX + Self.tailHalfW * s, y: baseY))
        creamTail.line(to: NSPoint(x: midX, y: baseY - (Self.tailH - Self.outlineW) * s))
        creamTail.close()
        let tailClip = NSBezierPath(rect: bounds.insetBy(dx: -2, dy: -2))
        tailClip.append(mouth)
        tailClip.windingRule = .evenOdd
        NSGraphicsContext.saveGraphicsState()
        tailClip.addClip()
        Self.inkColor.setFill()
        creamTail.fill()
        NSGraphicsContext.restoreGraphicsState()

        // 情绪强调色：左侧小竖条 + 像素图标
        let ev = EmotionVisual.of(emotion)
        let barRect = NSRect(x: panelRect.minX + border + 1 * s, y: panelRect.minY + 10 * s, width: 2.5 * s, height: panelRect.height - 20 * s)
        ev.color.setFill()
        NSBezierPath(roundedRect: barRect, xRadius: 1.25 * s, yRadius: 1.25 * s).fill()

        let ts = textAreaSize(panelW: panelW, s: s)
        let innerTop = panelRect.maxY - border
        let textTop = innerTop - Self.padTop * s
        let iconSide = Self.iconSize * s
        let iconRect = NSRect(
            x: panelRect.minX + (Self.borderW + Self.padLeft) * s,
            y: textTop - lineHeight(s) / 2 - iconSide / 2,
            width: iconSide,
            height: iconSide
        )
        PixelIcons.draw(ev.icon, in: iconRect, color: ev.color)

        // 台词文字（最多三行，超出末尾省略）
        let textX = panelRect.minX + (Self.borderW + Self.padLeft + Self.iconSize + Self.iconGap) * s
        let textRect = NSRect(x: textX, y: textTop - ts.height, width: ts.width, height: ts.height)
        let attr = NSAttributedString(string: line, attributes: attributes(s, lineBreak: .byWordWrapping))
        attr.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine], context: nil)
    }
}
