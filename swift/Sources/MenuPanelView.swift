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
        return SkinPalette(bg: Color(hex: "#e3f6fd"), grad: LinearGradient(colors: [Color(hex: "#a5e1f5"), Color(hex: "#7ac7e0")], startPoint: .top, endPoint: .bottom), label: "蓝毛小女仆")
    }
}

// MARK: - 工具视图

private struct DashedDivider: View {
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
                .font(.system(size: 11, weight: .bold).monospacedDigit())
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
                .font(.system(size: 10, weight: .bold).monospacedDigit())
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
                    .fill(LinearGradient(colors: [Color(hex: "#fffdf7"), Color(hex: "#fdf7ea")], startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color(hex: "#503e2a").opacity(0.28), radius: 14, x: 0, y: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 3)
            )
            .overlay(alignment: .top) {
                BubbleTail()
                    .fill(Color(hex: "#d5f2e4"))
                    .frame(width: 24, height: 12)
                    .offset(y: -10)
            }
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
                        .offset(y: -66)
                        .transition(.opacity)
                }
            }
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: PanelHeightKey.self, value: geo.size.height)
                }
            )
            .padding(.horizontal, 8)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .frame(width: 396, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .preferredColorScheme(.light)
            .onPreferenceChange(PanelHeightKey.self) { height in
                app.updateMenuPanelHeight(height + 22)
            }
    }

    @ViewBuilder
    private var panelContent: some View {
        VStack(spacing: 0) {
            heroView
            bodySection
            footerView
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
        return ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [Color(hex: "#d5f2e4"), Color(hex: "#eaf7e6"), Color(hex: "#fdf7ea")],
                startPoint: .top, endPoint: .bottom
            )
            Text("🌿").font(.system(size: 13)).rotationEffect(.degrees(14)).opacity(0.8).offset(x: 346, y: 12)
            Text("🍃").font(.system(size: 11)).rotationEffect(.degrees(-16)).opacity(0.55).offset(x: 10, y: 92)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    portraitView(skin: heroSkin, palette: palette)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text("OpenMoyu")
                                .font(.system(size: 17, weight: .heavy))
                                .foregroundColor(AC.brown)
                            Text(label)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(Color(hex: "#8a6410"))
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(hex: "#ffe9a8")))
                                .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
                            Spacer(minLength: 0)
                            statusPill(sum)
                        }
                        Text("无人岛 · AI 娘工作日报")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.4)
                            .foregroundColor(Color(hex: "#4f9b84"))
                    }
                }
                HStack(spacing: 7) {
                    Text(label)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(LinearGradient(colors: [Color(hex: "#7ac97f"), Color(hex: "#5fbf9c")], startPoint: .top, endPoint: .bottom)))
                    Text(sum.quote)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(AC.brown)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white)
                        .shadow(color: AC.brown2.opacity(0.12), radius: 0, x: 0, y: 2)
                )
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(AC.brown2.opacity(0.2), lineWidth: 1.5))
            }
            .padding(.horizontal, 13)
            .padding(.top, 14)
            .padding(.bottom, 11)
        }
        .frame(maxWidth: .infinity)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 23, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 23))
        .overlay(alignment: .bottom) { DashedDivider(color: Color(hex: "#c6dfc6")) }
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
                Image(systemName: "leaf.fill").font(.system(size: 8, weight: .bold)).foregroundColor(.white)
            }
            .offset(x: 2, y: 2)
        }
        .frame(width: 54, height: 54)
    }

    private func statusPill(_ sum: SummaryInfo) -> some View {
        HStack(spacing: 5) {
            Circle().fill(sum.fg).frame(width: 6, height: 6)
            Text(sum.pill).font(.system(size: 10, weight: .bold)).lineLimit(1)
        }
        .foregroundColor(sum.fg)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(sum.bg))
        .overlay(Capsule().strokeBorder(sum.border, lineWidth: 1.5))
    }

    // MARK: 主体滚动区

    private var maxBodyHeight: CGFloat {
        let screenH = NSScreen.main?.visibleFrame.height ?? 900
        return max(200, screenH - 246)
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
        .background(
            ZStack {
                LinearGradient(colors: [Color(hex: "#fdf7ea"), Color(hex: "#fffdf7")], startPoint: .top, endPoint: .bottom)
                DottedBackground()
            }
        )
        .onPreferenceChange(BodyHeightKey.self) { h in
            if abs(h - bodyContentHeight) > 0.5 { bodyContentHeight = h }
        }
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
            ForEach(waiting) { item in
                if item.kind == "permission" {
                    permissionCard(item).padding(.bottom, 12)
                } else {
                    questionCard(item).padding(.bottom, 12)
                }
            }
            if let n = notice {
                noticeCard(n).padding(.bottom, 11)
            }
            if offline {
                offlineCard
            } else if !sessions.isEmpty {
                sectionHeader(count: sessions.count).padding(.bottom, 8)
                ForEach(sessions) { session in
                    SessionCardView(
                        app: app,
                        session: session,
                        pending: pendingKeys.contains("interrupt:\(session.id)"),
                        onOpen: { app.openOpenCode() },
                        onInterrupt: { interruptSession(session) }
                    )
                    .padding(.bottom, 9)
                }
            } else if notice == nil {
                idleCard(heroSkin: heroSkin, heroLabel: heroLabel)
            } else {
                Text("没有其他进行中的对话")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AC.brown3)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
            }
        }
    }

    private func sectionHeader(count: Int) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "leaf.fill").font(.system(size: 11, weight: .bold)).foregroundColor(AC.leaf)
            Text("活跃对话").font(.system(size: 12, weight: .heavy)).foregroundColor(AC.brown)
            Text("\(count)")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(Color(hex: "#3d8a63"))
                .padding(.horizontal, 7)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Color(hex: "#dff3e1")))
                .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
            Spacer(minLength: 0)
            Text("点卡片打开").font(.system(size: 10, weight: .semibold)).foregroundColor(AC.brown3)
        }
        .padding(.horizontal, 2)
    }

    // MARK: 等你确认 / 等你回答

    private var tapeStrip: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: [Color(hex: "#ffd97a"), Color(hex: "#ffc857")], startPoint: .leading, endPoint: .trailing))
            .frame(width: 58, height: 15)
            .overlay(
                HStack(spacing: 4) {
                    ForEach(0..<5, id: \.self) { _ in
                        Rectangle().fill(Color.white.opacity(0.22)).frame(width: 4)
                    }
                }
                .padding(.horizontal, 5)
            )
            .rotationEffect(.degrees(-3))
            .shadow(color: Color(hex: "#785a28").opacity(0.2), radius: 1, x: 0, y: 1)
    }

    private var blueTapeStrip: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: [Color(hex: "#a8e0f2"), Color(hex: "#7fcde6")], startPoint: .leading, endPoint: .trailing))
            .frame(width: 58, height: 15)
            .overlay(
                HStack(spacing: 4) {
                    ForEach(0..<5, id: \.self) { _ in
                        Rectangle().fill(Color.white.opacity(0.24)).frame(width: 4)
                    }
                }
                .padding(.horizontal, 5)
            )
            .rotationEffect(.degrees(-3))
            .shadow(color: Color(hex: "#3f7fa6").opacity(0.2), radius: 1, x: 0, y: 1)
    }

    private func waitBadge(_ text: String, question: Bool) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy))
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
        let descParts = [w.resources.dropFirst().joined(separator: "、"), w.message].filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                waitBadge("🍃 等你确认", question: false)
                Text(w.actionLabel.isEmpty ? "操作" : w.actionLabel)
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundColor(Color(hex: "#9a7424"))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.75)))
                    .overlay(Capsule().strokeBorder(Color(hex: "#f0dfb4"), lineWidth: 1.5))
                Text(w.sessionTitle)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(AC.brown2)
                    .lineLimit(1)
                Spacer(minLength: 4)
                WaitTimeText(since: w.at, color: Color(hex: "#b08945"))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(w.actionLabel.isEmpty ? "确认操作" : w.actionLabel)
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundColor(AC.brown)
                if !first.isEmpty {
                    Text(first)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundColor(Color(hex: "#96682c"))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color(hex: "#efdfb8"), lineWidth: 1.5))
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            if !descParts.isEmpty {
                Text(descParts.joined(separator: " · "))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(AC.brown2)
                    .lineLimit(2)
                    .padding(.top, 4)
            }
            HStack(spacing: 8) {
                waitButton("拒绝", style: .deny, disabled: pending) { replyPermission(w, decision: "reject") }
                waitButton("总是允许", style: .soft, disabled: pending) { replyPermission(w, decision: "always") }
                waitButton("允许 ♡", style: .allow, disabled: pending) { replyPermission(w, decision: "once") }
            }
            .padding(.top, 11)
        }
        .padding(.horizontal, 13)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(
            colors: [Color(hex: "#fff7d6"), Color(hex: "#ffefd8"), Color(hex: "#ffe8e2")],
            outline: Color(hex: "#ecc56f"),
            shadow: Color(hex: "#be9140")
        ))
        .overlay(alignment: .topLeading) {
            tapeStrip.offset(x: 28, y: -8)
        }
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
        let colors: [Color]
        let fg: Color
        let shadowColor: Color
        switch style {
        case .allow:
            colors = [Color(hex: "#86dcbb"), Color(hex: "#58c0a0")]
            fg = .white
            shadowColor = Color(hex: "#3a9577")
        case .deny:
            colors = [Color(hex: "#f7efe1"), Color(hex: "#f7efe1")]
            fg = Color(hex: "#a0856a")
            shadowColor = Color(hex: "#e4d6c0")
        case .soft:
            colors = [Color(hex: "#fbf3e4"), Color(hex: "#fbf3e4")]
            fg = Color(hex: "#9a7f68")
            shadowColor = Color(hex: "#e4d6c0")
        }
        return Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .heavy))
                .foregroundColor(fg)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
                        .shadow(color: shadowColor, radius: 0, x: 0, y: style == .allow ? 4 : 3)
                )
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }

    private func questionCard(_ w: PendingWaitItem) -> some View {
        let pending = pendingKeys.contains(w.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                waitBadge("🍃 等你回答", question: true)
                Text("提问")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundColor(Color(hex: "#3f7fa6"))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.75)))
                    .overlay(Capsule().strokeBorder(Color(hex: "#b9dff0"), lineWidth: 1.5))
                Text(w.sessionTitle)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(AC.brown2)
                    .lineLimit(1)
                Spacer(minLength: 4)
                WaitTimeText(since: w.at, color: Color(hex: "#5b94b8"))
            }
            Text(w.title.isEmpty ? "回答提问" : w.title)
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(AC.brown)
                .lineLimit(2)
                .padding(.top, 8)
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
        .padding(.horizontal, 13)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(
            colors: [Color(hex: "#e9f7ff"), Color(hex: "#eef5ff"), Color(hex: "#f6f0ff")],
            outline: Color(hex: "#8fcbe8"),
            shadow: Color(hex: "#5aa0c8")
        ))
        .overlay(alignment: .topLeading) {
            blueTapeStrip.offset(x: 28, y: -8)
        }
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
                    .font(.system(size: 11, weight: .semibold))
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
                        .font(.system(size: 10.5, weight: .semibold))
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
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(selected ? AC.brown : AC.brown2)
                                .multilineTextAlignment(.leading)
                            if !opt.detail.isEmpty {
                                Text(opt.detail)
                                    .font(.system(size: 10, weight: .semibold))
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
        .font(.system(size: 12, weight: .semibold))
        .foregroundColor(AC.brown)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(hex: "#fffdf8")))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color(hex: "#e6d8c3"), lineWidth: 2))
    }

    // MARK: 结果通知 / 空状态

    private func noticeCard(_ n: CompletionNoticeItem) -> some View {
        let ok = n.kind == "success"
        let title = ok ? "搞定啦 ✧ \(n.sessionTitle)" : "呜…出错了 · \(n.sessionTitle)"
        var subParts: [String] = []
        if !ok && !n.detail.isEmpty { subParts.append(n.detail) }
        if n.steps > 0 { subParts.append("跑了 \(n.steps) 步") }
        if n.durationMs > 0 { subParts.append("用时 \(fmtDur(n.durationMs / 1000))") }
        if subParts.isEmpty { subParts.append("已完成") }
        return HStack(spacing: 9) {
            Text(ok ? "✓" : "!")
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(
                    Circle().fill(
                        LinearGradient(
                            colors: ok ? [Color(hex: "#86dcb0"), Color(hex: "#56bd8e")] : [Color(hex: "#ffb09c"), Color(hex: "#ee8772")],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                )
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
            VStack(alignment: .leading, spacing: 1.5) {
                Text(ok ? "完成通知" : "出错通知")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundColor(ok ? Color(hex: "#3d9a68") : Color(hex: "#c56a58"))
                Text(title)
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundColor(AC.brown)
                    .lineLimit(1)
                HStack(spacing: 0) {
                    Text(subParts.joined(separator: " · ") + " · ")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(AC.brown2)
                        .lineLimit(1)
                    RelativeTimeText(at: n.at)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(AC.brown2)
                }
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { app.openOpenCode() } label: {
                Text("查看 ›")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundColor(Color(hex: "#6f8f6c"))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white))
                    .overlay(Capsule().strokeBorder(Color(hex: "#d5e6d2"), lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            Button { app.dismissNotice(n.id) } label: {
                Text("×")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(AC.brown3)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.78)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: ok ? [Color(hex: "#ecfbf0"), Color(hex: "#f8fff4")] : [Color(hex: "#fff0ea"), Color(hex: "#fff8f4")], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Color(hex: ok ? "#6ebe82" : "#e68c78").opacity(0.25), radius: 0, x: 0, y: 4)
                .shadow(color: Color(hex: ok ? "#6ebe82" : "#e68c78").opacity(0.14), radius: 8, x: 0, y: 8)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white, lineWidth: 2.5))
                .overlay(RoundedRectangle(cornerRadius: 19.5, style: .continuous).strokeBorder(Color(hex: ok ? "#9ed9a8" : "#f2a798"), lineWidth: 2).padding(-2))
        )
    }

    private func idleCard(heroSkin: String, heroLabel: String) -> some View {
        let palette = skinPalette(heroSkin)
        return VStack(spacing: 0) {
            Text("小憩中")
                .font(.system(size: 10, weight: .heavy))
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
                    .font(.system(size: 12, weight: .heavy))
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
                .font(.system(size: 11, weight: .semibold))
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
                .font(.system(size: 10, weight: .heavy))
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
                .font(.system(size: 11, weight: .semibold))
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

    // MARK: 底部

    private var footerView: some View {
        HStack(spacing: 8) {
            Button {
                app.openOpenCode()
            } label: {
                HStack(spacing: 6) {
                    Text("打开 OpenCode")
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold))
                }
                .font(.system(size: 12.5, weight: .heavy))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "#84dab9"), Color(hex: "#56be9f")], startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color(hex: "#3a9577"), radius: 0, x: 0, y: 4)
                )
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.white, lineWidth: 2.5))
            }
            .buttonStyle(.plain)

            footerIconButton(systemName: "eye.fill", on: app.settingsSnapshot.petVisible, help: app.settingsSnapshot.petVisible ? "隐藏桌面宠物" : "显示桌面宠物") {
                app.togglePetVisibleAction()
                showToast(app.settingsSnapshot.petVisible ? "已隐藏桌面宠物" : "已显示桌面宠物")
            }
            footerIconButton(systemName: "gearshape.fill", on: false, help: "设置") { app.openSettingsWindow() }
            footerIconButton(systemName: "power", on: false, help: "退出 OpenMoyu") { app.quitAction() }
        }
        .padding(.horizontal, 13)
        .padding(.top, 11)
        .padding(.bottom, 13)
        .background(LinearGradient(colors: [Color(hex: "#fbf2df"), Color(hex: "#f4e7cf")], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .top) { DashedDivider(color: AC.brown2.opacity(0.26)) }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 23, bottomTrailingRadius: 23, topTrailingRadius: 0))
    }

    private func footerIconButton(systemName: String, on: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(on ? .white : Color(hex: "#9a8169"))
                .frame(width: 38, height: 38)
                .background(
                    Circle()
                        .fill(on
                              ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#84dab9"), Color(hex: "#56be9f")], startPoint: .top, endPoint: .bottom))
                              : AnyShapeStyle(Color(hex: "#fffdf8")))
                        .shadow(color: on ? Color(hex: "#3a9577") : Color(hex: "#e2d4bc"), radius: 0, x: 0, y: 3)
                )
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                .overlay(Circle().strokeBorder(AC.brown2.opacity(on ? 0 : 0.14), lineWidth: 1.5).padding(-1))
        }
        .buttonStyle(.plain)
        .help(help)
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
    let onInterrupt: () -> Void

    @State private var hovering = false

    var body: some View {
        let skin = skinPalette(session.skinId)
        let waiting = session.status == "waiting"
        let statusColor = statusPalette(session.status)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    ZStack {
                        Circle().fill(skin.bg)
                        if let img = app.avatarImage(for: session.skinId) {
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                                .frame(width: 27, height: 27)
                                .scaleEffect(1.24, anchor: UnitPoint(x: 0.48, y: 0.74))
                                .frame(width: 27, height: 27)
                                .clipped()
                        }
                    }
                    .frame(width: 27, height: 27)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                    .overlay(Circle().strokeBorder(AC.brown2.opacity(0.14), lineWidth: 1).padding(-1))
                    Text(session.title)
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundColor(AC.brown)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    RunningTimeText(since: session.startedAt)
                    Color.clear.frame(width: 20, height: 20)
                }
                HStack(spacing: 6) {
                    Text(session.statusLabel)
                        .font(.system(size: 9.5, weight: .heavy))
                        .foregroundColor(statusColor.fg)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(statusColor.bg))
                    Text([session.model, session.agent].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(AC.brown3)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.top, 5)
                .padding(.leading, 34)
                DashedDivider(color: Color(hex: "#f1e6d3"))
                    .padding(.top, 8)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(session.steps) { step in
                        stepRow(step)
                    }
                }
                .padding(.top, 8)
            }
            .padding(.leading, 15)
            .padding(.trailing, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(skin.grad)
                        .frame(width: 5)
                        .padding(.leading, 3)
                        .padding(.vertical, 11)
                }
                .shadow(color: AC.brown2.opacity(0.12), radius: 0, x: 0, y: 4)
                .shadow(color: AC.brown2.opacity(0.08), radius: 6, x: 0, y: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(waiting ? Color(hex: "#ecc56f") : AC.brown2.opacity(0.18), lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button(action: onInterrupt) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .black))
                    .foregroundColor(Color(hex: "#c25a4c"))
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color(hex: "#ffe3dc")))
            }
            .buttonStyle(.plain)
            .disabled(pending)
            .opacity(hovering ? 1 : 0)
            .padding(.top, 10)
            .padding(.trailing, 10)
            .help("中断这个对话")
        }
        .onHover { hovering = $0 }
    }

    private func stepRow(_ step: SessionStepInfo) -> some View {
        let visual = stepVisual(step)
        let active = step.state == "active"
        let sc = Color(hex: step.colorHex)
        return HStack(spacing: 6) {
            Text(visual.emoji)
                .font(.system(size: 10.5))
                .frame(width: 22, height: 22)
                .background(Circle().fill(visual.tint))
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                .overlay(Circle().strokeBorder(active ? sc : AC.brown2.opacity(0.08), lineWidth: active ? 1.5 : 1).padding(active ? -1 : -0.5))
                .opacity(step.state == "done" ? 0.75 : 1)
            HStack(spacing: 3) {
                if !step.label.isEmpty {
                    Text(step.label)
                        .font(.system(size: 11.5, weight: .heavy))
                        .foregroundColor(active ? AC.brown : Color(hex: "#a48e78"))
                }
                if !step.detail.isEmpty {
                    if step.mono {
                        Text(step.detail)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(active ? Color(hex: "#8a6a3c") : Color(hex: "#9a846c"))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(active ? Color.white : Color(hex: "#faf3e6")))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(active ? Color(hex: "#f0e1c4") : Color.clear, lineWidth: 1))
                    } else {
                        Text(step.detail)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(active ? AC.brown : Color(hex: "#b6a28b"))
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            if active {
                Text("✦")
                    .font(.system(size: 8))
                    .foregroundColor(sc)
            }
        }
        .padding(.horizontal, active ? 5 : 0)
        .padding(.vertical, active ? 2 : 0)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(active ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#7ac97f").opacity(0.2), Color.white.opacity(0)], startPoint: .leading, endPoint: .trailing)) : AnyShapeStyle(Color.clear))
        )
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
