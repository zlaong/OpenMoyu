import SwiftUI
import AppKit

// MARK: - 工作台共用工具与样式

private enum WB {
    static let brown = Color(hex: "#6b5440")
    static let brown2 = Color(hex: "#8f7560")
    static let brown3 = Color(hex: "#8a745e")
    static let green = Color(hex: "#4f8a5f")
    static let greenDeep = Color(hex: "#3d7350")
    static let greenSoft = Color(hex: "#e9f4e6")
    static let greenLine = Color(hex: "#9ecfa6")
    static let blue = Color(hex: "#2c7fa3")
    static let blueSoft = Color(hex: "#e3f4fb")
    static let blueLine = Color(hex: "#a9d9ec")
    static let yellow = Color(hex: "#8a6410")
    static let yellowSoft = Color(hex: "#fff3cf")
    static let yellowLine = Color(hex: "#f0d48a")
    static let red = Color(hex: "#b24f3b")
    static let redSoft = Color(hex: "#ffe6dc")
    static let redLine = Color(hex: "#f2b7a4")
    static let line = Color(hex: "#e9dcc8")
    static let paper = Color(hex: "#fffdf7")
    static let cyan = Color(hex: "#2c8f9e")
}

private func wbSameDay(_ at: Double, _ ref: Double = nowSec()) -> Bool {
    guard at > 0 else { return false }
    return Calendar.current.isDate(Date(timeIntervalSinceReferenceDate: at), inSameDayAs: Date(timeIntervalSinceReferenceDate: ref))
}

private func wbClock(_ at: Double) -> String {
    guard at > 0 else { return "--:--" }
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f.string(from: Date(timeIntervalSinceReferenceDate: at))
}

private func wbDayLabel(_ at: Double) -> String {
    let f = DateFormatter()
    f.dateFormat = "M 月 d 日"
    let day = f.string(from: Date(timeIntervalSinceReferenceDate: at))
    return wbSameDay(at) ? "今天 · \(day)" : day
}

private func wbDuration(seconds: Double) -> String {
    let total = max(0, Int(seconds))
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return "\(h) 小时 \(m) 分" }
    if m > 0 { return "\(m) 分 \(String(format: "%02d", s)) 秒" }
    return "\(s) 秒"
}

private func wbSessionElapsed(_ s: JournalSession, now: Double) -> String {
    if s.status == "running" {
        return wbDuration(seconds: max(0, now - s.startedAt))
    }
    if s.durationMs > 0 { return wbDuration(seconds: s.durationMs / 1000) }
    return wbDuration(seconds: max(0, s.endedAt - s.startedAt))
}

private func wbTokens(_ n: Int) -> String {
    if n >= 10000 { return String(format: "%.1f 万", Double(n) / 10000) }
    return "\(n)"
}

private func wbEmotionInfo(_ emotion: String) -> (label: String, fg: Color, bg: Color, border: Color) {
    switch emotion {
    case "proud": return ("得意", Color(hex: "#6d58b0"), Color(hex: "#efeaff"), Color(hex: "#c8b9ee"))
    case "complain": return ("吐槽", Color(hex: "#a8476a"), Color(hex: "#ffe7ef"), Color(hex: "#f2b5c8"))
    case "worry": return ("担心", Color(hex: "#9a6a12"), Color(hex: "#fff3cf"), Color(hex: "#f0d48a"))
    case "comfort": return ("安慰", Color(hex: "#2f7a58"), Color(hex: "#e2f5ea"), Color(hex: "#a4d9bd"))
    default: return ("平常", Color(hex: "#2c7fa3"), Color(hex: "#e3f4fb"), Color(hex: "#a9d9ec"))
    }
}

private func wbStatusInfo(_ status: String) -> (label: String, fg: Color, bg: Color) {
    switch status {
    case "running": return ("进行中", WB.blue, WB.blueSoft)
    case "error": return ("出错", WB.red, WB.redSoft)
    default: return ("已完成", WB.greenDeep, WB.greenSoft)
    }
}

private func wbKindLabel(_ kind: String) -> String {
    switch kind {
    case "wait": return "等你"
    case "done": return "完成"
    case "error": return "出错"
    case "idle": return "空闲"
    default: return "总结"
    }
}

/// 把台词里的 [[重点]] 渲染成青蓝色高亮
func wbHighlighted(_ raw: String, baseWeight: Font.Weight = .semibold) -> Text {
    var result = Text("")
    let parts = raw.components(separatedBy: "[[")
    result = result + Text(parts[0])
    for p in parts.dropFirst() {
        let sub = p.components(separatedBy: "]]")
        result = result + Text(sub[0]).foregroundColor(WB.cyan).fontWeight(.bold)
        if sub.count > 1 { result = result + Text(sub[1]) }
    }
    return result
}

struct WBCard<Content: View>: View {
    let title: String
    var note: String = ""
    var accent: Color = WB.greenLine
    var background: Color = WB.paper
    let content: Content

    init(title: String, note: String = "", accent: Color = WB.greenLine, background: Color = WB.paper, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.accent = accent
        self.background = background
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 4, height: 12)
                Text(title).font(.system(size: 14, weight: .bold)).foregroundColor(WB.brown)
                Spacer(minLength: 6)
                if !note.isEmpty {
                    Text(note)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(WB.greenDeep)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(WB.greenSoft))
                }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(background)
                .shadow(color: Color(hex: "#5e462c").opacity(0.07), radius: 3, x: 0, y: 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(WB.line.opacity(0.7), lineWidth: 1)
        )
    }
}

struct WBBean: View {
    let emotion: String
    var body: some View {
        let info = wbEmotionInfo(emotion)
        Text(info.label)
            .font(.system(size: 11.5, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 999, bottomLeadingRadius: 6, bottomTrailingRadius: 999, topTrailingRadius: 999)
                    .fill(beanColor(emotion))
            )
            .rotationEffect(.degrees(-4))
            .shadow(color: Color(hex: "#5e462c").opacity(0.16), radius: 0, x: 0, y: 2)
    }

    private func beanColor(_ e: String) -> Color {
        switch e {
        case "proud": return Color(hex: "#9b86e0")
        case "complain": return Color(hex: "#e57f97")
        case "worry": return Color(hex: "#dfa63a")
        case "comfort": return Color(hex: "#5cbb8c")
        default: return Color(hex: "#6bb5d8")
        }
    }
}

private struct WBTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.maxY), control: CGPoint(x: rect.minX + rect.width * 0.28, y: rect.maxY - rect.height * 0.15))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - rect.width * 0.28, y: rect.maxY - rect.height * 0.15))
        p.closeSubpath()
        return p
    }
}

/// 与桌宠头顶一致的纸团台词气泡
struct WBSpeechBubble: View {
    let text: String
    let emotion: String
    var fontSize: CGFloat = 13.5

    var body: some View {
        ZStack(alignment: .bottom) {
            WBTail()
                .fill(Color(hex: "#fbf4e4"))
                .frame(width: 18, height: 12)
                .offset(y: 7)
                .zIndex(0)
            ZStack(alignment: .topLeading) {
                (wbHighlighted(text).font(.system(size: fontSize, weight: .semibold)).foregroundColor(WB.brown))
                    .lineSpacing(3)
                    .lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.top, 18)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: "#fffef8"), Color(hex: "#fbf4e4")], startPoint: .top, endPoint: .bottom))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color(hex: "#b89b7a").opacity(0.42), lineWidth: 1)
                    )
                    .shadow(color: Color(hex: "#5e462c").opacity(0.18), radius: 9, x: 0, y: 6)
                WBBean(emotion: emotion).offset(x: 14, y: -10)
            }
            .padding(.top, 12)
            .padding(.bottom, 5)
            .zIndex(1)
        }
    }
}

// MARK: - 今日

struct TodayPageView: View {
    @ObservedObject var app: PetController
    @ObservedObject var store: WorkbenchStore

    private var s: WorkbenchSnapshot { store.snapshot }

    var body: some View {
        let todayReports = s.journal.reports.filter { wbSameDay($0.at) }.sorted { $0.at > $1.at }
        let doneToday = s.journal.sessions.filter { $0.status == "done" && wbSameDay($0.endedAt) }.count
        let waitCount = s.waiting.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                statCard(icon: "eye.fill", tint: WB.blue, value: "\(s.running.count)", label: "正在盯的会话")
                statCard(icon: "hand.raised.fill", tint: Color(hex: "#d9a52e"), value: "\(waitCount)", label: "等你拍板")
                statCard(icon: "checkmark.circle.fill", tint: WB.green, value: "\(doneToday)", label: "今日完成")
                statCard(icon: "yensign.circle.fill", tint: Color(hex: "#b87a3c"), value: String(format: "¥%.2f", s.todayTalkCost), label: "今日说话花费")
            }

            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    waitingCard
                    runningCard
                    todayReportsCard(todayReports)
                }
                VStack(spacing: 14) {
                    summaryCard(todayReports: todayReports, doneToday: doneToday)
                    petNowCard(todayReports: todayReports)
                }
                .frame(width: 348)
            }
        }
    }

    private func statCard(icon: String, tint: Color, value: String, label: String) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(WB.brown)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(label)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(WB.brown2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(WB.paper)
                .shadow(color: Color(hex: "#5e462c").opacity(0.06), radius: 3, x: 0, y: 2)
        )
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(WB.line.opacity(0.65), lineWidth: 1))
    }

    // 等你拍板
    private var waitingCard: some View {
        WBCard(title: "等你拍板", note: s.waiting.isEmpty ? "" : "\(s.waiting.count) 件事", accent: WB.yellowLine, background: s.waiting.isEmpty ? WB.paper : Color(hex: "#fff6df")) {
            if let w = s.waiting.first {
                HStack(alignment: .top, spacing: 10) {
                    avatar(w.skinId, size: 34, ring: WB.yellowLine)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(w.sessionTitle).font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown).lineLimit(1)
                            Text(w.kind == "question" ? "等你回答" : "等你确认")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(WB.yellow)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Capsule().fill(WB.yellowSoft))
                        }
                        if let res = w.resources.first, !res.isEmpty {
                            Text("要处理 \(res)")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(Color(hex: "#7a5b1c"))
                                .lineLimit(1)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.75)))
                        } else if !w.title.isEmpty {
                            Text(w.title).font(.system(size: 11.5, weight: .semibold)).foregroundColor(Color(hex: "#7a5b1c")).lineLimit(1)
                        }
                        HStack(spacing: 7) {
                            Button {
                                app.showMenuPanel()
                            } label: {
                                Text("去处理").font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.greenDeep)
                                    .padding(.horizontal, 11).padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(WB.greenSoft))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WB.greenLine, lineWidth: 1))
                            }.buttonStyle(.plain)
                            Button {
                                app.openWorkbench(page: .sessions, sessionId: w.sessionId)
                            } label: {
                                Text("查看上下文").font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.brown)
                                    .padding(.horizontal, 11).padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(WB.paper))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WB.line, lineWidth: 1))
                            }.buttonStyle(.plain)
                        }
                        .padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text("现在没有需要你拍板的事，她盯着就好。")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(WB.brown2)
            }
        }
    }

    // 正在盯着
    private var runningCard: some View {
        WBCard(title: "正在盯着", note: s.running.isEmpty ? "" : "\(s.running.count) 个进行中") {
            if s.running.isEmpty {
                Text("现在没有正在进行的会话。")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(WB.brown2)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(s.running.enumerated()), id: \.element.id) { idx, p in
                        if idx > 0 { Divider().overlay(WB.line.opacity(0.6)).padding(.vertical, 7) }
                        HStack(spacing: 10) {
                            avatar(p.skinId, size: 30)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(p.title).font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown).lineLimit(1)
                                HStack(spacing: 5) {
                                    Text(p.model.isEmpty ? app.skinTable[p.skinId]?.modelLabel ?? p.skinId : p.model)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(WB.blue)
                                        .padding(.horizontal, 6).padding(.vertical, 1)
                                        .background(Capsule().fill(WB.blueSoft))
                                    ForEach(p.steps.suffix(3)) { step in
                                        Text(step.label)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(Color(hex: "#5d728a"))
                                            .padding(.horizontal, 5).padding(.vertical, 1)
                                            .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: "#eef3f8")))
                                    }
                                    Text("已跑 \(wbDuration(seconds: max(0, nowSec() - p.startedAt)))")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(WB.brown3)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            Button {
                                app.openWorkbench(page: .sessions, sessionId: p.id)
                            } label: {
                                Text("查看思路 ›")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(WB.greenDeep)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(WB.paper))
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WB.line, lineWidth: 1))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func todayReportsCard(_ reports: [JournalReport]) -> some View {
        WBCard(title: "今日播报", note: reports.isEmpty ? "" : "\(reports.count) 句") {
            let latest = Array(reports.prefix(3))
            if latest.isEmpty {
                Text("今天她还没开口，安静干活中。")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(WB.brown2)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(latest) { r in
                        HStack(alignment: .top, spacing: 8) {
                            Text(wbClock(r.at)).font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.brown3).frame(width: 36, alignment: .leading)
                            VStack(alignment: .leading, spacing: 3) {
                                wbHighlighted(r.text).font(.system(size: 12.5, weight: .semibold)).foregroundColor(WB.brown).lineLimit(2)
                                HStack(spacing: 5) {
                                    Text(wbEmotionInfo(r.emotion).label)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundColor(wbEmotionInfo(r.emotion).fg)
                                        .padding(.horizontal, 6).padding(.vertical, 1)
                                        .background(Capsule().fill(wbEmotionInfo(r.emotion).bg))
                                    if !r.sessionId.isEmpty {
                                        Button {
                                            app.openWorkbench(page: .sessions, sessionId: r.sessionId)
                                        } label: {
                                            Text(r.sessionTitle).font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.greenDeep).lineLimit(1)
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    Button {
                        app.openWorkbench(page: .reports)
                    } label: {
                        Text("查看全部播报 →").font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.green)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func summaryCard(todayReports: [JournalReport], doneToday: Int) -> some View {
        let errorToday = s.journal.sessions.filter { $0.status == "error" && wbSameDay($0.endedAt) }.count
        let waitToday = todayReports.filter { $0.kind == "wait" }.count
        let doneDurations = s.journal.sessions.filter { $0.status == "done" && wbSameDay($0.endedAt) && $0.durationMs > 0 }.map { $0.durationMs }
        let avg: String = doneDurations.isEmpty ? "—" : wbDuration(seconds: (doneDurations.reduce(0, +) / Double(doneDurations.count)) / 1000)

        return WBCard(title: "今日小结", note: "截至 \(wbClock(s.updatedAt))") {
            VStack(alignment: .leading, spacing: 8) {
                summaryLine("完成会话", "\(doneToday) 个")
                summaryLine("叫你出手", "\(waitToday) 次")
                summaryLine("出错中断", "\(errorToday) 次")
                summaryLine("平均耗时", avg)
                Text("今天她替你挡下了 \(wbTokens(s.todayTokens)) token 的过程细节，只向你汇报了 \(todayReports.count) 句总结。")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(WB.greenDeep)
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9).fill(WB.greenSoft))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WB.greenLine.opacity(0.8), lineWidth: 1))
                    .padding(.top, 2)
            }
        }
    }

    private func summaryLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
            Spacer()
            Text(value).font(.system(size: 13.5, weight: .bold)).foregroundColor(WB.brown)
        }
    }

    private func petNowCard(todayReports: [JournalReport]) -> some View {
        let skinId = s.currentSkinId.isEmpty ? "deepseek" : s.currentSkinId
        let label = app.skinTable[skinId]?.label ?? skinId
        let latest = todayReports.first
        let bubbleText = latest?.text ?? "现在没什么事，我在这儿陪着你。"
        let emotion = latest?.emotion ?? "normal"
        return WBCard(title: "她现在的样子") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .bottom, spacing: 8) {
                    if let img = app.petImage(for: skinId) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 88, height: 88)
                    } else {
                        avatar(skinId, size: 72)
                    }
                    WBSpeechBubble(text: bubbleText, emotion: emotion, fontSize: 12.5)
                }
                HStack(spacing: 6) {
                    Text(statusIcon(s.todayMood)).font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.blue)
                    Text(s.todayStatusLabel).font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.blue)
                }
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(WB.paper))
                .overlay(Capsule().strokeBorder(WB.line, lineWidth: 1))
                Text("单击互动 · 双击打开 OpenCode · 右键可静音、贪睡、切换角色")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(WB.brown3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func statusIcon(_ mood: String) -> String {
        switch mood {
        case "working": return "▸"
        case "thinking": return "✦"
        case "waiting": return "!"
        case "success": return "✓"
        case "error": return "×"
        default: return "·"
        }
    }

    private func avatar(_ skinId: String, size: CGFloat, ring: Color? = nil) -> some View {
        ZStack {
            Circle().fill(Color(hex: "#e3f6fd"))
            if let img = app.avatarImage(for: skinId.isEmpty ? "deepseek" : skinId) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
        .overlay(Circle().strokeBorder(ring ?? WB.line, lineWidth: 1).padding(-1.5))
    }
}

// MARK: - 会话复盘

struct SessionsPageView: View {
    @ObservedObject var app: PetController
    @ObservedObject var store: WorkbenchStore

    private var sessions: [JournalSession] {
        store.snapshot.journal.sessions.sorted { $0.startedAt > $1.startedAt }
    }

    private var selected: JournalSession? {
        if let id = store.selectedSessionId, let found = sessions.first(where: { $0.id == id }) { return found }
        return sessions.first
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                if sessions.isEmpty {
                    WBCard(title: "会话") {
                        Text("还没有会话记录。等桌宠开始盯任务，这里会留下每个会话的执行思路。")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(WB.brown2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    ForEach(sessions) { s in
                        sessionRow(s)
                    }
                }
            }
            .frame(width: 268)

            if let s = selected {
                SessionDetailView(app: app, store: store, session: s)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear {
            if store.selectedSessionId == nil { store.selectedSessionId = sessions.first?.id }
        }
    }

    private func sessionRow(_ s: JournalSession) -> some View {
        let active = selected?.id == s.id
        let st = wbStatusInfo(s.status)
        let runningInfo = store.snapshot.running.first(where: { $0.id == s.id })
        return Button {
            store.selectedSessionId = s.id
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle().fill(st.fg).frame(width: 6, height: 6)
                    Text(s.title).font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown).lineLimit(1)
                }
                HStack(spacing: 5) {
                    Text(s.model.isEmpty ? "未知模型" : s.model).font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(runningInfo?.statusLabel ?? st.label).font(.system(size: 11.5, weight: .bold)).foregroundColor(st.fg).lineLimit(1)
                    Text(wbSessionElapsed(s, now: store.snapshot.updatedAt > 0 ? store.snapshot.updatedAt : nowSec())).font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2).lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(active ? Color(hex: "#f4faf1") : WB.paper)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(active ? WB.greenLine : WB.line.opacity(0.65), lineWidth: active ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SessionDetailView: View {
    @ObservedObject var app: PetController
    @ObservedObject var store: WorkbenchStore
    let session: JournalSession

    private var now: Double { store.snapshot.updatedAt > 0 ? store.snapshot.updatedAt : nowSec() }
    private var progress: ActiveSessionProgress? { store.snapshot.running.first(where: { $0.id == session.id }) }

    var body: some View {
        let st = wbStatusInfo(session.status)
        let statusLabel = progress?.statusLabel ?? st.label
        let conclusionCls: String = session.status == "done" ? "" : (session.status == "error" ? " error" : " running")
        VStack(alignment: .leading, spacing: 12) {
            // 头部
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).font(.system(size: 16, weight: .bold)).foregroundColor(WB.brown)
                    HStack(spacing: 6) {
                        Text(statusLabel)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(session.status == "error" ? WB.red : (session.status == "done" ? WB.greenDeep : WB.blue))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(session.status == "error" ? WB.redSoft : (session.status == "done" ? WB.greenSoft : WB.blueSoft)))
                        HStack(spacing: 4) {
                            if let img = app.avatarImage(for: session.skinId) {
                                Image(nsImage: img).resizable().scaledToFill().frame(width: 15, height: 15).clipShape(Circle())
                            }
                            Text([app.skinTable[session.skinId]?.label ?? "", session.model].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
                        }
                    }
                }
                Spacer(minLength: 0)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(copyText(), forType: .string)
                } label: {
                    Text("复制复盘").font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.brown)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(WB.paper))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WB.line, lineWidth: 1))
                }.buttonStyle(.plain)
                Button {
                    app.openOpenCode()
                } label: {
                    Text("在 OpenCode 中打开 ↗").font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.greenDeep)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(WB.greenSoft))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WB.greenLine, lineWidth: 1))
                }.buttonStyle(.plain)
            }

            // 一句话结论
            VStack(alignment: .leading, spacing: 4) {
                Text(session.status == "done" ? "一句话结论" : (session.status == "error" ? "一句话结论 · 出错" : "一句话进展"))
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(session.status == "error" ? WB.red : (session.status == "done" ? WB.greenDeep : WB.blue))
                Text(session.conclusion.isEmpty ? "会话还在进行中，她会在有阶段性结果时向你汇报。" : session.conclusion)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(WB.brown)
                    .fixedSize(horizontal: false, vertical: true)
                if !session.conclusionSub.isEmpty {
                    Text(session.conclusionSub)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(WB.brown2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 13).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(session.status == "error" ? WB.redSoft.opacity(0.7) : (session.status == "done" ? WB.greenSoft.opacity(0.75) : WB.blueSoft.opacity(0.7)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(session.status == "error" ? WB.redLine : (session.status == "done" ? WB.greenLine : WB.blueLine), lineWidth: 1)
            )

            // 执行思路
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("执行思路 · 关键节点").font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown)
                    Text("\(session.nodes.count) 个节点，悬停可标记走偏").font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown3)
                }
                if session.nodes.isEmpty {
                    Text("这个会话还没有留下阶段总结。")
                        .font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(session.nodes.enumerated()), id: \.element.id) { idx, node in
                            nodeRow(node, last: idx == session.nodes.count - 1)
                        }
                    }
                }
            }

            // 执行步骤
            VStack(alignment: .leading, spacing: 8) {
                Text("执行步骤").font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown)
                if session.steps.isEmpty {
                    Text("还没有采集到执行步骤。")
                        .font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
                } else {
                    VStack(spacing: 4) {
                        ForEach(session.steps) { step in
                            HStack(spacing: 8) {
                                Text(String(step.label.prefix(1)))
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(step.failed ? WB.red : WB.blue)
                                    .frame(width: 22, height: 22)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(step.failed ? WB.redSoft : WB.blueSoft))
                                Text(step.label).font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.brown)
                                if !step.detail.isEmpty {
                                    Text(step.detail)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundColor(WB.brown2)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer(minLength: 0)
                                if step.failed {
                                    Text("失败").font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.red)
                                }
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: "#fbf5e7").opacity(0.7)))
                        }
                    }
                }
            }

            // 花费与统计
            VStack(alignment: .leading, spacing: 8) {
                Text("花费与统计").font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown)
                HStack(spacing: 8) {
                    metricBox("模型", session.model.isEmpty ? "—" : session.model)
                    metricBox("总耗时", wbSessionElapsed(session, now: now))
                    metricBox("步数", "\(session.steps.count) 步")
                    metricBox("播报", "\(session.nodes.count) 条")
                }
            }
        }
    }

    private func nodeRow(_ node: JournalNode, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Circle()
                .fill(node.flagged ? WB.yellowSoft : WB.paper)
                .frame(width: 9, height: 9)
                .overlay(Circle().strokeBorder(node.flagged ? WB.yellowLine : Color(hex: "#7fb78c"), lineWidth: 2))
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(wbClock(node.at)).font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.brown3)
                    Text(node.title).font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown)
                    Spacer(minLength: 0)
                    Button {
                        app.toggleJournalNodeFlag(sessionId: session.id, nodeId: node.id)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "flag.fill").font(.system(size: 11.5))
                            Text(node.flagged ? "已标记走偏" : "这里走偏了").font(.system(size: 11.5, weight: .bold))
                        }
                        .foregroundColor(node.flagged ? WB.yellow : WB.brown3)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(node.flagged ? WB.yellowSoft : Color.clear))
                    }.buttonStyle(.plain)
                }
                wbHighlighted(node.text).font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, last ? 2 : 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            if !last {
                Rectangle()
                    .fill(WB.greenLine.opacity(0.55))
                    .frame(width: 2)
                    .padding(.top, 13)
                    .padding(.leading, 3.5)
            }
        }
    }

    private func metricBox(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
            Text(value).font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(WB.paper))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WB.line.opacity(0.7), lineWidth: 1))
    }

    private func copyText() -> String {
        var lines: [String] = ["## \(session.title)", session.conclusion.isEmpty ? "" : "结论：\(session.conclusion)"]
        if !session.nodes.isEmpty {
            lines.append("执行思路：")
            for n in session.nodes { lines.append("- \(wbClock(n.at)) \(n.title)：\(n.text)") }
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

// MARK: - 播报记录

struct ReportsPageView: View {
    @ObservedObject var app: PetController
    @ObservedObject var store: WorkbenchStore
    @State private var filter: String = "all"

    private let filters: [(key: String, label: String)] = [
        ("all", "全部"), ("summary", "总结"), ("wait", "等你"), ("done", "完成"), ("error", "出错")
    ]

    var body: some View {
        let all = store.snapshot.journal.reports.sorted { $0.at > $1.at }
        let list = all.filter { filter == "all" || $0.kind == filter }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                ForEach(filters, id: \.key) { f in
                    Button {
                        filter = f.key
                    } label: {
                        Text(f.label)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(filter == f.key ? WB.greenDeep : WB.brown2)
                            .padding(.horizontal, 13).padding(.vertical, 6)
                            .background(Capsule().fill(filter == f.key ? WB.greenSoft : WB.paper))
                            .overlay(Capsule().strokeBorder(filter == f.key ? WB.greenLine : WB.line, lineWidth: 1))
                    }.buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 0) {
                if list.isEmpty {
                    Text("这一类的播报还没有记录。")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(WB.brown2)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 18)
                } else {
                    ForEach(grouped(list), id: \.0) { day, items in
                        Text(day)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(WB.brown3)
                            .padding(.top, 10).padding(.bottom, 4)
                        ForEach(items) { r in
                            reportRow(r)
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(WB.paper)
                    .shadow(color: Color(hex: "#5e462c").opacity(0.07), radius: 3, x: 0, y: 2)
            )
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(WB.line.opacity(0.7), lineWidth: 1))
        }
    }

    private func grouped(_ list: [JournalReport]) -> [(String, [JournalReport])] {
        var order: [String] = []
        var map: [String: [JournalReport]] = [:]
        for r in list {
            let key = wbDayLabel(r.at)
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(r)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private func reportRow(_ r: JournalReport) -> some View {
        let e = wbEmotionInfo(r.emotion)
        return HStack(alignment: .top, spacing: 9) {
            Text(wbClock(r.at)).font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.brown3).frame(width: 38, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                wbHighlighted(r.text).font(.system(size: 12.5, weight: .semibold)).foregroundColor(WB.brown)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text(e.label)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(e.fg)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(e.bg))
                    if !r.sessionId.isEmpty {
                        Button {
                            app.openWorkbench(page: .sessions, sessionId: r.sessionId)
                        } label: {
                            Text("\(r.sessionTitle) →").font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.greenDeep)
                        }.buttonStyle(.plain)
                    } else {
                        Text(r.sessionTitle).font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
                    }
                    Text("· \(r.state)").font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .top) {
            Rectangle().fill(WB.line.opacity(0.5)).frame(height: 1)
        }
    }
}

// MARK: - 角色与播报

struct RolePickerCard: View {
    @ObservedObject var app: PetController
    let snap: SettingsSnapshot

    var body: some View {
        WBCard(title: "选择角色", note: snap.skinMode == "auto" ? "跟随活跃模型" : "固定形象") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(snap.skins) { s in
                        let active = snap.skinMode == "fixed" ? snap.skinId == s.id : snap.effectiveSkinId == s.id
                        Button {
                            app.selectSkin(s.id)
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    ZStack {
                                        Circle().fill(paletteBg(s.id))
                                        if let img = app.avatarImage(for: s.id) {
                                            Image(nsImage: img)
                                                .resizable()
                                                .interpolation(.high)
                                                .scaledToFill()
                                                .frame(width: 48, height: 48)
                                                .scaleEffect(1.22, anchor: UnitPoint(x: 0.48, y: 0.72))
                                                .frame(width: 48, height: 48)
                                                .clipped()
                                        }
                                    }
                                    .frame(width: 48, height: 48)
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                                    .overlay(Circle().strokeBorder(paletteRing(s.id), lineWidth: 1.5).padding(-1))
                                    if snap.skinMode == "fixed" && snap.skinId == s.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 13.5))
                                            .foregroundColor(WB.green)
                                            .background(Circle().fill(Color.white).frame(width: 11, height: 11))
                                            .offset(x: 2, y: -1)
                                    }
                                }
                                Text(s.label)
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(WB.brown)
                                    .lineLimit(1)
                                Text(s.modelLabel)
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(Color(hex: "#8a6410"))
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Capsule().fill(Color(hex: "#ffe9a8")))
                            }
                            .padding(.vertical, 9).padding(.horizontal, 4)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(active ? Color(hex: "#f3faf0") : WB.paper)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(active ? WB.greenLine : WB.line.opacity(0.7), lineWidth: active ? 1.5 : 1)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 6) {
                    Text(snap.skinMode == "fixed" ? "当前固定「\(snap.skins.first(where: { $0.id == snap.skinId })?.label ?? snap.skinId)」，点卡片直接切换。" : "谁在干活就显示谁；点卡片会固定为该角色。")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(WB.brown3)
                    Spacer(minLength: 0)
                    if snap.skinMode == "fixed" {
                        Button("恢复跟随活跃模型") { app.setSkinMode("auto") }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundColor(WB.greenDeep)
                    }
                }
            }
        }
    }

    private func paletteBg(_ id: String) -> Color {
        switch id {
        case "claude": return Color(hex: "#fff0e4")
        case "gpt": return Color(hex: "#e2faf2")
        case "gemini": return Color(hex: "#f0eaff")
        default: return Color(hex: "#e3f6fd")
        }
    }

    private func paletteRing(_ id: String) -> Color {
        switch id {
        case "claude": return Color(hex: "#ffa47c")
        case "gpt": return Color(hex: "#6fd0b0")
        case "gemini": return Color(hex: "#b39fe8")
        default: return Color(hex: "#7ac7e0")
        }
    }
}

struct SpeechStyleControlsCard: View {
    @ObservedObject var app: PetController
    let snap: SettingsSnapshot

    var body: some View {
        WBCard(title: "播报风格") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Text("话量").font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown)
                        Text("影响她主动总结的频率与长度").font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown3)
                    }
                    seg(options: [("quiet", "安静"), ("normal", "标准"), ("chatty", "话多")], selected: snap.sayCadence) { app.setSayCadence($0) }
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Text("语气倾向").font(.system(size: 12.5, weight: .bold)).foregroundColor(WB.brown)
                        Text("决定情绪名牌和措辞").font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown3)
                    }
                    seg(options: [("normal", "平常"), ("tease", "轻度吐槽"), ("encourage", "多些鼓励")], selected: snap.sayTone) { app.setSayTone($0) }
                }
            }
        }
    }

    private func seg(options: [(String, String)], selected: String, onPick: @escaping (String) -> Void) -> some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.0) { key, label in
                let on = key == selected
                Button { onPick(key) } label: {
                    Text(label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(on ? WB.greenDeep : WB.brown2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? WB.paper : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? WB.greenLine : Color.clear, lineWidth: 1.5))
                }.buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(hex: "#f7f0e2")))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(WB.line.opacity(0.5), lineWidth: 1))
    }
}

struct SpeechEventsCard: View {
    @ObservedObject var app: PetController
    let snap: SettingsSnapshot

    var body: some View {
        WBCard(title: "播报时机", note: "按事件开关") {
            VStack(alignment: .leading, spacing: 0) {
                eventToggle("阶段总结", detail: "每完成一个关键步骤，用一句话说清意图", on: snap.sayEventSummary) { app.setSayEvent("summary", $0) }
                eventToggle("需要我出手", detail: "权限确认、表单提问时立刻提醒", on: snap.sayEventWait) { app.setSayEvent("wait", $0) }
                eventToggle("任务完成 / 出错", detail: "给出结论、耗时和花费", on: snap.sayEventResult) { app.setSayEvent("result", $0) }
                eventToggle("定期进度汇报", detail: "长任务每隔几分钟报一次进展", on: snap.sayEventProgress) { app.setSayEvent("progress", $0) }
                eventToggle("空闲闲聊", detail: "没事时偶尔冒个泡（可能打扰专注）", on: snap.sayEventIdle) { app.setSayEvent("idle", $0) }
            }
        }
    }

    private func eventToggle(_ title: String, detail: String, on: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11.5, weight: .bold)).foregroundColor(WB.brown)
                Text(detail).font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown3)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { on }, set: onChange))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color(hex: "#73b98a"))
                .controlSize(.regular)
        }
        .padding(.vertical, 7)
        .overlay(alignment: .top) {
            Rectangle().fill(WB.line.opacity(0.45)).frame(height: 1)
        }
    }
}

struct SpeechPreviewCard: View {
    @ObservedObject var app: PetController
    let snap: SettingsSnapshot

    var body: some View {
        VStack(alignment: .center, spacing: 8) {
            Text("实时预览").font(.system(size: 13.5, weight: .bold)).foregroundColor(WB.brown)
            Text("调完看看她这样说合不合适").font(.system(size: 11.5, weight: .semibold)).foregroundColor(WB.brown2)
            if let img = app.petImage(for: snap.effectiveSkinId) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 118, height: 118)
                    .padding(.top, 4)
            }
            let p = preview(snap.sayCadence, snap.sayTone)
            WBSpeechBubble(text: p.text, emotion: p.emotion, fontSize: 12.5)
                .padding(.horizontal, 10)
                .padding(.top, 4)
            Text("话量只影响主动播报，不影响「等你确认」和「出错」这类必须让你知道的提醒。")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(WB.brown3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .padding(.horizontal, 16).padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(WB.paper)
                .shadow(color: Color(hex: "#5e462c").opacity(0.07), radius: 3, x: 0, y: 2)
        )
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(WB.line.opacity(0.7), lineWidth: 1))
    }

    private func preview(_ amount: String, _ tone: String) -> (emotion: String, text: String) {
        let texts: [String: [String: (String, String)]] = [
            "quiet": [
                "normal": ("normal", "[[正在跑构建验证]]，还差最后一步。"),
                "tease": ("complain", "又改同一处样式…这次[[应该能过]]了吧。"),
                "encourage": ("comfort", "快好了，[[正在跑构建验证]]，马上就能验收。")
            ],
            "standard": [
                "normal": ("normal", "改完两处样式了，[[正在跑构建验证]]，还差最后一步。"),
                "tease": ("complain", "又改了两处样式，[[正在跑构建验证]]，这次别翻车呀。"),
                "encourage": ("comfort", "改完两处样式了，[[正在跑构建验证]]，马上就好，别急～")
            ],
            "chatty": [
                "normal": ("normal", "我在改设置页的密码框样式，已经改完两处文件，[[现在在跑构建验证]]，还差最后一步就完成啦。"),
                "tease": ("complain", "我第三次改这处样式了…两处文件已改完，[[正在跑构建验证]]，希望这次别再翻车。"),
                "encourage": ("comfort", "别担心，设置页密码框样式已经改完两处文件，[[正在跑构建验证]]，马上就好啦～")
            ]
        ]
        let pair = texts[amount]?[tone] ?? texts["standard"]?["normal"] ?? ("normal", "")
        return (pair.0, pair.1)
    }
}
