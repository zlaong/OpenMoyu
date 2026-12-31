import SwiftUI
import AppKit

final class MenuPanelWindow: NSPanel {
    var onResign: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func resignKey() {
        super.resignKey()
        DispatchQueue.main.async { [weak self] in self?.onResign?() }
    }
}

// MARK: - 配色

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255
        let g = Double((value >> 8) & 0xFF) / 255
        let b = Double(value & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

private enum AC {
    static let brown = Color(hex: "#6b5140")
    static let brown2 = Color(hex: "#8f7560")
    static let brown3 = Color(hex: "#b09982")
    static let green = Color(hex: "#5fbf9c")
    static let greenDark = Color(hex: "#3d9c7e")
    static let leaf = Color(hex: "#7ac97f")
    static let pinkWarm = Color(hex: "#d5f2e4")
}

private struct SkinPalette {
    let bg: Color
    let grad: LinearGradient
    let label: String
}

private func skinPalette(_ id: String) -> SkinPalette {
    switch id {
    case "claude":
        return SkinPalette(bg: Color(hex: "#fff0e4"), grad: LinearGradient(colors: [Color(hex: "#ffc4a1"), Color(hex: "#ffa47c")], startPoint: .top, endPoint: .bottom), label: "花花娘")
    case "gpt":
        return SkinPalette(bg: Color(hex: "#e2faf2"), grad: LinearGradient(colors: [Color(hex: "#9be6cc"), Color(hex: "#6fd0b0")], startPoint: .top, endPoint: .bottom), label: "白龙娘")
    case "gemini":
        return SkinPalette(bg: Color(hex: "#f0eaff"), grad: LinearGradient(colors: [Color(hex: "#d6c5f7"), Color(hex: "#b39fe8")], startPoint: .top, endPoint: .bottom), label: "猫娘")
    default:
        return SkinPalette(bg: Color(hex: "#e3f6fd"), grad: LinearGradient(colors: [Color(hex: "#a5e1f5"), Color(hex: "#7ac7e0")], startPoint: .top, endPoint: .bottom), label: "大肥鱼")
    }
}

// MARK: - 工具视图

struct DashedDivider: View {
    var color: Color = Color(hex: "#c6dfc6")
    var body: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0.75))
                path.addLine(to: CGPoint(x: geo.size.width, y: 0.75))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
        }
        .frame(height: 1.5)
    }
}

private struct DottedBackground: View {
    var body: some View {
        Canvas { context, size in
            let dot = Path(ellipseIn: CGRect(x: 0, y: 0, width: 1.5, height: 1.5))
            for y in stride(from: 7.0, through: size.height, by: 14.0) {
                for x in stride(from: 7.0, through: size.width, by: 14.0) {
                    context.fill(dot.offsetBy(dx: x, dy: y), with: .color(Color(hex: "#aa9678").opacity(0.13)))
                }
            }
        }
    }
}

private struct BubbleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private func fmtDur(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
    return String(format: "%d:%02d", m, s)
}

private func fmtWait(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    if total < 60 { return "\(total) 秒" }
    return "\(total / 60) 分 \(total % 60) 秒"
}

private func fmtRelative(_ at: Double) -> String {
    let s = max(0, Int(Date().timeIntervalSinceReferenceDate - at))
    if s < 45 { return "刚刚" }
    let m = s / 60
    if m < 60 { return "\(max(1, m)) 分钟前" }
    return "\(m / 60) 小时前"
}

private func clipText(_ value: String, _ maxLen: Int) -> String {
    let t = value.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    return t.count > maxLen ? String(t.prefix(maxLen)) + "…" : t
}

private struct RunningTimeText: View {
    let since: Double
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            Text(fmtDur(ctx.date.timeIntervalSinceReferenceDate - since))
                .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                .foregroundColor(AC.brown2)
        }
    }
}

private struct WaitTimeText: View {
    let since: Double
    var color: Color
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            Text("等了 \(fmtWait(ctx.date.timeIntervalSinceReferenceDate - since))")
                .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                .foregroundColor(color)
        }
    }
}

private struct RelativeTimeText: View {
    let at: Double
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { ctx in
            Text(fmtRelative(at))
        }
    }
}

private struct StepVisual {
    let emoji: String
    let tint: Color
}

private func stepVisual(_ step: SessionStepInfo) -> StepVisual {
    let key = "\(step.name) \(step.label)".lowercased()
    if key.contains("thinking") || key.contains("思考") || key.contains("规划") {
        return StepVisual(emoji: "💭", tint: Color(hex: "#efe6ff"))
    }
    if key.contains("result") || key.contains("整理") {
        return StepVisual(emoji: "✨", tint: Color(hex: "#e3fff0"))
    }
    if key.contains("await") || key.contains("等你") || key.contains("提问") {
        return StepVisual(emoji: "💌", tint: Color(hex: "#fff2c9"))
    }
    if key.contains("working") || key.contains("干活") {
        return StepVisual(emoji: "🌟", tint: Color(hex: "#fff2c9"))
    }
    if ["shell", "bash", "terminal", "command", "pty", "execute", "跑命令", "跑代码", "执行"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "💻", tint: Color(hex: "#dff4ff"))
    }
    if ["edit", "write", "apply_patch", "patch", "multiedit", "replace", "edit_file", "write_file", "改文件", "写文件"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "✏️", tint: Color(hex: "#ffe3f1"))
    }
    if ["read", "read_file", "view", "cat", "open", "读文件", "看文件", "打开文件"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "📖", tint: Color(hex: "#ebe7ff"))
    }
    if ["grep", "glob", "list", "ls", "find", "search", "搜代码", "找文件", "列目录", "查资料"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "🔍", tint: Color(hex: "#defff4"))
    }
    if ["browser", "browse", "浏览器"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "🌐", tint: Color(hex: "#e3f6fd"))
    }
    if ["task", "subagent", "派任务"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "📮", tint: Color(hex: "#eef3ff"))
    }
    if ["skill", "技能"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "🪄", tint: Color(hex: "#f2e9ff"))
    }
    if ["todowrite", "todo", "plan", "待办", "计划"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "📋", tint: Color(hex: "#e9f1ff"))
    }
    if ["question", "ask", "问问题", "回答"].contains(where: { key.contains($0) }) {
        return StepVisual(emoji: "💌", tint: Color(hex: "#fff2c9"))
    }
    return StepVisual(emoji: "✨", tint: Color(hex: "#fff2c9"))
}

private func statusPalette(_ status: String) -> (fg: Color, bg: Color) {
    switch status {
    case "working": return (Color(hex: "#2c7fa3"), Color(hex: "#e0f4fc"))
    case "thinking": return (Color(hex: "#7459b4"), Color(hex: "#ede7fa"))
    case "result": return (Color(hex: "#2c8f6e"), Color(hex: "#ddf5ec"))
    case "waiting": return (Color(hex: "#96700f"), Color(hex: "#fff0c2"))
    default: return (AC.brown2, Color(hex: "#f3ece0"))
    }
}

private struct SummaryInfo {
    let tone: String
    let pill: String
    let quote: String
    var fg: Color {
        switch tone {
        case "waiting": return Color(hex: "#8a6410")
        case "success": return Color(hex: "#2f8a5b")
        case "error", "offline": return Color(hex: "#b24f3b")
        case "idle": return Color(hex: "#7d6d58")
        default: return Color(hex: "#2c7fa3")
        }
    }
    var bg: Color {
        switch tone {
        case "waiting": return Color(hex: "#ffe9a8")
        case "success": return Color(hex: "#d7f2dd")
        case "error", "offline": return Color(hex: "#ffe0d6")
        case "idle": return Color(hex: "#efe8db")
        default: return Color(hex: "#d8f0fb")
        }
    }
    var border: Color {
        switch tone {
        case "waiting": return Color(hex: "#f6d27a")
        case "success": return Color(hex: "#a9e0b8")
        case "error", "offline": return Color(hex: "#f5b5a3")
        case "idle": return Color(hex: "#dccfbb")
        default: return Color(hex: "#b3e2f5")
        }
    }
}

// MARK: - 面板

struct MenuPanelView: View {
    @ObservedObject var app: PetController

    @State private var bodyContentHeight: CGFloat = 0
    @State private var textDrafts: [String: String] = [:]
    @State private var multiDrafts: [String: Set<String>] = [:]
    @State private var pendingKeys: Set<String> = []
    @State private var toastText: String = ""
    @State private var toastVisible: Bool = false
    @State private var toastToken = UUID()

    private var st: RuntimeState? { app.lastState }

    var body: some View {
        panelContent
            .frame(width: 380)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "#fffef8"), Color(hex: "#fbf4e4")], startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color(hex: "#3c2c1c").opacity(0.30), radius: 22, x: 0, y: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color(hex: "#b89b7a").opacity(0.42), lineWidth: 1)
            )
            .overlay(alignment: .bottom) {
                if toastVisible {
                    Text("🍃 " + toastText)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(AC.brown)
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color(hex: "#fffdf6")))
                        .overlay(Capsule().strokeBorder(Color(hex: "#e8d9c0"), lineWidth: 2))
                        .shadow(color: Color(hex: "#5a4632").opacity(0.2), radius: 8, x: 0, y: 4)
                        .padding(.horizontal, 24)
                        .offset(y: -14)
                        .transition(.opacity)
                }
            }
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: PanelHeightKey.self, value: geo.size.height)
                }
            )
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 30)
            .frame(width: 420, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .preferredColorScheme(.light)
            .onPreferenceChange(PanelHeightKey.self) { height in
                app.updateMenuPanelHeight(height + 50)
            }
    }

    @ViewBuilder
    private var panelContent: some View {
        VStack(spacing: 0) {
            heroView
            bodySection
        }
    }

    private func summary() -> SummaryInfo {
        guard let s = st else {
            return SummaryInfo(tone: "working", pill: "连接中", quote: "正在连接 OpenCode…")
        }
        if s.mood == .offline {
            return SummaryInfo(tone: "offline", pill: "连接失败", quote: "呜…信号断啦，快看看 Mac mini")
        }
        if !s.waitingItems.isEmpty {
            let isQ = s.waitingItems.first?.kind == "question"
            return SummaryInfo(
                tone: "waiting",
                pill: "等你处理 \(s.waitingItems.count) 件",
                quote: isQ ? "有个小问题想问你～♡" : "主人，等你点个头嘛～♡"
            )
        }
        if !s.progressSessions.isEmpty {
            let n = s.progressSessions.count
            return SummaryInfo(
                tone: "working",
                pill: "\(n) 个对话进行中",
                quote: n > 1 ? "几只一起在忙，马上就好啦～" : "努力干活中，主人先摸会儿鱼～"
            )
        }
        if let notice = s.notice {
            return notice.kind == "success"
                ? SummaryInfo(tone: "success", pill: "刚刚完成", quote: "搞定啦！快夸夸我～✧")
                : SummaryInfo(tone: "error", pill: "刚刚出错", quote: "呜…出错了，帮我看看嘛")
        }
        if s.mood == .connecting {
            return SummaryInfo(tone: "working", pill: "连接中", quote: "正在连接 OpenCode…")
        }
        return SummaryInfo(tone: "idle", pill: "空闲", quote: "呼噜呼噜…在补觉")
    }

    // MARK: 头部

    private var heroView: some View {
        let heroSkin = st?.skinId ?? app.effectiveSkinId
        let palette = skinPalette(heroSkin)
        let label = app.skinTable[heroSkin]?.label ?? palette.label
        let sum = summary()
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 9) {
                portraitView(skin: heroSkin, palette: palette)
                    .scaleEffect(0.78, anchor: .center)
                    .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(label)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(AC.brown)
                            .lineLimit(1)
                        Text(sum.pill)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(sum.fg)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(sum.bg))
                            .overlay(Capsule().strokeBorder(sum.border, lineWidth: 1))
                    }
                    Text(sum.quote)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(AC.brown2)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    miniButton(systemName: "arrow.up.right", on: false, tint: Color(hex: "#3d8a63"), help: "打开 OpenCode") {
                        app.openOpenCode()
                    }
                    miniButton(systemName: "eye.fill", on: app.settingsSnapshot.petVisible, tint: Color(hex: "#9a8169"), help: app.settingsSnapshot.petVisible ? "隐藏桌面宠物" : "显示桌面宠物") {
                        app.togglePetVisibleAction()
                        showToast(app.settingsSnapshot.petVisible ? "已隐藏桌面宠物" : "已显示桌面宠物")
                    }
                    miniButton(systemName: "gearshape.fill", on: false, tint: Color(hex: "#9a8169"), help: "打开小监工工作台") {
                        app.openWorkbench(page: .today)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 11)
            .overlay(alignment: .bottom) { DashedDivider(color: Color(hex: "#dccfbf").opacity(0.55)) }
        }
    }

    private func portraitView(skin: String, palette: SkinPalette) -> some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Circle().fill(palette.bg)
                if let img = app.avatarImage(for: skin) {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 54, height: 54)
                        .scaleEffect(1.22, anchor: UnitPoint(x: 0.48, y: 0.72))
                        .frame(width: 54, height: 54)
                        .clipped()
                }
            }
            .frame(width: 54, height: 54)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
            .overlay(Circle().strokeBorder(Color(hex: "#a9dcb0"), lineWidth: 2).padding(-2.5))
            .shadow(color: Color(hex: "#5a825a").opacity(0.25), radius: 4, x: 0, y: 3)

            ZStack {
                Circle().fill(Color(hex: "#7ac97f")).frame(width: 20, height: 20)
                Circle().strokeBorder(Color.white, lineWidth: 2).frame(width: 20, height: 20)
                Image(systemName: "leaf.fill").font(.system(size: 11.5, weight: .bold)).foregroundColor(.white)
            }
            .offset(x: 2, y: 2)
        }
        .frame(width: 54, height: 54)
    }

    private func statusPill(_ sum: SummaryInfo) -> some View {
        HStack(spacing: 5) {
            Circle().fill(sum.fg).frame(width: 6, height: 6)
            Text(sum.pill).font(.system(size: 11.5, weight: .bold)).lineLimit(1)
        }
        .foregroundColor(sum.fg)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(sum.bg))
        .overlay(Capsule().strokeBorder(sum.border, lineWidth: 1.5))
    }

    private func miniButton(systemName: String, on: Bool, tint: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(on ? .white : tint)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(on
                              ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#84dab9"), Color(hex: "#56be9f")], startPoint: .top, endPoint: .bottom))
                              : AnyShapeStyle(Color(hex: "#fffdf6").opacity(0.82)))
                        .shadow(color: on ? Color(hex: "#3a9577") : Color(hex: "#e2d4bc"), radius: 0, x: 0, y: 2)
                )
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                .overlay(Circle().strokeBorder(AC.brown2.opacity(on ? 0 : 0.12), lineWidth: 1).padding(-1))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: 主体滚动区

    private var maxBodyHeight: CGFloat {
        let screenH = NSScreen.main?.visibleFrame.height ?? 900
        return max(200, screenH - 196)
    }

    private var bodySection: some View {
        ScrollView(.vertical, showsIndicators: false) {
            bodyContent
                .padding(.horizontal, 11)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: BodyHeightKey.self, value: geo.size.height)
                    }
                )
        }
        .frame(height: min(max(bodyContentHeight, 1), maxBodyHeight))
        .background(Color.clear)
        .onPreferenceChange(BodyHeightKey.self) { h in
            if abs(h - bodyContentHeight) > 0.5 { bodyContentHeight = h }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 23, bottomTrailingRadius: 23, topTrailingRadius: 0))
    }

    @ViewBuilder
    private var bodyContent: some View {
        let waiting = st?.waitingItems ?? []
        let sessions = st?.progressSessions ?? []
        let notice = st?.notice
        let offline = st?.mood == .offline
        let heroSkin = st?.skinId ?? app.effectiveSkinId
        let heroLabel = app.skinTable[heroSkin]?.label ?? skinPalette(heroSkin).label
        VStack(alignment: .leading, spacing: 0) {
            if !waiting.isEmpty {
                sectionHeader("等你处理", count: waiting.count).padding(.bottom, 6)
                ForEach(waiting) { item in
                    if item.kind == "permission" {
                        permissionCard(item).padding(.bottom, 8)
                    } else {
                        questionCard(item).padding(.bottom, 8)
                    }
                }
            }
            if let n = notice {
                noticeCard(n).padding(.bottom, 9)
            }
            if offline {
                offlineCard
            } else if !sessions.isEmpty {
                sectionHeader("活跃对话", count: sessions.count).padding(.top, 3).padding(.bottom, 6)
                ForEach(sessions) { session in
                    SessionCardView(
                        app: app,
                        session: session,
                        pending: pendingKeys.contains("interrupt:\(session.id)"),
                        onOpen: { app.openOpenCode() },
                        onIdea: { app.openWorkbench(page: .sessions, sessionId: session.id) },
                        onInterrupt: { interruptSession(session) }
                    )
                    .padding(.bottom, 7)
                }
            } else if notice == nil && waiting.isEmpty {
                idleCard(heroSkin: heroSkin, heroLabel: heroLabel)
            } else if notice == nil {
                Text("没有其他进行中的对话")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(AC.brown3)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
            }
            VStack(spacing: 3) {
                Text("结果通知 15 分钟后收起，历史记录都在工作台")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(AC.brown2)
                Button {
                    app.openWorkbench(page: .reports)
                } label: {
                    Text("查看播报记录 →")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(Color(hex: "#4f8a5f"))
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 8)
            .overlay(alignment: .top) {
                DashedDivider(color: Color(hex: "#dccfbf").opacity(0.55))
            }
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 11.5, weight: .bold)).foregroundColor(AC.brown2)
            Text("\(count)")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(AC.brown2)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color(hex: "#efe7d8")))
            Spacer(minLength: 0)
        }
    }

    private func waitBadge(_ text: String, question: Bool) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .heavy))
            .foregroundColor(question ? Color(hex: "#31729c") : Color(hex: "#8a6410"))
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white))
            .overlay(Capsule().strokeBorder(question ? Color(hex: "#a9d8ec") : Color(hex: "#f4d27f"), lineWidth: 2))
            .shadow(color: Color(hex: question ? "#5aa0c8" : "#c8a050").opacity(0.22), radius: 0, x: 0, y: 2)
    }

    private func permissionCard(_ w: PendingWaitItem) -> some View {
        let pending = pendingKeys.contains(w.id)
        let first = w.resources.first ?? ""
        return VStack(alignment: .leading, spacing: 0) {
            Text("等你确认 · \(w.actionLabel.isEmpty ? "操作" : w.actionLabel)")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(AC.brown)
            if !first.isEmpty {
                Text(first)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(Color(hex: "#7a5b1c"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.78)))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: "#f0d48a").opacity(0.8), lineWidth: 1))
                    .padding(.top, 5)
            }
            HStack(spacing: 4) {
                Text("来自「\(w.sessionTitle)」·")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(AC.brown2)
                    .lineLimit(1)
                WaitTimeText(since: w.at, color: AC.brown2)
                    .fontWeight(.semibold)
                Spacer(minLength: 0)
            }
            .padding(.top, 5)
            HStack(spacing: 5) {
                waitButton("拒绝", style: .deny, disabled: pending) { replyPermission(w, decision: "reject") }
                waitButton("总是允许", style: .soft, disabled: pending) { replyPermission(w, decision: "always") }
                waitButton("允许 ♡", style: .allow, disabled: pending) { replyPermission(w, decision: "once") }
            }
            .padding(.top, 8)
            Button {
                app.openWorkbench(page: .sessions, sessionId: w.sessionId)
            } label: {
                Text("查看上下文 →")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(Color(hex: "#4f8a5f"))
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "#fff3cf"))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(hex: "#eccf83"), lineWidth: 1))
        )
    }

    private func cardBackground(colors: [Color], outline: Color, shadow: Color) -> some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .shadow(color: shadow.opacity(0.24), radius: 0, x: 0, y: 5)
            .shadow(color: shadow.opacity(0.14), radius: 10, x: 0, y: 8)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white, lineWidth: 2.5))
            .overlay(RoundedRectangle(cornerRadius: 21.5, style: .continuous).strokeBorder(outline, lineWidth: 2).padding(-2))
    }

    private enum WaitButtonStyleKind { case soft, allow, deny }

    private func waitButton(_ title: String, style: WaitButtonStyleKind, disabled: Bool, action: @escaping () -> Void) -> some View {
        let fg: Color
        let bg: Color
        let border: Color
        switch style {
        case .allow:
            fg = Color(hex: "#3d7350"); bg = Color(hex: "#e9f4e6"); border = Color(hex: "#9ecfa6")
        case .deny:
            fg = AC.brown2; bg = Color(hex: "#fffdf7"); border = Color(hex: "#d9ccb8")
        case .soft:
            fg = AC.brown; bg = Color(hex: "#fffdf7"); border = Color(hex: "#d9ccb8")
        }
        return Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(fg)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(bg))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }

    private func questionCard(_ w: PendingWaitItem) -> some View {
        let pending = pendingKeys.contains(w.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("等你回答 · 提问")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(AC.brown)
                Spacer(minLength: 4)
                WaitTimeText(since: w.at, color: AC.brown2)
            }
            Text(w.title.isEmpty ? "回答提问" : w.title)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundColor(AC.brown)
                .lineLimit(2)
                .padding(.top, 6)
            if w.fields.isEmpty {
                plainTextField(itemId: w.id, fieldKey: "answer", placeholder: "输入你的回答…")
                    .padding(.top, 9)
            } else {
                ForEach(w.fields) { field in
                    fieldView(w, field)
                }
            }
            HStack(spacing: 8) {
                waitButton("回答她 ♡", style: .allow, disabled: pending) { submitQuestion(w) }
            }
            .padding(.top, 11)
        }
        .padding(.horizontal, 10)
        .padding(.top, 9)
        .padding(.bottom, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "#e6f4fb"))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(hex: "#a9d9ec"), lineWidth: 1))
        )
    }

    private func draftKey(_ itemId: String, _ fieldKey: String, suffix: String = "") -> String {
        "\(itemId)::\(fieldKey)\(suffix)"
    }

    @ViewBuilder
    private func fieldView(_ w: PendingWaitItem, _ f: FormFieldItem) -> some View {
        if f.type == "external" {
            VStack(alignment: .leading, spacing: 4) {
                fieldLabel(f)
                Text("需要在 OpenCode 里打开链接填写：\(f.url)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(AC.brown2)
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: "#f7f1e4")))
            }
            .padding(.top, 9)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                fieldLabel(f)
                if !f.detail.isEmpty {
                    Text(f.detail)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(AC.brown2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if f.type == "boolean" {
                    optionsView(w, f, options: [
                        FormFieldOption(value: "true", label: "是", detail: ""),
                        FormFieldOption(value: "false", label: "否", detail: ""),
                    ], multi: false)
                } else if f.type == "multiselect" {
                    optionsView(w, f, options: f.options, multi: true)
                } else if f.type == "string" && !f.options.isEmpty {
                    optionsView(w, f, options: f.options, multi: false)
                    if f.custom {
                        plainTextField(itemId: w.id, fieldKey: f.key, placeholder: "或者直接输入你的回答…", custom: true)
                    }
                } else if f.type == "number" || f.type == "integer" {
                    plainTextField(itemId: w.id, fieldKey: f.key, placeholder: f.placeholder.isEmpty ? "输入数字…" : f.placeholder)
                } else {
                    plainTextField(itemId: w.id, fieldKey: f.key, placeholder: f.placeholder.isEmpty ? "输入你的回答…" : f.placeholder)
                }
            }
            .padding(.top, 9)
        }
    }

    private func fieldLabel(_ f: FormFieldItem) -> some View {
        Group {
            if !f.title.isEmpty && f.title != f.key {
                HStack(spacing: 2) {
                    Text(f.title).font(.system(size: 11.5, weight: .heavy)).foregroundColor(AC.brown)
                    if f.required { Text("*").font(.system(size: 11.5, weight: .heavy)).foregroundColor(Color(hex: "#e07a63")) }
                }
            }
        }
    }

    private func optionsView(_ w: PendingWaitItem, _ f: FormFieldItem, options: [FormFieldOption], multi: Bool) -> some View {
        let key = draftKey(w.id, f.key)
        return VStack(spacing: 6) {
            ForEach(options) { opt in
                let selected: Bool = multi
                    ? (multiDrafts[key] ?? []).contains(opt.value)
                    : (textDrafts[key] ?? "") == opt.value
                Button {
                    selectOption(w, f, opt, multi: multi)
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        ZStack {
                            Circle()
                                .strokeBorder(Color(hex: selected ? "#5fbf9c" : "#d8c9b4"), lineWidth: 2)
                                .frame(width: 15, height: 15)
                            if selected {
                                Circle().fill(Color(hex: "#5fbf9c")).frame(width: 15, height: 15)
                                Circle().fill(Color.white).frame(width: 5, height: 5)
                            }
                        }
                        .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(opt.label)
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(selected ? AC.brown : AC.brown2)
                                .multilineTextAlignment(.leading)
                            if !opt.detail.isEmpty {
                                Text(opt.detail)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(AC.brown2)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(selected ? Color(hex: "#f2fbf4") : Color.white.opacity(0.82))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(selected ? Color(hex: "#7ac97f") : Color.white, lineWidth: 2)
                    )
                    .shadow(color: Color(hex: selected ? "#7ac97f" : "#8f7560").opacity(0.18), radius: 0, x: 0, y: 2)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func plainTextField(itemId: String, fieldKey: String, placeholder: String, custom: Bool = false) -> some View {
        let key = draftKey(itemId, fieldKey, suffix: custom ? "::custom" : "")
        let baseKey = draftKey(itemId, fieldKey)
        return TextField(placeholder, text: Binding(
            get: { textDrafts[key] ?? "" },
            set: { val in
                textDrafts[key] = val
                if custom && !val.isEmpty {
                    textDrafts[baseKey] = ""
                }
            }
        ))
        .textFieldStyle(.plain)
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundColor(AC.brown)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(hex: "#fffdf8")))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color(hex: "#e6d8c3"), lineWidth: 2))
    }

    // MARK: 结果通知 / 空状态

    private func noticeCard(_ n: CompletionNoticeItem) -> some View {
        let ok = n.kind == "success"
        let title = ok ? "搞定啦 · \(n.sessionTitle)" : "出错了 · \(n.sessionTitle)"
        var subParts: [String] = []
        if !ok && !n.detail.isEmpty { subParts.append(n.detail) }
        if n.steps > 0 { subParts.append("跑了 \(n.steps) 步") }
        if n.durationMs > 0 { subParts.append("用时 \(fmtDur(n.durationMs / 1000))") }
        if subParts.isEmpty { subParts.append("已完成") }
        return HStack(spacing: 8) {
            Text(ok ? "✓" : "!")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 24, height: 24)
                .background(Circle().fill(ok ? Color(hex: "#5aa36d") : Color(hex: "#d16a50")))
            VStack(alignment: .leading, spacing: 2) {
                Text(ok ? "完成通知" : "出错通知")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(ok ? Color(hex: "#3d7350") : Color(hex: "#b24f3b"))
                Text(title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundColor(AC.brown)
                    .lineLimit(1)
                HStack(spacing: 0) {
                    Text(subParts.joined(separator: " · ") + " · ")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(AC.brown2)
                        .lineLimit(1)
                    RelativeTimeText(at: n.at)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(AC.brown2)
                }
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(action: { app.openOpenCode() }) {
                Text("查看 ›")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(Color(hex: "#3d7350"))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: "#e9f4e6")))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(hex: "#9ecfa6"), lineWidth: 1))
            }
            .buttonStyle(.plain)
            Button(action: { app.dismissNotice(n.id) }) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(AC.brown3)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(ok ? Color(hex: "#eef8ec") : Color(hex: "#fff1ec"))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(ok ? Color(hex: "#9ecfa6") : Color(hex: "#f2b7a4"), lineWidth: 1))
        )
    }

    private func idleCard(heroSkin: String, heroLabel: String) -> some View {
        let palette = skinPalette(heroSkin)
        return VStack(spacing: 0) {
            Text("小憩中")
                .font(.system(size: 11.5, weight: .heavy))
                .foregroundColor(Color(hex: "#3d8a63"))
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(hex: "#e3f5e6")))
                .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
            ZStack(alignment: .topTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).fill(palette.bg)
                    if let img = app.avatarImage(for: heroSkin) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .frame(width: 80, height: 80)
                            .scaleEffect(1.16, anchor: UnitPoint(x: 0.48, y: 0.78))
                            .frame(width: 80, height: 80)
                            .clipped()
                    }
                    VStack {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(LinearGradient(colors: [Color(hex: "#ffe08a"), Color(hex: "#ffd166")], startPoint: .leading, endPoint: .trailing))
                            .frame(width: 46, height: 12)
                            .rotationEffect(.degrees(2))
                            .padding(.top, -6)
                        Spacer(minLength: 0)
                    }
                }
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white, lineWidth: 4))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color(hex: "#cfe4cf"), lineWidth: 2).padding(-2))
                .rotationEffect(.degrees(-3))
                .shadow(color: AC.brown2.opacity(0.18), radius: 0, x: 0, y: 4)

                Text("z z z")
                    .font(.system(size: 12.5, weight: .heavy))
                    .tracking(2)
                    .foregroundColor(Color(hex: "#6a9c7c"))
                    .offset(x: 18, y: -10)
            }
            .padding(.top, 14)
            .padding(.bottom, 9)
            Text("休息中…\(heroLabel)在补觉")
                .font(.system(size: 13.5, weight: .heavy))
                .foregroundColor(AC.brown)
            Text("开始新对话就会醒来哦 ♡\n每个对话的进度会实时出现在这里")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(AC.brown2)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 5)
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(hex: "#fffdf6"))
                .shadow(color: AC.brown2.opacity(0.12), radius: 0, x: 0, y: 4)
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
                .overlay(RoundedRectangle(cornerRadius: 21.5, style: .continuous).strokeBorder(AC.brown2.opacity(0.16), lineWidth: 1.5).padding(-2))
        )
    }

    private var offlineCard: some View {
        let err = st?.error ?? "连接失败"
        return VStack(spacing: 0) {
            Text("连不上啦")
                .font(.system(size: 11.5, weight: .heavy))
                .foregroundColor(Color(hex: "#b25a48"))
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color(hex: "#ffe5db")))
                .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
            Text("🥺")
                .font(.system(size: 23))
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color(hex: "#ffe4da")))
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                .overlay(Circle().strokeBorder(Color(hex: "#f2b6a4"), lineWidth: 2).padding(-2))
                .padding(.top, 12)
                .padding(.bottom, 9)
            Text("呜…连不上 OpenCode 啦")
                .font(.system(size: 13.5, weight: .heavy))
                .foregroundColor(AC.brown)
            Text("\(err)\n看看 Mac mini 上的 OpenCode 开着没，或者去设置里检查一下地址～")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(AC.brown2)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 5)
            HStack(spacing: 8) {
                waitButton("重新连接", style: .allow, disabled: false) {
                    app.restartConnection()
                    showToast("正在重新连接…")
                }
                waitButton("打开设置", style: .soft, disabled: false) { app.openSettingsWindow() }
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(hex: "#fffdf6"))
                .shadow(color: AC.brown2.opacity(0.12), radius: 0, x: 0, y: 4)
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
                .overlay(RoundedRectangle(cornerRadius: 21.5, style: .continuous).strokeBorder(Color(hex: "#f2b6a4"), lineWidth: 2).padding(-2))
        )
    }

    // MARK: 交互

    private func showToast(_ text: String) {
        let token = UUID()
        toastToken = token
        withAnimation(.easeOut(duration: 0.18)) {
            toastText = text
            toastVisible = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if toastToken == token {
                withAnimation(.easeIn(duration: 0.18)) { toastVisible = false }
            }
        }
    }

    private func replyPermission(_ w: PendingWaitItem, decision: String) {
        guard !pendingKeys.contains(w.id) else { return }
        pendingKeys.insert(w.id)
        Task { @MainActor in
            let err = await app.replyPermission(item: w, decision: decision)
            pendingKeys.remove(w.id)
            if let err = err {
                showToast(err)
            } else {
                let text = decision == "once" ? "已允许，OpenCode 继续执行～" : (decision == "always" ? "已允许，以后这类操作不再询问～" : "已拒绝，已告诉 OpenCode")
                showToast(text)
            }
        }
    }

    private func selectOption(_ w: PendingWaitItem, _ f: FormFieldItem, _ opt: FormFieldOption, multi: Bool) {
        let key = draftKey(w.id, f.key)
        if multi {
            var set = multiDrafts[key] ?? []
            if set.contains(opt.value) { set.remove(opt.value) } else { set.insert(opt.value) }
            multiDrafts[key] = set
        } else {
            textDrafts[key] = opt.value
            if f.custom { textDrafts[key + "::custom"] = "" }
        }
    }

    private func resolvedAnswer(_ w: PendingWaitItem, _ f: FormFieldItem) -> Any? {
        let key = draftKey(w.id, f.key)
        if f.type == "multiselect" {
            let arr = Array(multiDrafts[key] ?? []).sorted()
            return arr.isEmpty ? nil : arr
        }
        if f.type == "boolean" {
            guard let v = textDrafts[key], !v.isEmpty else { return nil }
            return v == "true"
        }
        if f.type == "number" || f.type == "integer" {
            let raw = (textDrafts[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, let n = Double(raw) else { return nil }
            return f.type == "integer" ? Int(n.rounded()) : n
        }
        if f.type == "string" && !f.options.isEmpty {
            let custom = f.custom ? (textDrafts[key + "::custom"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if !custom.isEmpty { return custom }
            let selected = (textDrafts[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return selected.isEmpty ? nil : selected
        }
        let raw = (textDrafts[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : raw
    }

    private func submitQuestion(_ w: PendingWaitItem) {
        guard !pendingKeys.contains(w.id) else { return }
        var answer: [String: Any] = [:]
        for f in w.fields where f.type != "external" {
            if let v = resolvedAnswer(w, f) {
                answer[f.key] = v
            } else if f.required {
                showToast("还有必填项没填哦")
                return
            }
        }
        if answer.isEmpty {
            showToast("先选一个答案或输入回答哦")
            return
        }
        pendingKeys.insert(w.id)
        Task { @MainActor in
            let err = await app.replyQuestion(item: w, answer: answer)
            pendingKeys.remove(w.id)
            if let err = err {
                showToast(err)
            } else {
                let first = answer.values.first
                let preview: String
                if let arr = first as? [String] {
                    preview = arr.joined(separator: "、")
                } else if let b = first as? Bool {
                    preview = b ? "是" : "否"
                } else {
                    preview = "\(first ?? "")"
                }
                showToast("已提交回答：\(clipText(preview, 18))")
                clearDrafts(for: w)
            }
        }
    }

    private func clearDrafts(for w: PendingWaitItem) {
        let prefix = w.id + "::"
        textDrafts = textDrafts.filter { !$0.key.hasPrefix(prefix) }
        multiDrafts = multiDrafts.filter { !$0.key.hasPrefix(prefix) }
    }

    private func interruptSession(_ s: ActiveSessionProgress) {
        let key = "interrupt:\(s.id)"
        guard !pendingKeys.contains(key) else { return }
        pendingKeys.insert(key)
        Task { @MainActor in
            let err = await app.interruptSession(s.id)
            pendingKeys.remove(key)
            if let err = err {
                showToast(err)
            } else {
                showToast("已中断：\(clipText(s.title, 18))")
            }
        }
    }
}

// MARK: - 活跃对话卡片

private struct SessionCardView: View {
    @ObservedObject var app: PetController
    let session: ActiveSessionProgress
    let pending: Bool
    let onOpen: () -> Void
    let onIdea: () -> Void
    let onInterrupt: () -> Void

    @State private var hovering = false

    var body: some View {
        let statusColor = statusPalette(session.status)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle().fill(statusColor.fg).frame(width: 6, height: 6)
                    Text(session.title)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(AC.brown)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    RunningTimeText(since: session.startedAt)
                    Color.clear.frame(width: 16, height: 16)
                }
                HStack(spacing: 4) {
                    ForEach(session.steps.suffix(3)) { step in
                        stepChip(step)
                    }
                    Spacer(minLength: 62)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(hex: "#fffdf7"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(AC.brown2.opacity(0.18), lineWidth: 1)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button(action: onInterrupt) {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(Color(hex: "#c25a4c"))
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color(hex: "#ffe3dc")))
            }
            .buttonStyle(.plain)
            .disabled(pending)
            .opacity(hovering ? 1 : 0)
            .padding(.top, 8)
            .padding(.trailing, 8)
            .help("中断这个对话")
        }
        .overlay(alignment: .bottomTrailing) {
            Button(action: onIdea) {
                Text("查看思路 →")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(Color(hex: "#4f8a5f"))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 8)
            .padding(.bottom, 5)
            .help("在工作台查看这个会话的执行思路")
        }
        .onHover { hovering = $0 }
    }

    private func stepChip(_ step: SessionStepInfo) -> some View {
        let active = step.state == "active"
        let color: Color = step.failed ? Color(hex: "#b24f3b") : (active ? Color(hex: "#2c7fa3") : Color(hex: "#5d728a"))
        let bg: Color = step.failed ? Color(hex: "#ffe6dc") : (active ? Color(hex: "#e3f4fb") : Color(hex: "#eef3f8"))
        return Text(step.label.isEmpty ? step.name : step.label)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(color)
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(bg))
    }
}

private struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct BodyHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
