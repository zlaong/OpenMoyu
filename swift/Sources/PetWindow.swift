import Cocoa
import AVFoundation
import QuartzCore

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
final class PetView: NSView {
    var onOpenSettings: (() -> Void)?
    var onOpenOpenCode: (() -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onDragStarted: (() -> Void)?
    var onDragEnded: (() -> Void)?
    var onPlayClip: ((String?, Bool, (() -> Void)?) -> Void)?

    let speechBubble = SpeechBubbleView()
    let plateView = FootStatusPlateView()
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
    private var lastGlowKey: String = ""
    private var lastSpeechId: Int = 0
    private var lastSpeechOpacity: CGFloat = -1
    private var speechHideWork: DispatchWorkItem?
    private let confetti = ConfettiEmitter()
    private var plateHiddenBySpeech = false
    private var speechFadingOut = false
    private var hudAnimToken = 0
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

        plateView.wantsLayer = true
        addSubview(plateView)

        speechBubble.wantsLayer = true
        speechBubble.alphaValue = 0
        addSubview(speechBubble)

    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeScreenNotification, object: nil)
        if let win = window {
            NotificationCenter.default.addObserver(self, selector: #selector(windowScreenChanged(_:)), name: NSWindow.didChangeScreenNotification, object: win)
        }
        syncVideoLayout()
    }

    @objc private func windowScreenChanged(_ note: Notification) {
        syncVideoLayout()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        syncVideoLayout()
    }

    private func syncVideoLayout() {
        if window != nil {
            videoPlayer.attach(to: self)
        } else {
            videoPlayer.detach()
        }
        guard stageView.bounds.width > 0, stageView.bounds.height > 0 else { return }
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        videoPlayer.updateContainerLayout(bounds: stageView.bounds, scale: backing * 1.2)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    static let baseSize = NSSize(width: 416, height: 372)

    func applyLayout(scale: CGFloat) {
        self.scale = scale
        let w = Self.baseSize.width * scale
        let h = Self.baseSize.height * scale
        frame = NSRect(x: 0, y: 0, width: w, height: h)
        let stageRect = NSRect(x: 36 * scale, y: 40 * scale, width: 344 * scale, height: 194 * scale)
        stageView.frame = stageRect
        characterHost.bounds = stageView.bounds
        characterHost.position = CGPoint(x: stageView.bounds.midX, y: 0)
        syncVideoLayout()
        speechBubble.uiScale = scale
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        plateView.apply(mood: currentMood, scale: scale, backing: backing, items: plateView.items)
        layoutPlate(animated: false)
        layoutSpeechBubble()
    }

    /// 头顶插槽锚点：两种气泡的尾巴尖都落在这里，切换时位置不跳
    private var hudAnchorY: CGFloat {
        stageView.frame.minY + stageView.frame.height * 1.2 - 12 * scale
    }

    /// 状态胶囊：宽度随内容自适应，水平居中，移到角色头顶（与台词气泡同一个插槽）
    private func layoutPlate(animated: Bool = true) {
        let s = scale
        let w = plateView.measuredWidth(scale: s)
        let h = FootStatusPlateView.totalHeight * s
        let target = NSRect(x: (bounds.width - w) / 2, y: hudAnchorY, width: w, height: h)
        plateView.setTargetFrame(target, animated: animated)
        plateView.layoutSubtreeIfNeeded()
    }

    /// 台词气泡：宽度随文字自适应（96~280px），底部小尾巴落在同一个头顶插槽
    private func layoutSpeechBubble() {
        let s = scale
        let size = speechBubble.frameSize(scale: s)
        let newFrame = NSRect(x: (bounds.width - size.width) / 2, y: hudAnchorY, width: size.width, height: size.height)
        if speechBubble.frame != newFrame {
            speechBubble.frame = newFrame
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
        let pf = plateView.frame
        if pf.width > 1, plateView.alphaValue > 0.05 {
            rects.append(pf.insetBy(dx: -2 * s, dy: -2 * s))
        }
        if speechBubble.alphaValue > 0.05 {
            let f = speechBubble.frame
            let margin = SpeechBubbleView.marginX * s
            rects.append(NSRect(x: f.minX + margin, y: f.minY, width: f.width - margin * 2, height: f.height - 3 * s))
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
        case "gpt": rgb = (0.72, 0.84, 1.0)
        case "gemini": rgb = (0.74, 0.60, 1.0)
        default: rgb = (0.48, 0.72, 1.0)
        }
        let color = NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        videoPlayer.setGlow(color: color, radius: CGFloat(radius), opacity: Float(intensity))
    }

    func apply(state st: RuntimeState, manifest: SkinManifest) {
        let moodChanged = st.mood != currentMood
        currentMood = st.mood
        applyGlow(skinId: st.skinId, intensity: st.glowEnabled ? st.glowIntensity : 0, radius: st.glowRadius)
        videoPlayer.setSimpleShadow(st.simpleShadow)
        videoPlayer.setLowFrameRate(st.lowFrameRate)
        if abs(CGFloat(st.scale) - scale) > 0.001 {
            applyLayout(scale: CGFloat(st.scale))
            window?.setContentSize(NSSize(width: 416 * CGFloat(st.scale), height: 340 * CGFloat(st.scale)))
        }
        // 脚底状态牌：只显示状态词 + 小图标
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let prevMood = plateView.currentMood
        let prevItems = plateView.items
        let newItems = plateItems(st)
        plateView.apply(mood: st.mood, scale: scale, backing: backing, items: newItems)
        layoutPlate(animated: prevMood != st.mood || prevItems != newItems)
        if prevMood != st.mood, st.mood == .success, let host = layer {
            // 彩屑挂在整只桌宠的图层上：无论当前显示的是气泡还是胶囊，都能正常看到
            confetti.play(host: host, rect: plateView.frame, scale: scale)
        }

        // 头顶台词气泡：只有来了新的一句才弹出
        let opacity = CGFloat(st.bubbleOpacity)
        if abs(opacity - lastSpeechOpacity) > 0.001 {
            lastSpeechOpacity = opacity
            speechBubble.bubbleOpacity = opacity
            speechBubble.needsDisplay = true
            // 状态胶囊与台词气泡共用同一透明度设置，且都只透纸面不透字
            plateView.bubbleOpacity = opacity
            plateView.needsDisplay = true
        }
        if let line = st.speech, line.id != lastSpeechId {
            lastSpeechId = line.id
            showSpeech(line)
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

    // MARK: - 头顶双气泡（台词气泡 / 状态胶囊 同插槽丝滑切换）

    /// 以底边中心为锚点做缩放 + 位移：气泡尾巴尖始终钉在头顶插槽，不上下漂
    private func bottomAnchoredTransform(scale k: CGFloat, height h: CGFloat, dy: CGFloat = 0) -> CATransform3D {
        var t = CATransform3DIdentity
        t.m11 = k
        t.m22 = k
        t.m42 = dy - (1 - k) * h / 2
        return t
    }

    private func animateHUDIn(_ view: NSView, replacing: Bool) {
        guard let l = view.layer else { return }
        l.removeAnimation(forKey: "hudPop")
        l.removeAnimation(forKey: "hudIn")
        l.removeAnimation(forKey: "hudOut")
        l.removeAnimation(forKey: "hudFadeOut")
        let h = view.bounds.height
        view.alphaValue = 1
        if replacing {
            // 同一位置换一句新台词：轻 Q 弹 + 轻微淡入，不闪屏
            let pop = CAKeyframeAnimation(keyPath: "transform")
            pop.values = [
                NSValue(caTransform3D: bottomAnchoredTransform(scale: 0.97, height: h)),
                NSValue(caTransform3D: bottomAnchoredTransform(scale: 1.015, height: h)),
                NSValue(caTransform3D: CATransform3DIdentity)
            ]
            pop.keyTimes = [0, 0.55, 1]
            pop.duration = 0.26
            pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
            l.add(pop, forKey: "hudPop")
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.6
            fade.toValue = 1.0
            fade.duration = 0.22
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            l.add(fade, forKey: "hudIn")
            return
        }
        let pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = [
            NSValue(caTransform3D: bottomAnchoredTransform(scale: 0.86, height: h, dy: -2)),
            NSValue(caTransform3D: bottomAnchoredTransform(scale: 1.035, height: h)),
            NSValue(caTransform3D: bottomAnchoredTransform(scale: 0.995, height: h)),
            NSValue(caTransform3D: CATransform3DIdentity)
        ]
        pop.keyTimes = [0, 0.58, 0.82, 1]
        pop.duration = 0.34
        pop.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeOut)
        ]
        l.add(pop, forKey: "hudPop")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.18
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        l.add(fade, forKey: "hudIn")
    }

    private func hidePlateForSpeech(token: Int) {
        guard !plateHiddenBySpeech || plateView.alphaValue > 0.01 else { return }
        plateHiddenBySpeech = true
        guard let l = plateView.layer else { plateView.alphaValue = 0; return }
        l.removeAnimation(forKey: "hudPop")
        l.removeAnimation(forKey: "hudIn")
        l.removeAnimation(forKey: "hudOut")
        l.removeAnimation(forKey: "hudFadeOut")
        l.removeAnimation(forKey: "bump")
        l.removeAnimation(forKey: "shake")
        let h = plateView.bounds.height
        let out = CAKeyframeAnimation(keyPath: "transform")
        out.values = [
            NSValue(caTransform3D: CATransform3DIdentity),
            NSValue(caTransform3D: bottomAnchoredTransform(scale: 0.92, height: h, dy: -3))
        ]
        out.duration = 0.16
        out.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        out.fillMode = .forwards
        out.isRemovedOnCompletion = false
        l.add(out, forKey: "hudOut")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = l.presentation()?.opacity ?? plateView.alphaValue
        fade.toValue = 0.0
        fade.duration = 0.16
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        l.add(fade, forKey: "hudFadeOut")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) { [weak self, weak l] in
            guard let self, self.hudAnimToken == token, let l else { return }
            l.removeAnimation(forKey: "hudOut")
            l.removeAnimation(forKey: "hudFadeOut")
            self.plateView.alphaValue = 0
        }
    }

    private func showPlateAnimated() {
        plateHiddenBySpeech = false
        let h = plateView.bounds.height
        plateView.alphaValue = 1
        guard let l = plateView.layer else { return }
        l.removeAnimation(forKey: "hudOut")
        l.removeAnimation(forKey: "hudFadeOut")
        l.removeAnimation(forKey: "hudPop")
        l.removeAnimation(forKey: "hudIn")
        let pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = [
            NSValue(caTransform3D: bottomAnchoredTransform(scale: 0.86, height: h, dy: -2)),
            NSValue(caTransform3D: bottomAnchoredTransform(scale: 1.035, height: h)),
            NSValue(caTransform3D: bottomAnchoredTransform(scale: 0.995, height: h)),
            NSValue(caTransform3D: CATransform3DIdentity)
        ]
        pop.keyTimes = [0, 0.58, 0.82, 1]
        pop.duration = 0.32
        pop.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeOut)
        ]
        l.add(pop, forKey: "hudPop")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.16
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        l.add(fade, forKey: "hudIn")
    }

    private func showSpeech(_ line: SpeechLine) {
        speechHideWork?.cancel()
        let replacing = speechBubble.visible && speechBubble.alphaValue > 0.05 && !speechFadingOut
        speechFadingOut = false
        hudAnimToken += 1
        let token = hudAnimToken
        speechBubble.line = line.text
        speechBubble.emotion = line.emotion
        speechBubble.visible = true
        layoutSpeechBubble()
        speechBubble.startTypewriter()
        speechBubble.needsDisplay = true
        if !replacing {
            hidePlateForSpeech(token: token)
        }
        animateHUDIn(speechBubble, replacing: replacing)
        let work = DispatchWorkItem { [weak self] in
            self?.hideSpeechBubble()
        }
        speechHideWork = work
        // 停留时长按字数自适应：短句也至少停 6.5 秒，最长 10 秒，留够看清的时间
        let visibleSeconds = min(10.0, max(6.5, 4.0 + 0.22 * Double(line.text.count)))
        DispatchQueue.main.asyncAfter(deadline: .now() + visibleSeconds, execute: work)
    }

    private func hideSpeechBubble() {
        speechHideWork = nil
        guard speechBubble.visible, speechBubble.alphaValue > 0.01 else {
            speechFadingOut = false
            if plateHiddenBySpeech { showPlateAnimated() }
            return
        }
        speechFadingOut = true
        speechBubble.stopTypewriter()
        hudAnimToken += 1
        let token = hudAnimToken
        guard let l = speechBubble.layer else {
            speechBubble.alphaValue = 0
            speechBubble.visible = false
            showPlateAnimated()
            return
        }
        l.removeAnimation(forKey: "hudPop")
        l.removeAnimation(forKey: "hudIn")
        l.removeAnimation(forKey: "hudOut")
        l.removeAnimation(forKey: "hudFadeOut")
        let h = speechBubble.bounds.height
        let out = CAKeyframeAnimation(keyPath: "transform")
        out.values = [
            NSValue(caTransform3D: CATransform3DIdentity),
            NSValue(caTransform3D: bottomAnchoredTransform(scale: 0.92, height: h, dy: -3))
        ]
        out.duration = 0.18
        out.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        out.fillMode = .forwards
        out.isRemovedOnCompletion = false
        l.add(out, forKey: "hudOut")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.0
        fade.duration = 0.18
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        l.add(fade, forKey: "hudFadeOut")
        // 胶囊在台词气泡淡出后半程就冒出来，两边略微重叠，观感更连贯不空档
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) { [weak self] in
            guard let self, self.hudAnimToken == token, self.speechFadingOut else { return }
            if self.plateHiddenBySpeech { self.showPlateAnimated() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.19) { [weak self, weak l] in
            guard let self, self.hudAnimToken == token, let l else { return }
            l.removeAnimation(forKey: "hudOut")
            l.removeAnimation(forKey: "hudFadeOut")
            self.speechBubble.alphaValue = 0
            self.speechBubble.visible = false
            self.speechFadingOut = false
            self.speechBubble.needsDisplay = true
            if self.plateHiddenBySpeech { self.showPlateAnimated() }
        }
    }

    // MARK: - 脚底子任务（照搬旧版头顶第一行逻辑：同类合并 ×N、最多 3 类、超出折叠 +N；不显示会话与时长）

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

    /// 干活中时脚底状态牌里的子任务列表（没有子任务时返回空 → 状态牌退回「扳手 + 干活中」）
    private func plateItems(_ st: RuntimeState) -> [PlateItem] {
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
        var arr = order.prefix(3).map { key -> PlateItem in
            let cat = cats[key] ?? toolCategory(key)
            return PlateItem(icon: cat.icon, label: cat.label, stack: counts[key] ?? 1, more: 0)
        }
        if order.count > 3 {
            arr.append(PlateItem(icon: "", label: "", stack: 0, more: order.count - 3))
        }
        return arr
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

    func playVideo(url: URL, alphaURL: URL?, loop: Bool, crop: CGRect?, combined: Bool = false, onEnded: @escaping () -> Void) {
        videoPlayer.play(url: url, alphaURL: alphaURL, loop: loop,
                         crop: crop ?? CGRect(x: 0, y: 0, width: 1, height: 1), combined: combined, onEnded: onEnded)
    }

    func pauseVideo() {
        stopRotationTimer()
        videoPlayer.pause()
    }

    func resumeVideo() {
        videoPlayer.resume()
    }

    func stopVideo() {
        stopRotationTimer()
        videoPlayer.stop()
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
        onRightClick?(event)
    }
}

extension Notification.Name {
    static let petClicked = Notification.Name("petClicked")
}
