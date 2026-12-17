import Cocoa
import AVFoundation
import QuartzCore

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class BubbleView: NSView {
    var mainText: String = ""
    var subText: String = ""
    var mood: Mood = .connecting
    var visible: Bool = false

    override func draw(_ dirtyRect: NSRect) {
        guard visible else { return }
        let s = bounds.width / 322.0
        let pointerH = 6.0 * s
        let body = NSRect(x: 0, y: pointerH, width: bounds.width, height: bounds.height - pointerH)

        let path = NSBezierPath(roundedRect: body, xRadius: 14 * s, yRadius: 14 * s)
        let pointer = NSBezierPath()
        pointer.move(to: NSPoint(x: bounds.midX - 6 * s, y: pointerH + 0.5))
        pointer.line(to: NSPoint(x: bounds.midX, y: 0.5))
        pointer.line(to: NSPoint(x: bounds.midX + 6 * s, y: pointerH + 0.5))
        pointer.close()
        path.append(pointer)

        NSColor(calibratedRed: 20/255, green: 31/255, blue: 50/255, alpha: 0.92).setFill()
        path.fill()
        NSColor(calibratedWhite: 1, alpha: 0.12).setStroke()
        path.lineWidth = 1
        path.stroke()

        let mainColor: NSColor
        switch mood {
        case .working, .thinking, .result, .waiting:
            mainColor = NSColor(calibratedRed: 105/255, green: 200/255, blue: 255/255, alpha: 1)
        case .success:
            mainColor = NSColor(calibratedRed: 74/255, green: 222/255, blue: 128/255, alpha: 1)
        case .error, .offline:
            mainColor = NSColor(calibratedRed: 248/255, green: 113/255, blue: 113/255, alpha: 1)
        default:
            mainColor = NSColor(calibratedRed: 238/255, green: 244/255, blue: 255/255, alpha: 1)
        }

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let mainAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14 * s, weight: .semibold),
            .foregroundColor: mainColor,
            .paragraphStyle: style,
        ]
        let mainRect = NSRect(x: 10 * s, y: pointerH + 22 * s, width: bounds.width - 20 * s, height: 20 * s)
        (mainText as NSString).draw(in: mainRect, withAttributes: mainAttrs)

        if !subText.isEmpty {
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11 * s, weight: .regular),
                .foregroundColor: NSColor(calibratedRed: 157/255, green: 176/255, blue: 203/255, alpha: 1),
                .paragraphStyle: style,
            ]
            let subRect = NSRect(x: 10 * s, y: pointerH + 7 * s, width: bounds.width - 20 * s, height: 15 * s)
            (subText as NSString).draw(in: subRect, withAttributes: subAttrs)
        }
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
    let playerLayer = AVPlayerLayer()
    var flashLayer: CAGradientLayer?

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
        playerLayer.backgroundColor = NSColor.clear.cgColor
        playerLayer.videoGravity = .resizeAspect
        playerLayer.isOpaque = false
        stageView.layer?.addSublayer(playerLayer)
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
        playerLayer.frame = stageView.bounds
        let bubbleW = min(322 * scale, w - 16 * scale)
        let bubbleH = 58 * scale
        let bubbleX = (w - bubbleW) / 2
        let bubbleY = stageRect.maxY + 2 * scale
        bubbleView.frame = NSRect(x: bubbleX, y: bubbleY, width: bubbleW, height: bubbleH)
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
            bubbleView.mainText = bubbleMainText(st)
            bubbleView.subText = bubbleSubText(st)
            bubbleView.mood = st.mood
            bubbleView.visible = true
            bubbleView.needsDisplay = true
            if bubbleView.alphaValue < 0.99 {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.22
                    bubbleView.animator().alphaValue = 1
                }
            }
        } else if bubbleView.alphaValue > 0.01 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                bubbleView.animator().alphaValue = 0
            }
        } else {
            bubbleView.visible = false
            bubbleView.needsDisplay = true
        }

        if !st.skinId.isEmpty && st.skinId != currentSkinId && st.skinId != switchingTo {
            switchSkin(to: st.skinId, mood: st.mood, manifest: manifest)
        } else if currentSkinId.isEmpty {
            currentSkinId = st.skinId.isEmpty ? "deepseek" : st.skinId
            if let def = manifest.skins[currentSkinId] {
                playMoodClip(st.mood, def: def, force: true)
            }
        } else if switchingTo == nil {
            if let def = manifest.skins[currentSkinId] {
                playMoodClip(st.mood, def: def, force: false)
            }
        }
    }

    private func bubbleMainText(_ st: RuntimeState) -> String {
        switch st.mood {
        case .working:
            if let tool = st.tool, !tool.isEmpty { return "干活中 · \(tool)" }
            return "干活中"
        case .thinking: return "思考中…"
        case .result: return "整理结果中…"
        case .waiting: return "等着你确认…"
        case .success: return "搞定啦！"
        case .error: return "呜…出错了"
        case .idle: return "在一边打盹"
        case .offline: return "联系不上 Mac mini"
        case .connecting: return "连接中…"
        }
    }

    private func bubbleSubText(_ st: RuntimeState) -> String {
        let elapsed = "已持续 " + fmtDuration((st.now - st.since) * 1000)
        switch st.mood {
        case .working, .thinking, .result, .waiting:
            let labels = st.activeModels.map { $0.modelLabel.isEmpty ? $0.label : $0.modelLabel }
            var head = ""
            if labels.count > 1 {
                head = "同时 " + labels.joined(separator: " + ")
            } else if st.count > 1 {
                head = "同时 \(st.count) 个会话"
            } else {
                head = st.title
            }
            return head.isEmpty ? elapsed : head + " · " + elapsed
        case .success:
            return st.title.isEmpty ? "刚刚完成" : st.title
        case .error:
            return st.title.isEmpty ? "看看会话里发生了什么" : st.title
        default:
            return ""
        }
    }

    private func fmtDuration(_ ms: Double) -> String {
        let s = max(0, Int(ms / 1000))
        if s < 60 { return "\(s) 秒" }
        let m = s / 60
        if m < 60 { return "\(m) 分钟" }
        return "\(m / 60) 小时 \(m % 60) 分钟"
    }

    private func switchSkin(to skinId: String, mood: Mood, manifest: SkinManifest) {
        switchingTo = skinId
        switchSequence += 1
        let seq = switchSequence
        // 淡出 + 缩小
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            stageView.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self = self, self.switchSequence == seq else { return }
            self.currentSkinId = skinId
            self.switchingTo = nil
            self.sleepStarted = false
            guard let def = manifest.skins[skinId] else { return }
            self.playMoodClip(mood, def: def, force: true)
            // 弹入动画
            self.stageView.alphaValue = 1
            let anim = CAKeyframeAnimation(keyPath: "transform.scale")
            anim.values = [0.72, 1.08, 1.0]
            anim.keyTimes = [0.0, 0.55, 1.0]
            anim.duration = 0.42
            anim.timingFunctions = [
                CAMediaTimingFunction(name: .easeOut),
                CAMediaTimingFunction(name: .easeInEaseOut),
            ]
            self.stageView.layer?.add(anim, forKey: "skinPop")
            self.flashAnimation()
        })
    }

    private func flashAnimation() {
        if flashLayer == nil {
            let l = CAGradientLayer()
            l.type = .radial
            l.colors = [
                NSColor(calibratedRed: 150/255, green: 215/255, blue: 255/255, alpha: 0.55).cgColor,
                NSColor(calibratedRed: 150/255, green: 215/255, blue: 255/255, alpha: 0.0).cgColor,
            ]
            l.startPoint = CGPoint(x: 0.5, y: 0.5)
            l.endPoint = CGPoint(x: 1.0, y: 1.0)
            l.opacity = 0
            stageView.layer?.addSublayer(l)
            flashLayer = l
        }
        guard let l = flashLayer else { return }
        l.frame = stageView.bounds.insetBy(dx: stageView.bounds.width * 0.15, dy: stageView.bounds.height * 0.08)
        l.removeAllAnimations()
        let anim = CABasicAnimation(keyPath: "opacity")
        anim.fromValue = 0
        anim.toValue = 1
        anim.duration = 0.2
        anim.autoreverses = true
        anim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        l.add(anim, forKey: "flash")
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
