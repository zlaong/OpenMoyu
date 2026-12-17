import Cocoa
import AVFoundation
import QuartzCore

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 头顶状态徽章：圆形玻璃底 + 状态图标（可带多会话角标和旋转光环），
/// 详细文字只在鼠标悬停的 tooltip 里展示，不再常驻挡住角色。
final class BubbleView: NSView {
    struct BuffItem {
        var icon: String = ""
        var label: String = ""
        var stack: Int = 0
        var more: Int = 0
    }

    var mainText: String = ""       // 非干活状态的第一行：状态文字
    var sessionText: String = ""    // 第二行：会话 · 时间
    var statusIcon: String? = nil   // 状态文字前的像素小图标
    var mood: Mood = .connecting
    var items: [BuffItem] = []      // 干活中的第一行：子任务（图标 + 文字 + 数量）
    var visible: Bool = false
    var uiScale: CGFloat = 1.0

    private var phase = false
    private var animTimer: Timer?
    private var animMood: Mood?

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
    ]

    private static let padLeft: CGFloat = 8
    private static let padRight: CGFloat = 8
    static let tailH: CGFloat = 5
    private static let rowGap: CGFloat = 4
    private static let chipGap: CGFloat = 10

    func panelHeight(_ s: CGFloat) -> CGFloat { 42 * s }

    private func statusFont(_ s: CGFloat) -> NSFont { NSFont.monospacedSystemFont(ofSize: 11.5 * s, weight: .bold) }
    private func sessionFont(_ s: CGFloat) -> NSFont { NSFont.monospacedSystemFont(ofSize: 9.5 * s, weight: .regular) }
    private func chipFont(_ s: CGFloat) -> NSFont { NSFont.monospacedSystemFont(ofSize: 10 * s, weight: .bold) }

    private func chipText(_ item: BuffItem) -> String {
        if item.more > 0 { return "+\(item.more)" }
        return item.stack > 1 ? "\(item.label)×\(item.stack)" : item.label
    }

    private func textWidth(_ text: String, _ font: NSFont) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    /// 第一行内容宽度：干活中是子任务串，其他状态是状态文字
    private func line1Width(_ s: CGFloat) -> CGFloat {
        if !items.isEmpty {
            var w: CGFloat = 0
            for (i, it) in items.enumerated() {
                if i > 0 { w += BubbleView.chipGap * s }
                let tw = textWidth(chipText(it), chipFont(s))
                w += it.more > 0 ? tw : 16 * s + tw
            }
            return w
        }
        return textWidth(mainText, statusFont(s)) + (statusIcon != nil ? 15 * s : 0)
    }

    /// 气泡内容需要的宽度（含内边距与阴影）
    func measuredWidth(_ s: CGFloat) -> CGFloat {
        let w = max(line1Width(s), textWidth(sessionText, sessionFont(s)), 40 * s)
        return w + (BubbleView.padLeft + BubbleView.padRight + 3) * s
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

    private func animationInterval() -> Double? {
        switch mood {
        case .working: return 0.5
        case .thinking: return 0.6
        case .waiting: return 0.3
        case .error: return 0.2
        case .success: return 0.4
        default: return nil
        }
    }

    /// 根据状态启停步进动画；同状态复用定时器，避免刷新重置相位造成闪动
    func syncAnimation() {
        guard visible, let interval = animationInterval() else {
            animTimer?.invalidate()
            animTimer = nil
            animMood = nil
            phase = false
            return
        }
        if animTimer != nil && animMood == mood { return }
        animTimer?.invalidate()
        animMood = mood
        phase = false
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self = self, self.visible else { return }
            self.phase.toggle()
            self.needsDisplay = true
        }
        RunLoop.main.add(t, forMode: .common)
        animTimer = t
    }

    private func drawPixelIcon(_ name: String, in rect: NSRect, color: NSColor) {
        guard let rows = BubbleView.pix[name] else { return }
        let cell = rect.width / 8.0
        color.setFill()
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() where ch == "#" {
                let r = NSRect(
                    x: rect.minX + CGFloat(x) * cell,
                    y: rect.minY + CGFloat(7 - y) * cell,
                    width: cell + 0.35,
                    height: cell + 0.35
                )
                NSBezierPath(rect: r).fill()
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard visible else { return }
        let s = uiScale
        let ink = NSColor(calibratedRed: 244/255, green: 239/255, blue: 224/255, alpha: 1)
        let panel = NSColor(calibratedRed: 21/255, green: 18/255, blue: 43/255, alpha: 0.96)
        let muted = NSColor(calibratedRed: 184/255, green: 176/255, blue: 221/255, alpha: 1)
        let black = NSColor.black
        let accent = accentColor()

        let tailH = BubbleView.tailH * s
        let panelH = panelHeight(s)
        let panelRect = NSRect(x: 1 * s, y: tailH + 2 * s, width: bounds.width - 3 * s, height: panelH)

        // 硬阴影
        black.setFill()
        NSBezierPath(rect: panelRect.offsetBy(dx: 1.5 * s, dy: -1.5 * s)).fill()

        // 像素对话尾巴
        let tw = 10 * s
        let tx = bounds.midX - tw / 2
        let tailPath = NSBezierPath()
        tailPath.move(to: NSPoint(x: tx, y: panelRect.minY + 1))
        tailPath.line(to: NSPoint(x: tx + 2.5 * s, y: 1 * s))
        tailPath.line(to: NSPoint(x: tx + tw - 2.5 * s, y: 1 * s))
        tailPath.line(to: NSPoint(x: tx + tw, y: panelRect.minY + 1))
        tailPath.close()
        panel.setFill()
        tailPath.fill()
        ink.setStroke()
        tailPath.lineWidth = 1.6 * s
        tailPath.stroke()
        panel.setFill()
        NSBezierPath(rect: NSRect(x: tx + 1.6 * s, y: panelRect.minY - 0.2 * s, width: tw - 3.2 * s, height: 2.4 * s)).fill()

        // 面板
        panel.setFill()
        NSBezierPath(rect: panelRect).fill()
        ink.setStroke()
        let framePath = NSBezierPath(rect: panelRect.insetBy(dx: 0.8 * s, dy: 0.8 * s))
        framePath.lineWidth = 1.6 * s
        framePath.stroke()

        let left = panelRect.minX + BubbleView.padLeft * s
        let right = panelRect.maxX - BubbleView.padRight * s
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .left

        // ---------- 第一行：干活中 = 子任务；其他状态 = 状态文字 ----------
        let line1H = 14 * s
        let line1Y = panelRect.maxY - 6 * s - line1H
        var blink: CGFloat = 1
        if mood == .thinking || mood == .waiting { blink = phase ? 0.45 : 1 }
        if !items.isEmpty {
            let chipAttrs: [NSAttributedString.Key: Any] = [.font: chipFont(s), .foregroundColor: ink, .paragraphStyle: style]
            let mutedAttrs: [NSAttributedString.Key: Any] = [.font: chipFont(s), .foregroundColor: muted, .paragraphStyle: style]
            let bob: CGFloat = phase ? 1 * s : 0
            var x = left
            for (i, it) in items.enumerated() {
                if i > 0 { x += BubbleView.chipGap * s }
                let txt = chipText(it) as NSString
                let tw = txt.size(withAttributes: chipAttrs).width
                if it.more > 0 {
                    txt.draw(in: NSRect(x: x, y: line1Y, width: tw + 2, height: line1H), withAttributes: mutedAttrs)
                    x += tw
                    continue
                }
                let iconRect = NSRect(x: x, y: line1Y + (line1H - 12 * s) / 2 + bob, width: 12 * s, height: 12 * s)
                drawPixelIcon(it.icon, in: iconRect, color: accent)
                x += 16 * s
                txt.draw(in: NSRect(x: x, y: line1Y, width: tw + 2, height: line1H), withAttributes: chipAttrs)
                x += tw
            }
        } else {
            var statusX = left
            if let iconName = statusIcon {
                let side = 12 * s
                var iconRect = NSRect(x: left, y: line1Y + (line1H - side) / 2, width: side, height: side)
                if mood == .error { iconRect.origin.x += phase ? 1 * s : -0.5 * s }
                drawPixelIcon(iconName, in: iconRect, color: accent.withAlphaComponent(blink))
                if mood == .success && phase {
                    let spark: CGFloat = 2 * s
                    ink.setFill()
                    NSBezierPath(rect: NSRect(x: iconRect.minX - 3 * s, y: iconRect.maxY - spark + 1 * s, width: spark, height: spark)).fill()
                    NSBezierPath(rect: NSRect(x: iconRect.maxX + 1 * s, y: iconRect.maxY - 2 * s, width: spark, height: spark)).fill()
                }
                statusX = left + 15 * s
            }
            (mainText as NSString).draw(
                in: NSRect(x: statusX, y: line1Y, width: right - statusX, height: line1H),
                withAttributes: [.font: statusFont(s), .foregroundColor: accent.withAlphaComponent(blink), .paragraphStyle: style]
            )
        }

        // ---------- 第二行：会话 · 时间 ----------
        let line2H = 12 * s
        let line2Y = line1Y - BubbleView.rowGap * s - line2H
        (sessionText as NSString).draw(
            in: NSRect(x: left, y: line2Y, width: right - left, height: line2H),
            withAttributes: [.font: sessionFont(s), .foregroundColor: muted, .paragraphStyle: style]
        )
    }
}

final class PetView: NSView {
    var onOpenSettings: (() -> Void)?
    var onOpenOpenCode: (() -> Void)?
    var onDragStarted: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onPlayClip: ((String?, Bool, (() -> Void)?) -> Void)?

    let bubbleView = BubbleView()
    let stageView = NSView()
    var currentLayer: AVPlayerLayer?
    var pendingLayer: AVPlayerLayer?
    var readyObservation: NSKeyValueObservation?
    var pendingReveal = 0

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

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        stageView.wantsLayer = true
        stageView.layer?.backgroundColor = NSColor.clear.cgColor
        stageView.layer?.masksToBounds = false
        addSubview(stageView)

        bubbleView.wantsLayer = true
        bubbleView.alphaValue = 0
        addSubview(bubbleView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func applyLayout(scale: CGFloat) {
        self.scale = scale
        let w = 360 * scale
        let h = 300 * scale
        frame = NSRect(x: 0, y: 0, width: w, height: h)
        let stageRect = NSRect(x: 8 * scale, y: 6 * scale, width: 344 * scale, height: 194 * scale)
        stageView.frame = stageRect
        currentLayer?.frame = stageView.bounds
        pendingLayer?.frame = stageView.bounds
        bubbleView.uiScale = scale
        layoutBubble()
    }

    /// 像素气泡：宽度取三行里最宽的一行，上限 230px，水平居中
    private func layoutBubble() {
        let s = scale
        let contentW = bubbleView.measuredWidth(s)
        let maxW = min(230 * s, bounds.width - 8 * s)
        let width = min(maxW, max(110 * s, contentW))
        let height = (BubbleView.tailH + 2) * s + bubbleView.panelHeight(s) + 2 * s
        let bubbleX = (bounds.width - width) / 2
        let bubbleY = stageView.frame.maxY - 6 * s
        bubbleView.frame = NSRect(x: bubbleX, y: bubbleY, width: width, height: height)
        bubbleView.needsDisplay = true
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
            rects.append(bubbleView.frame)
        }
        return rects
    }

    func isInHitArea(_ point: NSPoint) -> Bool {
        for r in hitRects() where r.contains(point) { return true }
        return false
    }

    func apply(state st: RuntimeState, manifest: SkinManifest) {
        let moodChanged = st.mood != currentMood
        currentMood = st.mood
        if abs(CGFloat(st.scale) - scale) > 0.001 {
            applyLayout(scale: CGFloat(st.scale))
            window?.setContentSize(NSSize(width: 360 * CGFloat(st.scale), height: 300 * CGFloat(st.scale)))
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
            let newItems = bubbleItems(st)
            bubbleView.mainText = statusText
            bubbleView.sessionText = [sessionText, timeText].filter { !$0.isEmpty }.joined(separator: " · ")
            bubbleView.statusIcon = bubbleStatusIcon(st)
            bubbleView.mood = st.mood
            bubbleView.items = newItems
            // 悬停提示：气泡里放不下的每个任务明细在这里逐条列出
            var tipParts: [String] = [statusText + (timeText.isEmpty ? "" : " · " + timeText)]
            if !sessionText.isEmpty { tipParts.append(sessionText) }
            if st.mood == .working && !newItems.isEmpty {
                let chips = newItems.map { it -> String in
                    if it.more > 0 { return "+\(it.more)" }
                    return it.stack > 1 ? "\(it.label)×\(it.stack)" : it.label
                }
                tipParts.append(chips.joined(separator: "、"))
                if st.tasks.count > 1 {
                    let lines = st.tasks.prefix(5).map { task -> String in
                        let c = task.toolCount > 1 ? "×\(task.toolCount)" : ""
                        let title = task.title.count > 24 ? String(task.title.prefix(24)) + "…" : task.title
                        return "· \(toolLabel(task.toolKey))\(c) · \(title)"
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
            if bubbleView.alphaValue < 0.99 {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.15
                    bubbleView.animator().alphaValue = 1
                }
            }
        } else if bubbleView.alphaValue > 0.01 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                bubbleView.animator().alphaValue = 0
            }
        } else {
            bubbleView.visible = false
            bubbleView.toolTip = nil
            bubbleView.syncAnimation()
            bubbleView.needsDisplay = true
        }

        if !st.skinId.isEmpty && st.skinId != currentSkinId && st.skinId != switchingTo {
            switchSkin(to: st.skinId, mood: st.mood, manifest: manifest)
        } else if currentSkinId.isEmpty {
            currentSkinId = st.skinId.isEmpty ? "deepseek" : st.skinId
            if let def = manifest.skins[currentSkinId] {
                playMoodClip(st.mood, def: def, force: true)
            }
        } else if moodChanged && switchingTo == nil && !dragging {
            // 只有状态真正变化时才切动作；每秒的定时刷新不能重播当前视频，否则会不停闪
            if let def = manifest.skins[currentSkinId] {
                playMoodClip(st.mood, def: def, force: false)
            }
        }
    }

    /// 把工具原始名映射到 8x8 像素图标
    private func pixelIconKey(_ toolKey: String?) -> String {
        switch (toolKey ?? "").lowercased() {
        case "shell", "bash", "execute", "terminal", "command", "pty", "shell_command":
            return "terminal"
        case "read", "read_file", "view", "cat", "open", "task", "todowrite", "todo", "plan", "skill":
            return "doc"
        case "edit", "write", "apply_patch", "patch", "multiedit", "replace", "edit_file", "write_file":
            return "pencil"
        case "grep", "glob", "list", "ls", "webfetch", "websearch", "web_search", "search", "find", "browser", "browse", "fetch":
            return "search"
        case "question", "ask", "ask_user":
            return "bang"
        default:
            return "gear"
        }
    }

    private func toolLabel(_ toolKey: String) -> String {
        let map: [String: String] = [
            "shell": "跑命令", "bash": "跑命令", "execute": "执行", "command": "跑命令", "pty": "跑命令",
            "read": "读文件", "read_file": "读文件", "view": "看文件", "cat": "读文件", "open": "打开文件",
            "task": "派任务", "todowrite": "记待办", "todo": "记待办", "plan": "做计划", "skill": "用技能",
            "edit": "改文件", "write": "写文件", "apply_patch": "改文件", "patch": "改文件",
            "multiedit": "改文件", "replace": "改文件", "edit_file": "改文件", "write_file": "写文件",
            "grep": "搜代码", "glob": "找文件", "list": "列目录", "ls": "列目录",
            "webfetch": "读网页", "websearch": "搜网页", "web_search": "搜网页", "search": "搜索",
            "find": "查找", "browser": "开浏览器", "browse": "开浏览器", "fetch": "抓网页",
            "question": "等你回答", "ask": "等你回答", "ask_user": "等你回答", "gear": "干活",
        ]
        return map[toolKey.lowercased()] ?? toolKey
    }

    private func bubbleActionLabel(_ icon: String) -> String {
        switch icon {
        case "terminal": return "跑命令"
        case "pencil": return "改文件"
        case "search": return "搜代码"
        case "doc": return "读文件"
        case "bang": return "问问题"
        default: return "干活"
        }
    }

    /// 第三行任务：只出现在干活中，按动作合并，图标 + 文字 + 数量
    private func bubbleItems(_ st: RuntimeState) -> [BubbleView.BuffItem] {
        guard st.mood == .working else { return [] }
        var counts: [String: Int] = [:]
        for task in st.tasks {
            counts[pixelIconKey(task.toolKey), default: 0] += 1
        }
        let priority = ["terminal", "pencil", "search", "doc", "bang", "gear"]
        var order = priority.filter { counts[$0] != nil }
        if order.isEmpty { order.append("gear") }
        var arr = order.prefix(3).map {
            BubbleView.BuffItem(icon: $0, label: bubbleActionLabel($0), stack: counts[$0] ?? 1, more: 0)
        }
        if order.count > 3 {
            arr.append(BubbleView.BuffItem(icon: "", label: "", stack: 0, more: order.count - 3))
        }
        return arr
    }

    private func bubbleStatusIcon(_ st: RuntimeState) -> String? {
        switch st.mood {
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
        case .waiting: return "等你确认…"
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
            var title = st.title
            if title.count > 14 { title = String(title.prefix(14)) + "…" }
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

    func playMoodClip(_ mood: Mood, def: SkinDef, force: Bool = false) {
        if dragging && !force { return }
        switch mood {
        case .idle:
            sleepStarted = false
            playClip(def.clips.idle, loop: true, onEnded: nil)
        case .success:
            playClip(def.clips.success ?? def.clips.idle, loop: false) { [weak self] in
                guard let self = self else { return }
                if self.currentMood == .success && !self.dragging { self.playClip(def.clips.idle, loop: true, onEnded: nil) }
            }
        case .error:
            playClip(def.clips.error ?? def.clips.idle, loop: false) { [weak self] in
                guard let self = self else { return }
                if self.currentMood == .error && !self.dragging { self.playClip(def.clips.idle, loop: true, onEnded: nil) }
            }
        default:
            let name = def.clips.clip(for: mood) ?? def.clips.idle
            let loop = (mood == .working || mood == .thinking || mood == .result || mood == .waiting || mood == .offline || mood == .connecting)
            playClip(name, loop: loop, onEnded: nil)
        }
    }

    func playClip(_ name: String?, loop: Bool, onEnded: (() -> Void)?) {
        if let cb = onPlayClip {
            cb(name, loop, onEnded)
        }
    }

    /// 双缓冲切换：每次新建一个全新的 AVPlayerLayer（保证 isReadyForDisplay 从 false 开始），
    /// 在隐藏状态下准备好首帧后再换上，旧画面保持到那一刻，避免切动画时闪。
    func presentPlayer(_ player: AVPlayer) {
        readyObservation?.invalidate()
        readyObservation = nil
        // 上一次还没显示出来的预备层直接清掉
        pendingLayer?.removeFromSuperlayer()
        pendingLayer = nil
        pendingReveal += 1
        let token = pendingReveal
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let newLayer = AVPlayerLayer(player: player)
        newLayer.frame = stageView.bounds
        newLayer.backgroundColor = NSColor.clear.cgColor
        newLayer.videoGravity = .resizeAspect
        newLayer.isOpaque = false
        newLayer.opacity = 0
        stageView.layer?.addSublayer(newLayer)
        pendingLayer = newLayer
        CATransaction.commit()
        var revealed = false
        let reveal: () -> Void = { [weak self, weak newLayer] in
            guard let self = self, self.pendingReveal == token, !revealed, let newLayer = newLayer else { return }
            revealed = true
            self.readyObservation?.invalidate()
            self.readyObservation = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            newLayer.removeAllAnimations()
            newLayer.opacity = 1
            CATransaction.commit()
            // 新层叠在旧层上方显示后，再延迟几帧移除旧层：
            // 相当于 fish-pet 的单画布保留旧帧直到新帧画上去，中间不会出现空白帧
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self, weak newLayer] in
                guard let self = self, let newLayer = newLayer else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                if self.pendingLayer === newLayer {
                    self.currentLayer?.removeAllAnimations()
                    self.currentLayer?.removeFromSuperlayer()
                    self.currentLayer = newLayer
                    self.pendingLayer = nil
                } else if self.currentLayer !== newLayer {
                    // 这段时间里又切了更新的动作，这个旧预备层直接丢掉
                    newLayer.removeFromSuperlayer()
                }
                CATransaction.commit()
            }
        }
        readyObservation = newLayer.observe(\.isReadyForDisplay, options: [.new]) { layer, _ in
            if layer.isReadyForDisplay {
                DispatchQueue.main.async { reveal() }
            }
        }
        // 兜底：极少数情况下系统不回调 ready，稍后使用新层避免卡死
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            reveal()
        }
    }

    // ---------- 鼠标交互 ----------
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard isInHitArea(p) else { return }
        mouseStart = NSEvent.mouseLocation
        dragOrigin = window?.frame.origin ?? .zero
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window = window else { return }
        let cur = NSEvent.mouseLocation
        let dx = cur.x - mouseStart.x
        let dy = cur.y - mouseStart.y
        if !dragging && hypot(dx, dy) > 4 {
            dragging = true
            onDragStarted?()
        }
        if dragging {
            window.setFrameOrigin(NSPoint(x: dragOrigin.x + dx, y: dragOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if dragging {
            dragging = false
            onDragEnded?()
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        guard isInHitArea(p) else { return }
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

    override func rightMouseDown(with event: NSEvent) {
        // 右键不做任何事（菜单在顶部菜单栏）
    }
}

extension Notification.Name {
    static let petClicked = Notification.Name("petClicked")
}
