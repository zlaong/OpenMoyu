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

struct MenuPanelView: View {
    @ObservedObject var app: PetController

    private let ink = Color(red: 238/255, green: 244/255, blue: 255/255)
    private let muted = Color(red: 146/255, green: 167/255, blue: 196/255)
    private let dim = Color(red: 111/255, green: 132/255, blue: 163/255)
    private let line = Color.white.opacity(0.085)
    private let accent = Color(red: 105/255, green: 200/255, blue: 255/255)
    private let cardTop = Color(red: 25/255, green: 38/255, blue: 58/255)
    private let cardBottom = Color(red: 21/255, green: 32/255, blue: 50/255)

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE · 更新于 HH:mm"
        return f
    }()

    private var st: RuntimeState? { app.lastState }
    private var snap: SettingsSnapshot { app.settingsSnapshot }

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { context in
            content(now: context.date)
        }
        .frame(width: 372, height: 560)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 22/255, green: 34/255, blue: 55/255), Color(red: 13/255, green: 21/255, blue: 36/255)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.13), lineWidth: 1))
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 12, x: 0, y: 6)
        .padding(10)
        .frame(width: 392, height: 580)
        .preferredColorScheme(.dark)
    }

    private func content(now: Date) -> some View {
        let mood = st?.mood ?? .connecting
        return VStack(spacing: 0) {
            header(mood: mood, now: now)
            ScrollView {
                VStack(spacing: 10) {
                    heroCard(mood: mood, now: now)
                    sessionsCard(mood: mood)
                    modelsCard()
                    controlsCard()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
            footer()
        }
    }

    private func header(mood: Mood, now: Date) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("OpenMoyu")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(ink)
                Text(Self.dateFormatter.string(from: now))
                    .font(.system(size: 11))
                    .foregroundColor(Color(red: 146/255, green: 167/255, blue: 196/255))
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Circle()
                    .fill(moodColor(mood))
                    .frame(width: 6, height: 6)
                    .shadow(color: moodColor(mood), radius: 3)
                Text(moodLabel(mood))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(moodColor(mood))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(moodColor(mood).opacity(0.15)))
            .overlay(Capsule().stroke(moodColor(mood).opacity(0.32), lineWidth: 1))
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private func heroCard(mood: Mood, now: Date) -> some View {
        let s = st
        let busy = [.working, .thinking, .result, .waiting].contains(mood)
        let title: String = {
            if mood == .waiting { return (s?.waitLabel.isEmpty == false) ? (s?.waitLabel ?? "等你确认…") : "等你确认…" }
            return moodLabel(mood)
        }()
        let color = mood == .waiting ? Color(red: 251/255, green: 191/255, blue: 36/255) : moodColor(mood)
        let subText: String = {
            if let s = s {
                switch mood {
                case .offline:
                    return s.error.map { "连接失败：\(clip($0, 34))" } ?? "联系不上 OpenCode 服务"
                case .connecting:
                    return "正在连接 OpenCode 服务"
                case .idle:
                    return "当前没有进行中的会话"
                default:
                    let title = s.count > 1 ? "\(s.count) 个对话" : (s.title.isEmpty ? "未命名对话" : s.title)
                    return title + (s.model.isEmpty ? "" : " · " + clip(s.model, 26))
                }
            }
            return "正在连接 OpenCode 服务"
        }()
        let detail: String = {
            if mood == .waiting, let d = s?.waitDetail, !d.isEmpty { return d }
            if mood == .error, let e = s?.error, !e.isEmpty { return e }
            return ""
        }()
        let chips = taskChips()

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(color)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if busy, let s = s {
                    Text(fmtDuration(now.timeIntervalSinceReferenceDate - s.since))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundColor(Color(red: 169/255, green: 223/255, blue: 255/255))
                }
            }
            Text(subText)
                .font(.system(size: 11.5))
                .foregroundColor(muted)
                .lineLimit(1)
                .padding(.top, 6)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundColor(Color(red: 255/255, green: 224/255, blue: 138/255))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            if mood == .working, !chips.isEmpty {
                HStack(spacing: 6) {
                    ForEach(chips, id: \.0) { item in
                        HStack(spacing: 4) {
                            Text(item.0)
                            if item.1 > 1 { Text("×\(item.1)").fontWeight(.bold) }
                        }
                        .font(.system(size: 11))
                        .foregroundColor(Color(red: 201/255, green: 235/255, blue: 255/255))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(accent.opacity(0.13)))
                        .overlay(Capsule().stroke(accent.opacity(0.24), lineWidth: 1))
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 27/255, green: 42/255, blue: 64/255), cardBottom],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(line, lineWidth: 1))
        )
    }

    private func sessionsCard(mood: Mood) -> some View {
        let sessions = st?.sessions ?? []
        return card {
            cardHeader(title: "活跃会话", note: sessions.isEmpty ? "" : "\(sessions.count) 个")
            if sessions.isEmpty {
                Text("暂无活跃会话")
                    .font(.system(size: 11.5))
                    .foregroundColor(Color(red: 127/255, green: 146/255, blue: 174/255))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(sessions.enumerated()), id: \.offset) { idx, item in
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(moodColor(mood))
                                .frame(width: 7, height: 7)
                                .shadow(color: moodColor(mood).opacity(0.8), radius: 3)
                                .padding(.top, 4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(clip(item.title.isEmpty ? "未命名会话" : item.title, 30))
                                    .font(.system(size: 12))
                                    .foregroundColor(Color(red: 230/255, green: 241/255, blue: 255/255))
                                    .lineLimit(1)
                                Text(clip([item.model, item.agent].filter { !$0.isEmpty }.joined(separator: " · "), 36).isEmpty ? "OpenCode" : clip([item.model, item.agent].filter { !$0.isEmpty }.joined(separator: " · "), 36))
                                    .font(.system(size: 10.5))
                                    .foregroundColor(Color(red: 127/255, green: 147/255, blue: 176/255))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.top, idx == 0 ? 0 : 7)
                        .padding(.bottom, idx == sessions.count - 1 ? 0 : 7)
                        .overlay(alignment: .top) {
                            if idx > 0 { Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1) }
                        }
                    }
                }
            }
        }
    }

    private func modelsCard() -> some View {
        let models = snap.activeModels
        let total = models.reduce(0) { $0 + $1.count }
        return card {
            cardHeader(title: "活跃模型", note: models.isEmpty ? "" : "\(total) 个会话")
            if models.isEmpty {
                Text("暂无活跃模型")
                    .font(.system(size: 11.5))
                    .foregroundColor(Color(red: 127/255, green: 146/255, blue: 174/255))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(models.enumerated()), id: \.offset) { _, m in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(skinColor(m.skinId))
                                .frame(width: 8, height: 8)
                            Text(m.label.isEmpty ? m.modelLabel : m.label)
                                .font(.system(size: 12))
                                .foregroundColor(Color(red: 220/255, green: 233/255, blue: 255/255))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text((m.model.isEmpty ? m.modelLabel : m.model) + (m.count > 1 ? " ×\(m.count)" : ""))
                                .font(.system(size: 11))
                                .foregroundColor(muted)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private func controlsCard() -> some View {
        let skinLabel = snap.skins.first(where: { $0.id == snap.effectiveSkinId })?.label ?? snap.effectiveSkinId
        return card {
            cardHeader(title: "桌面宠物", note: "\(skinLabel) · \(snap.skinMode == "fixed" ? "固定" : "自动")")
            VStack(spacing: 0) {
                controlRow("显示桌面宠物", isOn: Binding(get: { app.settingsSnapshot.petVisible }, set: { app.setPetVisible($0) }))
                controlRow("窗口置顶", isOn: Binding(get: { app.settingsSnapshot.alwaysOnTop }, set: { app.setAlwaysOnTop($0) }))
                controlRow("开机自动启动", isOn: Binding(get: { app.settingsSnapshot.loginAtStartup }, set: { app.setLoginAtStartup($0) }))
            }
        }
    }

    private func controlRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(Color(red: 220/255, green: 233/255, blue: 255/255))
            Spacer(minLength: 0)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color(red: 77/255, green: 169/255, blue: 236/255))
                .controlSize(.small)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .top) {
            if title != "显示桌面宠物" { Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1) }
        }
    }

    private func footer() -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                actionButton("打开 OpenCode", primary: true) { app.openOpenCode() }
                actionButton("设置") { app.openSettingsWindow() }
                if !snap.tokenHubUrl.isEmpty {
                    actionButton("看板") { app.openTokenHubAction() }
                }
            }
            HStack(spacing: 8) {
                actionButton("回到默认位置", small: true) { app.resetPosition() }
                actionButton("刷新状态", small: true) { app.refreshNowAction() }
                Spacer(minLength: 0)
                actionButton("退出", small: true, danger: true) { app.quitAction() }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .background(Color(red: 13/255, green: 21/255, blue: 36/255).opacity(0.55))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
    }

    private func actionButton(_ title: String, primary: Bool = false, small: Bool = false, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: small ? 11 : 12, weight: primary ? .bold : .regular))
                .foregroundColor(primary ? Color(red: 6/255, green: 36/255, blue: 58/255) : (danger ? Color(red: 255/255, green: 179/255, blue: 193/255) : Color(red: 234/255, green: 244/255, blue: 255/255)))
                .frame(maxWidth: primary ? .infinity : nil)
                .padding(.horizontal, primary ? 12 : (small ? 9 : 12))
                .padding(.vertical, primary ? 8 : (small ? 6 : 8))
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            primary
                                ? AnyShapeStyle(LinearGradient(colors: [Color(red: 142/255, green: 219/255, blue: 255/255), Color(red: 98/255, green: 195/255, blue: 251/255)], startPoint: .top, endPoint: .bottom))
                                : AnyShapeStyle(Color.white.opacity(0.07))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(primary ? Color.white.opacity(0.35) : Color.white.opacity(0.11), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(
                    LinearGradient(colors: [cardTop.opacity(0.92), cardBottom.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                )
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(line, lineWidth: 1))
        )
    }

    private func cardHeader(title: String, note: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(Color(red: 216/255, green: 231/255, blue: 255/255))
            Spacer(minLength: 0)
            Text(note)
                .font(.system(size: 11))
                .foregroundColor(dim)
        }
        .padding(.bottom, 9)
    }

    private func taskChips() -> [(String, Int)] {
        guard let t = st?.tasks, !t.isEmpty else { return [] }
        var order: [String] = []
        var counts: [String: Int] = [:]
        for task in t {
            let label = toolCategoryLabel(task.toolKey)
            if counts[label] == nil { order.append(label) }
            counts[label, default: 0] += 1
        }
        return order.map { ($0, counts[$0] ?? 1) }
    }

    private func moodLabel(_ mood: Mood) -> String {
        switch mood {
        case .working: return "干活中"
        case .thinking: return "思考中"
        case .result: return "整理中"
        case .waiting: return "等待中"
        case .success: return "搞定啦"
        case .error: return "出错了"
        case .idle: return "空闲"
        case .offline: return "离线"
        case .connecting: return "连接中"
        }
    }

    private func moodColor(_ mood: Mood) -> Color {
        switch mood {
        case .working: return Color(red: 105/255, green: 200/255, blue: 255/255)
        case .thinking: return Color(red: 183/255, green: 155/255, blue: 255/255)
        case .result: return Color(red: 110/255, green: 231/255, blue: 200/255)
        case .waiting: return Color(red: 251/255, green: 191/255, blue: 36/255)
        case .success: return Color(red: 74/255, green: 222/255, blue: 128/255)
        case .error, .offline: return Color(red: 248/255, green: 113/255, blue: 113/255)
        case .idle: return Color(red: 159/255, green: 176/255, blue: 202/255)
        case .connecting: return Color(red: 105/255, green: 200/255, blue: 255/255)
        }
    }

    private func skinColor(_ skinId: String) -> Color {
        switch skinId {
        case "deepseek": return Color(red: 105/255, green: 200/255, blue: 255/255)
        case "claude": return Color(red: 255/255, green: 154/255, blue: 98/255)
        case "gpt": return Color(red: 110/255, green: 231/255, blue: 200/255)
        case "gemini": return Color(red: 183/255, green: 155/255, blue: 255/255)
        default: return accent
        }
    }

    private func clip(_ value: String, _ max: Int) -> String {
        let t = value.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.count > max ? String(t.prefix(max)) + "…" : t
    }

    private func fmtDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }
}
