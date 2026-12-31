import SwiftUI
import AppKit
import QuartzCore

// MARK: - 动作预览播放器

private struct ActionPreviewPlayer: NSViewRepresentable {
    let url: URL
    let alphaURL: URL?
    let loop: Bool
    let crop: CGRect?
    let token: Int
    let lowFrameRate: Bool
    let simpleShadow: Bool
    let combined: Bool

    func makeNSView(context: Context) -> PreviewVideoNSView {
        PreviewVideoNSView()
    }

    func updateNSView(_ nsView: PreviewVideoNSView, context: Context) {
        nsView.lowFrameRate = lowFrameRate
        nsView.simpleShadow = simpleShadow
        nsView.play(url: url, alphaURL: alphaURL, loop: loop, crop: crop, token: token, combined: combined)
    }
}

private final class PreviewVideoNSView: NSView {
    private let player = TransparentVideoPlayer()
    private var currentKey = ""
    private var currentCrop = CGRect(x: 0, y: 0, width: 1, height: 1)
    private var shouldPlay = false
    var lowFrameRate = false {
        didSet { player.setLowFrameRate(lowFrameRate) }
    }
    var simpleShadow = false {
        didSet { player.setSimpleShadow(simpleShadow) }
    }
    private var observers: [NSObjectProtocol] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.masksToBounds = true
        layer?.addSublayer(player.layer)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        player.detach()
        player.stop()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        guard let win = window else {
            // 切到其他设置页或关闭窗口时彻底停下解码，别让预览和桌宠同时播两条视频
            player.detach()
            player.stop()
            currentKey = ""
            shouldPlay = false
            return
        }
        player.attach(to: self)
        let names: [Notification.Name] = [
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification, NSWindow.willCloseNotification, NSWindow.didChangeScreenNotification,
            NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
        ]
        for name in names {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateLayout()
                self?.syncPlaybackState()
            }
            observers.append(token)
        }
        updateLayout()
        syncPlaybackState()
    }

    override func layout() {
        super.layout()
        updateLayout()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateLayout()
    }

    private func updateLayout() {
        player.updateFrameRate(for: window?.screen)
        let b = bounds
        guard b.width > 0, b.height > 0 else { return }
        let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        player.updateContainerLayout(bounds: b, scale: backing)
    }

    private func syncPlaybackState() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        let active = window?.isKeyWindow ?? false
        // 窗口不在前台（比如切到活动监视器看占用）时暂停预览，不跟桌宠抢解码
        if shouldPlay && visible && active && NSApp.isActive {
            player.resume()
        } else {
            player.pause()
        }
    }

    func play(url: URL, alphaURL: URL?, loop: Bool, crop: CGRect?, token: Int, combined: Bool = false) {
        let key = "\(url.path)|\(alphaURL?.path ?? "")|\(combined)|\(loop)|\(token)"
        guard key != currentKey else { return }
        currentKey = key
        currentCrop = crop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        shouldPlay = true
        updateLayout()
        player.play(url: url, alphaURL: alphaURL, loop: loop, crop: currentCrop, combined: combined) {}
        syncPlaybackState()
    }
}

// MARK: - 设置窗口

struct SettingsView: View {
    let app: PetController
    @ObservedObject var store: SettingsStore
    @ObservedObject var workbenchStore: WorkbenchStore

    enum Tab: String, CaseIterable, Identifiable {
        case today, sessions, reports, style, settings, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .today: return "今日"
            case .sessions: return "会话"
            case .reports: return "播报记录"
            case .style: return "角色与播报"
            case .settings: return "设置"
            case .about: return "关于"
            }
        }
        var subtitle: String { WorkbenchPage(rawValue: rawValue)?.subtitle ?? "" }
        var icon: String { WorkbenchPage(rawValue: rawValue)?.icon ?? "circle.fill" }
        var workbenchPage: WorkbenchPage { WorkbenchPage(rawValue: rawValue) ?? .today }
    }

    enum SettingsSection: String, CaseIterable, Identifiable {
        case general, pet, model, connection
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "常规"
            case .pet: return "桌宠界面"
            case .model: return "桌宠模型"
            case .connection: return "OpenCode 服务"
            }
        }
        var icon: String {
            switch self {
            case .general: return "gearshape.fill"
            case .pet: return "pawprint.fill"
            case .model: return "cpu"
            case .connection: return "bolt.horizontal.circle.fill"
            }
        }
    }

    struct PreviewAction: Identifiable, Equatable {
        let id: String
        let title: String
        let clipName: String
        var key: String { id }
    }

    @State private var settingsSection: SettingsSection = .general
    @State private var urlText: String = ""
    @State private var pwdText: String = ""
    @State private var testMessage: String = ""
    @State private var testOK: Bool = false
    @State private var sayUrlText: String = ""
    @State private var sayModelText: String = ""
    @State private var sayKeyText: String = ""
    @State private var showSayKey: Bool = false
    @State private var showPwd: Bool = false
    @State private var sayMessage: String = ""
    @State private var sayOK: Bool = false
    @State private var usageRange: String = "today"
    @State private var priceInputText: String = ""
    @State private var priceOutputText: String = ""
    @State private var priceCacheText: String = ""
    @State private var priceMessage: String = ""
    @State private var showClearUsageConfirm: Bool = false
    @State private var hoveredTab: Tab?
    @State private var selectedActionKey: String = "idle"
    @State private var previewToken: Int = 0
    @State private var pendingSkinId: String?

    private let brown = Color(hex: "#6b5140")
    private let brown2 = Color(hex: "#8f7560")
    private let brown3 = Color(hex: "#b09982")
    private let green = Color(hex: "#5fbf9c")
    private let greenDark = Color(hex: "#3d9c7e")
    private let leaf = Color(hex: "#7ac97f")
    private let line = Color(hex: "#f0e5d2")

    init(app: PetController) {
        self.app = app
        self._store = ObservedObject(wrappedValue: app.settingsStore)
        self._workbenchStore = ObservedObject(wrappedValue: app.workbench)
    }

    private var tab: Tab { Tab(rawValue: workbenchStore.page.rawValue) ?? .today }

    private var snap: SettingsSnapshot { store.snapshot }

    private var effectiveLabel: String {
        snap.skins.first(where: { $0.id == snap.effectiveSkinId })?.label ?? snap.effectiveSkinId
    }

    private var activeSummary: String {
        guard let first = snap.activeModels.first else { return "没有活跃对话" }
        let name = first.label.isEmpty ? first.modelLabel : first.label
        return first.count > 1 ? "\(name) 等 \(snap.activeModels.reduce(0) { $0 + $1.count }) 个会话" : name
    }

    private let sleepOptions: [Int] = [0, 1, 3, 5, 10, 15, 30]

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detailPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.light)
        .onAppear {
            urlText = app.settingsSnapshot.customUrl
            pwdText = app.settingsSnapshot.customPassword
            sayUrlText = app.settingsSnapshot.sayBaseUrl
            sayModelText = app.settingsSnapshot.sayModel
            sayKeyText = app.settingsSnapshot.sayApiKey
            priceInputText = fmtPrice(app.settingsSnapshot.sayPriceInput)
            priceOutputText = fmtPrice(app.settingsSnapshot.sayPriceOutput)
            priceCacheText = fmtPrice(app.settingsSnapshot.sayPriceCache)
        }
    }

    // MARK: - 左侧导航

    private var sidebar: some View {
        let palette = skinPalette(snap.effectiveSkinId)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(palette.bg)
                    if let img = app.avatarImage(for: snap.effectiveSkinId) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .frame(width: 46, height: 46)
                            .scaleEffect(1.22, anchor: UnitPoint(x: 0.48, y: 0.72))
                            .frame(width: 46, height: 46)
                            .clipped()
                    }
                }
                .frame(width: 46, height: 46)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                .overlay(Circle().strokeBorder(leaf, lineWidth: 1.5).padding(-2))
                .shadow(color: Color(hex: "#5e462c").opacity(0.24), radius: 4, x: 0, y: 3)

                VStack(alignment: .leading, spacing: 1) {
                    Text("OpenMoyu").font(.system(size: 17, weight: .heavy)).foregroundColor(brown)
                    Text("小监工工作台").font(.system(size: 11.5, weight: .semibold)).foregroundColor(brown2).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 42)
            .padding(.bottom, 16)

            VStack(spacing: 4) {
                ForEach(Tab.allCases) { item in
                    if item == .style {
                        Rectangle().fill(brown2.opacity(0.16)).frame(height: 1).padding(.horizontal, 6).padding(.vertical, 6)
                    }
                    sidebarButton(item)
                }
            }
            .padding(.horizontal, 10)

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle().fill(snap.activeModels.isEmpty ? brown3 : green).frame(width: 6, height: 6)
                    Text("当前活跃 · \(activeSummary)")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(brown2)
                        .lineLimit(1)
                }
                Text("v0.2.0 · 仅限个人非商业使用")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(brown3)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .frame(width: 212)
        .background(
            LinearGradient(colors: [Color(hex: "#f1f8ec"), Color(hex: "#ebf3e6")], startPoint: .top, endPoint: .bottom)
        )
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color(hex: "#b89b7a").opacity(0.35)).frame(width: 1)
        }
    }

    private func sidebarButton(_ item: Tab) -> some View {
        let selected = tab == item
        let hovered = hoveredTab == item
        return Button {
            workbenchStore.page = item.workbenchPage
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(selected ? greenDark : brown2)
                    .frame(width: 20)
                Text(item.title)
                    .font(.system(size: 13.5, weight: selected ? .bold : .semibold))
                    .foregroundColor(selected ? brown : brown2)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(leaf)
                        .rotationEffect(.degrees(-18))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color(hex: "#fffdf7") : (hovered ? Color.white.opacity(0.5) : Color.clear))
                    .shadow(color: Color(hex: "#5e462c").opacity(selected ? 0.14 : 0), radius: 4, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color(hex: "#9ecfa6") : Color.clear, lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hoveredTab = inside ? item : (hoveredTab == item ? nil : hoveredTab)
        }
    }

    // MARK: - 右侧内容

    private var detailPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(leaf)
                    .rotationEffect(.degrees(-18))
                VStack(alignment: .leading, spacing: 2) {
                    Text(tab.title).font(.system(size: 22, weight: .bold)).foregroundColor(brown)
                    Text(pageSubtitle).font(.system(size: 12.5, weight: .semibold)).foregroundColor(brown2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 26)
            .padding(.top, 16)
            .padding(.bottom, 12)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    detailContent
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(colors: [Color(hex: "#fffdf6"), Color(hex: "#fdf8ec")], startPoint: .top, endPoint: .bottom)
        )
    }

    private var pageSubtitle: String {
        if tab == .today {
            let s = workbenchStore.snapshot
            let waitCount = s.waiting.count
            if !s.connected { return "还没连上 OpenCode，先去「设置」里看一眼服务状态" }
            if s.running.isEmpty && waitCount == 0 { return "现在没有正在盯的会话，她正在桌面待命" }
            if waitCount > 0 { return "她正替你盯着 \(s.running.count) 个会话，有 \(waitCount) 件事等你拍板" }
            return "她正替你盯着 \(s.running.count) 个会话，暂时不用你出手"
        }
        return tab.subtitle
    }

    @ViewBuilder
    private var detailContent: some View {
        switch tab {
        case .today:
            TodayPageView(app: app, store: workbenchStore)
        case .sessions:
            SessionsPageView(app: app, store: workbenchStore)
        case .reports:
            ReportsPageView(app: app, store: workbenchStore)
        case .style:
            stylePane
        case .settings:
            settingsPane
        case .about:
            aboutPane
        }
    }

    private var stylePane: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                RolePickerCard(app: app, snap: snap)
                SpeechStyleControlsCard(app: app, snap: snap)
                SpeechEventsCard(app: app, snap: snap)
                actionPreviewCard
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            SpeechPreviewCard(app: app, snap: snap)
                .frame(width: 330)
        }
    }

    private var actionPreviewCard: some View {
        let skin = snap.effectiveSkinId
        let previewLabel = snap.skins.first(where: { $0.id == skin })?.label ?? skin
        let actions = previewActions(for: skin)
        let currentAction = actions.first(where: { $0.key == selectedActionKey }) ?? actions.first
        return card(title: "动作预览", note: "点动作切换 · 点画面重播") {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "#e8f7ff"), Color(hex: "#e9f7ee")], startPoint: .top, endPoint: .bottom))
                    Ellipse()
                        .fill(Color(hex: "#bfe4b7").opacity(0.85))
                        .frame(width: 320, height: 78)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    if let action = currentAction, let clip = clipInfo(skinId: skin, clipName: action.clipName) {
                        ActionPreviewPlayer(
                            url: clip.url, alphaURL: clip.alphaURL, loop: true, crop: clip.crop, token: previewToken,
                            lowFrameRate: snap.lowFrameRate, simpleShadow: snap.simpleShadow, combined: clip.combined
                        )
                            .frame(width: 320, height: 180)
                    } else {
                        Text("这个角色还没有可预览的动作")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(brown2)
                    }
                }
                .frame(width: 320, height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
                .overlay(alignment: .bottomTrailing) {
                    Text("点击重播")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(brown2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.82)))
                        .padding(8)
                }
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onTapGesture { previewToken += 1 }

                VStack(alignment: .leading, spacing: 8) {
                    Text("\(previewLabel) 的动作")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundColor(brown)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                        ForEach(actions) { action in
                            let selected = currentAction?.id == action.id
                            Button {
                                selectedActionKey = action.key
                                previewToken += 1
                            } label: {
                                Text(action.title)
                                    .font(.system(size: 10.5, weight: selected ? .bold : .semibold))
                                    .foregroundColor(selected ? Color(hex: "#3d8a63") : brown2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 4)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(selected ? Color(hex: "#eaf7ee") : Color(hex: "#fffefb")))
                                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(selected ? Color(hex: "#7ac97f") : line, lineWidth: selected ? 2 : 1.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var settingsPane: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                generalPane
                modelPane
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 12) {
                petPane
                connectionPane
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var generalPane: some View {
        card(title: "启动与窗口") {
            VStack(spacing: 0) {
                settingRow("窗口置顶", detail: "桌宠始终浮在其他窗口上面") {
                    Toggle("", isOn: Binding(
                        get: { snap.alwaysOnTop },
                        set: { app.setAlwaysOnTop($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(green)
                    .controlSize(.small)
                }
                rowDivider
                settingRow("开机自动启动", detail: "登录 macOS 后自动在后台待命") {
                    Toggle("", isOn: Binding(
                        get: { snap.loginAtStartup },
                        set: { app.setLoginAtStartup($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(green)
                    .controlSize(.small)
                }
                rowDivider
                settingRow("桌宠位置", detail: "把桌宠挪回屏幕右下角") {
                    softButton("回到默认位置") { app.resetPosition() }
                }
            }
        }

        card(title: "维护") {
            VStack(spacing: 0) {
                settingRow("刷新状态", detail: "立刻重新拉取一次 OpenCode 会话与权限状态") {
                    softButton("立即刷新状态") { app.refreshNowAction() }
                }
                if !snap.tokenHubUrl.isEmpty {
                    rowDivider
                    settingRow("Token Hub 看板", detail: snap.tokenHubUrl) {
                        softButton("打开看板") { app.openTokenHubAction() }
                    }
                }
                rowDivider
                settingRow("退出 OpenMoyu", detail: "关闭桌宠与菜单栏图标") {
                    dangerButton("退出") { app.quitAction() }
                }
            }
        }
    }

    // MARK: 角色（预览 + 选择 + 动作预览）

    @ViewBuilder
    private var characterPane: some View {
        let skin = pendingSkinId ?? snap.effectiveSkinId
        let previewLabel = snap.skins.first(where: { $0.id == skin })?.label ?? skin
        let actions = previewActions(for: skin)
        let currentAction = actions.first(where: { $0.key == selectedActionKey }) ?? actions.first
        let pendingLabel = pendingSkinId.flatMap { id in snap.skins.first(where: { $0.id == id })?.label }
        let pendingAlreadyApplied = pendingSkinId != nil && snap.skinMode == "fixed" && snap.skinId == pendingSkinId

        card(title: "选择角色", note: snap.skinMode == "auto" ? "跟随活跃模型" : "固定形象") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    choiceButton("跟随活跃模型（自动）", selected: snap.skinMode == "auto", fullWidth: true) {
                        pendingSkinId = nil
                        app.setSkinMode("auto")
                    }
                    choiceButton("固定一个角色", selected: snap.skinMode == "fixed", fullWidth: true) {
                        pendingSkinId = nil
                        app.setSkinMode("fixed")
                    }
                }
                Text(pendingSkinId != nil
                     ? "已选中「\(pendingLabel ?? "")」，点右下角按钮才会真正切换。"
                     : (snap.skinMode == "fixed"
                        ? "点下面的角色卡片先看她的动作；确认后点右下角按钮才会换成她。"
                        : "谁在干活就显示谁的拟人形象；点下面的角色卡片可以预览，确认后再固定。"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(brown2)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(snap.skins) { s in
                        characterCard(s)
                    }
                }

                if pendingSkinId != nil {
                    HStack {
                        Spacer(minLength: 0)
                        if pendingAlreadyApplied {
                            Text("当前使用中")
                                .font(.system(size: 11.5, weight: .heavy))
                                .foregroundColor(Color(hex: "#3d8a63"))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color(hex: "#e3f5e6")))
                        } else {
                            primaryButton("切换为「\(pendingLabel ?? "")」") {
                                applyPendingSkin()
                            }
                        }
                    }
                }
            }
        }

        card(title: "动作预览", note: "点动作切换 · 点画面重播") {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "#e8f7ff"), Color(hex: "#e9f7ee")], startPoint: .top, endPoint: .bottom))
                    Ellipse()
                        .fill(Color(hex: "#bfe4b7").opacity(0.85))
                        .frame(width: 320, height: 78)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    if let action = currentAction, let clip = clipInfo(skinId: skin, clipName: action.clipName) {
                        ActionPreviewPlayer(
                            url: clip.url, alphaURL: clip.alphaURL, loop: true, crop: clip.crop, token: previewToken,
                            lowFrameRate: snap.lowFrameRate, simpleShadow: snap.simpleShadow, combined: clip.combined
                        )
                            .frame(width: 320, height: 180)
                    } else {
                        Text("这个角色还没有可预览的动作")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(brown2)
                    }
                }
                .frame(width: 320, height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
                .overlay(alignment: .bottomTrailing) {
                    Text("点击重播")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(brown2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.white.opacity(0.82)))
                        .padding(8)
                }
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onTapGesture { previewToken += 1 }

                VStack(alignment: .leading, spacing: 8) {
                    Text("\(previewLabel) 的动作")
                        .font(.system(size: 11.5, weight: .heavy))
                        .foregroundColor(brown)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 3), spacing: 5) {
                        ForEach(actions) { action in
                            let selected = currentAction?.id == action.id
                            Button {
                                selectedActionKey = action.key
                                previewToken += 1
                            } label: {
                                Text(action.title)
                                    .font(.system(size: 10.5, weight: selected ? .heavy : .semibold))
                                    .foregroundColor(selected ? Color(hex: "#3d8a63") : brown2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(selected ? Color(hex: "#eaf7ee") : Color(hex: "#fffefb"))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(selected ? Color(hex: "#7ac97f") : line, lineWidth: selected ? 2 : 1.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func characterCard(_ s: SkinOption) -> some View {
        let palette = skinPalette(s.id)
        let isFixedSelected = snap.skinMode == "fixed" && snap.skinId == s.id
        let isAutoCurrent = snap.skinMode == "auto" && snap.effectiveSkinId == s.id
        let isPending = pendingSkinId == s.id
        let highlighted = isFixedSelected || isAutoCurrent || isPending
        return Button {
            if snap.skinMode == "fixed" && snap.skinId == s.id {
                pendingSkinId = nil
                return
            }
            pendingSkinId = s.id
            let actions = previewActions(for: s.id)
            if !actions.contains(where: { $0.key == selectedActionKey }) {
                selectedActionKey = "idle"
            }
            previewToken += 1
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    ZStack {
                        Circle().fill(palette.bg)
                        if let img = app.avatarImage(for: s.id) {
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFill()
                                .frame(width: 66, height: 66)
                                .scaleEffect(1.22, anchor: UnitPoint(x: 0.48, y: 0.72))
                                .frame(width: 66, height: 66)
                                .clipped()
                        }
                    }
                    .frame(width: 66, height: 66)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                    .overlay(Circle().strokeBorder(palette.ring, lineWidth: 2).padding(-2))

                    if isFixedSelected {
                        ZStack {
                            Circle().fill(green).frame(width: 20, height: 20)
                            Circle().strokeBorder(Color.white, lineWidth: 2).frame(width: 20, height: 20)
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundColor(.white)
                        }
                        .offset(x: 2, y: -2)
                    }
                }

                Text(s.label)
                    .font(.system(size: 12.5, weight: .heavy))
                    .foregroundColor(brown)
                    .lineLimit(1)

                HStack(spacing: 3) {
                    Text(s.modelLabel)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(Color(hex: "#8a6410"))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color(hex: "#ffe9a8")))
                        .overlay(Capsule().stroke(Color.white, lineWidth: 1.2))
                    if isPending {
                        Text("待切换")
                            .font(.system(size: 8.5, weight: .heavy))
                            .foregroundColor(Color(hex: "#8a6410"))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color(hex: "#ffe9a8")))
                            .overlay(Capsule().stroke(Color.white, lineWidth: 1.2))
                    } else if isFixedSelected {
                        Text("使用中")
                            .font(.system(size: 8.5, weight: .heavy))
                            .foregroundColor(Color(hex: "#3d8a63"))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color(hex: "#dff3e1")))
                            .overlay(Capsule().stroke(Color.white, lineWidth: 1.2))
                    } else if isAutoCurrent {
                        Text("活跃中")
                            .font(.system(size: 8.5, weight: .heavy))
                            .foregroundColor(Color(hex: "#2c7fa3"))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color(hex: "#d8f0fb")))
                            .overlay(Capsule().stroke(Color.white, lineWidth: 1.2))
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(highlighted ? Color(hex: "#f2fbf4") : Color(hex: "#fffefb"))
                    .shadow(color: Color(hex: highlighted ? "#7ac97f" : "#8f7560").opacity(highlighted ? 0.24 : 0.10), radius: 0, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(highlighted ? Color(hex: "#7ac97f") : line, lineWidth: highlighted ? 2.5 : 2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func applyPendingSkin() {
        guard let id = pendingSkinId else { return }
        app.selectSkin(id)
        pendingSkinId = nil
        let actions = previewActions(for: id)
        if !actions.contains(where: { $0.key == selectedActionKey }) {
            selectedActionKey = "idle"
        }
        previewToken += 1
    }

    private func previewActions(for skinId: String) -> [PreviewAction] {
        guard let def = app.manifest.skins[skinId] else { return [] }
        var list: [PreviewAction] = []
        func add(_ key: String, _ title: String, _ clip: String?) {
            guard let name = clip, let rel = def.files[name], app.mediaURL(rel) != nil else { return }
            list.append(PreviewAction(id: key, title: title, clipName: name))
        }
        let c = def.clips
        add("idle", "待机", c.idle)
        add("thinking", "思考", c.thinking)
        add("working", "干活", c.working)
        add("workingEdit", "写东西", c.workingEdit)
        add("workingSearch", "搜资料", c.workingSearch)
        add("result", "整理", c.result)
        add("waiting", "等你", c.waiting)
        add("success", "完成", c.success)
        add("error", "出错", c.error)
        add("drag", "被拖拽", c.drag)
        add("sleep", "睡觉", c.sleep)
        for (index, name) in def.clicks.enumerated() where def.files[name] != nil {
            let title: String
            if let dash = name.range(of: "-", options: .backwards) {
                let tail = String(name[dash.upperBound...])
                title = tail.isEmpty ? "点击 \(index + 1)" : tail
            } else {
                title = "点击 \(index + 1)"
            }
            list.append(PreviewAction(id: "click-\(index)", title: title, clipName: name))
        }
        return list
    }

    private func clipInfo(skinId: String, clipName: String) -> (url: URL, alphaURL: URL?, crop: CGRect?, combined: Bool)? {
        guard let def = app.manifest.skins[skinId] else { return nil }
        guard let rel = def.files[clipName], let url = app.mediaURL(rel) else { return nil }
        let combined = def.usesCombined(clipName)
        var alphaURL: URL?
        if !combined, let arel = def.alphaFiles?[clipName] {
            alphaURL = app.mediaURL(arel)
        }
        var crop: CGRect?
        if let arr = def.crops?[clipName], arr.count == 4 {
            crop = CGRect(x: arr[0], y: arr[1], width: arr[2], height: arr[3])
        }
        return (url, alphaURL, crop, combined)
    }

    // MARK: 桌宠设置

    @ViewBuilder
    private var petPane: some View {
        card(title: "桌宠大小") {
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    Slider(value: Binding(
                        get: { snap.scale },
                        set: { app.setScale($0) }
                    ), in: 0.6...1.8, step: 0.05)
                    .tint(green)
                    Text("\(Int((snap.scale * 100).rounded()))%")
                        .font(.system(size: 13, weight: .heavy).monospacedDigit())
                        .foregroundColor(greenDark)
                        .frame(width: 48, alignment: .trailing)
                }
                HStack {
                    Text("小").font(.system(size: 10, weight: .semibold)).foregroundColor(brown3)
                    Spacer()
                    Text("标准").font(.system(size: 10, weight: .semibold)).foregroundColor(brown3)
                    Spacer()
                    Text("大").font(.system(size: 10, weight: .semibold)).foregroundColor(brown3)
                }
                .padding(.trailing, 60)
            }
        }

        card(title: "气泡透明度", note: "\(Int((snap.bubbleOpacity * 100).rounded()))%") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Slider(value: Binding(
                        get: { snap.bubbleOpacity },
                        set: { app.setBubbleOpacity($0) }
                    ), in: 0.3...1.0, step: 0.05)
                    .tint(green)
                    Text("\(Int((snap.bubbleOpacity * 100).rounded()))%")
                        .font(.system(size: 13, weight: .heavy).monospacedDigit())
                        .foregroundColor(greenDark)
                        .frame(width: 48, alignment: .trailing)
                }
                Text("只调整气泡底色和尾巴内部的透明程度，文字与描边保持清晰。")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(brown2)
            }
        }

        card(title: "轮廓光晕", note: !snap.glowEnabled ? "关闭" : (snap.glowIntensity <= 0.01 ? "关闭" : "\(Int((snap.glowIntensity * 100).rounded()))%")) {
            VStack(alignment: .leading, spacing: 10) {
                settingRow("开启轮廓光晕", detail: "关闭后不再绘制角色轮廓外圈的彩色光晕，更省显卡；下面的强度和范围会保留。") {
                    Toggle("", isOn: Binding(
                        get: { snap.glowEnabled },
                        set: { app.setGlowEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(green)
                    .controlSize(.small)
                }
                rowDivider
                HStack(spacing: 12) {
                    Slider(value: Binding(
                        get: { snap.glowIntensity },
                        set: { app.setGlowIntensity($0) }
                    ), in: 0...1, step: 0.05)
                    .tint(green)
                    .disabled(!snap.glowEnabled)
                    Text(snap.glowIntensity <= 0.01 ? "关闭" : "\(Int((snap.glowIntensity * 100).rounded()))%")
                        .font(.system(size: 13, weight: .heavy).monospacedDigit())
                        .foregroundColor(greenDark)
                        .frame(width: 48, alignment: .trailing)
                }
                .opacity(snap.glowEnabled ? 1 : 0.45)
                HStack(spacing: 12) {
                    Text("范围").font(.system(size: 11, weight: .bold)).foregroundColor(brown2)
                    Slider(value: Binding(
                        get: { snap.glowRadius },
                        set: { app.setGlowRadius($0) }
                    ), in: 2...24, step: 1)
                    .tint(green)
                    .disabled(!snap.glowEnabled)
                    Text("\(Int(snap.glowRadius.rounded()))")
                        .font(.system(size: 13, weight: .heavy).monospacedDigit())
                        .foregroundColor(greenDark)
                        .frame(width: 48, alignment: .trailing)
                }
                .opacity(snap.glowEnabled ? 1 : 0.45)
                Text("光晕颜色跟随当前模型配色；也可以用上面的开关一键关闭光晕。")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(brown2)
            }
        }

        card(title: "性能与省电", note: (snap.lowFrameRate || snap.simpleShadow) ? "已开启省电项" : "默认") {
            VStack(alignment: .leading, spacing: 10) {
                settingRow("低帧率动画", detail: "把 24 帧动画改为隔帧播放（约 12 帧/秒），并停止菜单栏小鱼图标的两帧摆动；减少画面合成与显卡压力，动作会稍微没那么顺滑。") {
                    Toggle("", isOn: Binding(
                        get: { snap.lowFrameRate },
                        set: { app.setLowFrameRate($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(green)
                    .controlSize(.small)
                }
                rowDivider
                settingRow("简化脚底阴影", detail: "脚底贴地阴影的采样点从 15 个减到 5 个，观感差别很细微，可以减轻显卡负担。") {
                    Toggle("", isOn: Binding(
                        get: { snap.simpleShadow },
                        set: { app.setSimpleShadow($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(green)
                    .controlSize(.small)
                }
            }
        }

        card(title: "空闲休眠", note: snap.idleSleepMinutes == 0 ? "关闭" : "\(snap.idleSleepMinutes) 分钟") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(sleepOptions, id: \.self) { mins in
                        let selected = snap.idleSleepMinutes == mins
                        Button {
                            app.setIdleSleepMinutes(mins)
                        } label: {
                            Text(mins == 0 ? "关闭" : "\(mins) 分钟")
                                .font(.system(size: 11.5, weight: selected ? .heavy : .semibold))
                                .foregroundColor(selected ? Color(hex: "#3d8a63") : brown2)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? Color(hex: "#eaf7ee") : Color(hex: "#fffefb"))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(selected ? Color(hex: "#7ac97f") : line, lineWidth: selected ? 2 : 1.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("空闲超过设定时间后桌宠会暂时退场休眠，OpenCode 再次活跃时自动重新进入。")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(brown2)
            }
        }

        card(title: "显示与位置") {
            settingRow("桌宠位置", detail: "把桌宠挪回屏幕右下角") {
                softButton("回到默认位置") { app.resetPosition() }
            }
        }
    }

    // MARK: 桌宠模型

    private var currentUsage: TalkUsageTotals {
        switch usageRange {
        case "week": return snap.talkUsage.week
        case "all": return snap.talkUsage.all
        default: return snap.talkUsage.today
        }
    }

    private var currentCost: Double {
        let t = currentUsage
        let cached = min(t.cachedTokens, t.inputTokens)
        let uncached = max(0, t.inputTokens - cached)
        return (Double(uncached) * snap.sayPriceInput + Double(cached) * snap.sayPriceCache + Double(t.outputTokens) * snap.sayPriceOutput) / 1_000_000
    }

    @ViewBuilder
    private var modelPane: some View {
        card(title: "桌宠说话", note: snap.sayEnabled ? (snap.sayApiKey.isEmpty ? "待填密钥" : "已开启") : "已关闭") {
            VStack(alignment: .leading, spacing: 10) {
                settingRow("让她根据任务说两句", detail: "只在开工、卡住、等确认、拖太久、完成、出错这些时刻开口；关闭或没填密钥时完全不启用，也不会发任何请求。") {
                    Toggle("", isOn: Binding(
                        get: { snap.sayEnabled },
                        set: { on in
                            if on { app.applySayConfig(baseUrl: sayUrlText, model: sayModelText, apiKey: sayKeyText) }
                            app.setSayEnabled(on)
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(green)
                    .controlSize(.small)
                }
                rowDivider
                VStack(alignment: .leading, spacing: 5) {
                    fieldLabel("服务地址")
                    acTextField("https://…/compatible-mode/v1", text: $sayUrlText)
                }
                VStack(alignment: .leading, spacing: 5) {
                    fieldLabel("模型")
                    acTextField("deepseek-v4.1-flash-1214", text: $sayModelText)
                }
                VStack(alignment: .leading, spacing: 5) {
                    fieldLabel("密钥")
                    acSecureField("只保存在这台电脑的 OpenMoyu 配置里", text: $sayKeyText, revealed: $showSayKey)
                }
                HStack(spacing: 6) {
                    ForEach([("quiet", "安静"), ("normal", "正常"), ("chatty", "多话")], id: \.0) { item in
                        let selected = snap.sayCadence == item.0
                        segmentButton(item.1, selected: selected) {
                            app.setSayCadence(item.0)
                        }
                    }
                }
                HStack(spacing: 8) {
                    primaryButton("保存并应用") {
                        sayMessage = ""
                        app.applySayConfig(baseUrl: sayUrlText, model: sayModelText, apiKey: sayKeyText)
                    }
                    softButton("测试一下") {
                        let url = sayUrlText
                        let model = sayModelText
                        let key = sayKeyText
                        sayMessage = "测试中…"
                        sayOK = false
                        Task { @MainActor in
                            let msg = await app.testSay(baseUrl: url, model: model, apiKey: key)
                            sayMessage = msg
                            sayOK = msg.hasPrefix("连接成功")
                        }
                    }
                    Spacer(minLength: 0)
                }
                if !sayMessage.isEmpty {
                    Text(sayMessage)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(sayOK ? greenDark : Color(hex: "#c56a58"))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("默认用百炼的 DeepSeek Flash（和 OpenCode 起标题是同一个模型）。正常节奏：两句话至少隔 45 秒，5 分钟内最多 3 句。")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(brown2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        card(title: "Token 消耗", note: usageRangeTitle) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach([("today", "今日"), ("week", "近 7 天"), ("all", "全部")], id: \.0) { item in
                        segmentButton(item.1, selected: usageRange == item.0) {
                            usageRange = item.0
                        }
                    }
                }
                HStack(spacing: 8) {
                    statTile("调用次数", fmtTokens(currentUsage.calls))
                    statTile("输入 token", fmtTokens(currentUsage.inputTokens))
                    statTile("输出 token", fmtTokens(currentUsage.outputTokens))
                    statTile("缓存命中", fmtTokens(currentUsage.cachedTokens))
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("合计 \(fmtTokens(currentUsage.inputTokens + currentUsage.outputTokens)) tokens")
                        .font(.system(size: 12.5, weight: .heavy))
                        .foregroundColor(brown)
                    Spacer(minLength: 0)
                    Text("估算花费 \(fmtCost(currentCost))")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundColor(greenDark)
                }
                HStack(alignment: .center, spacing: 10) {
                    Text("只统计桌宠说话自身的请求；花费按下方单价估算，仅供参考。")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(brown2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    dangerButton("清空统计") { showClearUsageConfirm = true }
                }
            }
        }
        .alert("清空 Token 统计？", isPresented: $showClearUsageConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { app.clearTalkUsage() }
        } message: {
            Text("会清空今日、近 7 天和全部的历史消耗记录，无法恢复。")
        }

        card(title: "单价设置", note: "元 / 百万 token") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    priceField("输入", text: $priceInputText)
                    priceField("输出", text: $priceOutputText)
                    priceField("缓存命中", text: $priceCacheText)
                }
                HStack(spacing: 8) {
                    primaryButton("保存单价") {
                        guard let a = parsePrice(priceInputText), let b = parsePrice(priceOutputText), let c = parsePrice(priceCacheText) else {
                            priceMessage = "请输入不小于 0 的数字"
                            return
                        }
                        app.setSayPrices(input: a, output: b, cache: c)
                        priceInputText = fmtPrice(a)
                        priceOutputText = fmtPrice(b)
                        priceCacheText = fmtPrice(c)
                        priceMessage = "已保存，花费估算已更新"
                    }
                    if !priceMessage.isEmpty {
                        Text(priceMessage)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(priceMessage.hasPrefix("已保存") ? greenDark : Color(hex: "#c56a58"))
                    }
                    Spacer(minLength: 0)
                }
                Text("默认按 DeepSeek-V4.1-Flash 忙时价预填：输入 2、输出 8、缓存命中 0.04；闲时价或换模型后可按账单自行修改。")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(brown2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var usageRangeTitle: String {
        switch usageRange {
        case "week": return "近 7 天"
        case "all": return "全部"
        default: return "今日"
        }
    }

    private func segmentButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .heavy : .semibold))
                .foregroundColor(selected ? Color(hex: "#3d8a63") : brown2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? Color(hex: "#eaf7ee") : Color(hex: "#fffefb"))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? Color(hex: "#7ac97f") : line, lineWidth: selected ? 2 : 1.5)
                )
        }
        .buttonStyle(.plain)
    }

    private func statTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(brown2)
            Text(value)
                .font(.system(size: 14, weight: .heavy).monospacedDigit())
                .foregroundColor(brown)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(hex: "#fffefb")))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(line, lineWidth: 1.5))
    }

    private func priceField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel(title)
            acTextField("0", text: text)
        }
        .frame(maxWidth: .infinity)
    }

    private func fmtPrice(_ v: Double) -> String {
        if v == v.rounded() { return String(format: "%.0f", v) }
        return String(format: "%g", v)
    }

    private func parsePrice(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
        guard let v = Double(t), v >= 0, v.isFinite else { return nil }
        return v
    }

    private func fmtTokens(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private func fmtCost(_ v: Double) -> String {
        if v <= 0 { return "¥0.00" }
        if v < 0.01 { return String(format: "¥%.4f", v) }
        return String(format: "¥%.2f", v)
    }

    // MARK: OpenCode 服务

    @ViewBuilder
    private var connectionPane: some View {
        card(title: "连接方式", note: snap.connectionMode == "local" ? "本地" : "远程") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    choiceButton("本地 OpenCode（自动检测）", selected: snap.connectionMode == "local", fullWidth: true) {
                        app.setConnectionMode("local")
                    }
                    choiceButton("自定义 / 远程服务", selected: snap.connectionMode == "custom", fullWidth: true) {
                        app.setConnectionMode("custom")
                    }
                }

                if snap.connectionMode == "local" {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: snap.localAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(snap.localAvailable ? greenDark : Color(hex: "#c56a58"))
                        Text(snap.localAvailable
                             ? "已检测到本地服务：\(snap.localUrl)"
                             : "未检测到本地 OpenCode 服务；请确认 OpenCode 正在运行，或改用自定义 / 远程服务。")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(snap.localAvailable ? brown2 : Color(hex: "#c56a58"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        fieldLabel("服务地址")
                        acTextField("http://127.0.0.1:4096", text: $urlText)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        fieldLabel("服务密码")
                        acSecureField("OPENCODE_SERVER_PASSWORD（没有可留空）", text: $pwdText, revealed: $showPwd)
                    }
                }

                HStack(spacing: 8) {
                    if snap.connectionMode == "custom" {
                        primaryButton("保存并应用") {
                            testMessage = ""
                            app.applyCustomConnection(url: urlText, password: pwdText)
                        }
                    }
                    softButton("测试连接") {
                        let mode = snap.connectionMode
                        let url = urlText
                        let pwd = pwdText
                        testMessage = "测试中…"
                        testOK = false
                        Task { @MainActor in
                            let msg = await app.testConnection(mode: mode, url: url, password: pwd)
                            testMessage = msg
                            testOK = msg.hasPrefix("连接成功")
                        }
                    }
                    Spacer(minLength: 0)
                }

                if !testMessage.isEmpty {
                    Text(testMessage)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(testOK ? greenDark : Color(hex: "#c56a58"))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        card(title: "当前活跃模型", note: snap.activeModels.isEmpty ? "" : "\(snap.activeModels.reduce(0) { $0 + $1.count }) 个会话") {
            let models = snap.activeModels
            if models.isEmpty {
                pill("暂无活跃会话", muted: true)
            } else {
                HStack(spacing: 6) {
                    ForEach(Array(models.enumerated()), id: \.offset) { _, m in
                        pill("\(m.label)（\(m.modelLabel.isEmpty ? m.model : m.modelLabel)）\(m.count > 1 ? " ×\(m.count)" : "")", muted: false)
                    }
                }
            }
        }
    }

    // MARK: 关于

    @ViewBuilder
    private var aboutPane: some View {
        let palette = skinPalette(snap.effectiveSkinId)
        card(title: "OpenMoyu") {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Circle().fill(palette.bg)
                    if let img = app.avatarImage(for: snap.effectiveSkinId) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .frame(width: 92, height: 92)
                            .scaleEffect(1.22, anchor: UnitPoint(x: 0.48, y: 0.72))
                            .frame(width: 92, height: 92)
                            .clipped()
                    }
                }
                .frame(width: 92, height: 92)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                .overlay(Circle().strokeBorder(leaf, lineWidth: 2).padding(-2))

                VStack(alignment: .leading, spacing: 6) {
                    Text("你的 AI 娘桌面摸鱼伴侣")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundColor(brown)
                    Text("版本 0.2.0 · 桌面宠物 + 菜单栏状态")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(brown2)
                    HStack(spacing: 6) {
                        pill("当前形象：\(effectiveLabel)", muted: false)
                        pill(snap.skinMode == "auto" ? "自动跟随" : "固定形象", muted: false)
                        pill(activeSummary, muted: snap.activeModels.isEmpty)
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
        }

        card(title: "素材署名与许可") {
            Text("界面与程序逻辑为本项目自研。角色立绘来自 crosspet（CC BY-NC-SA 4.0），动作素材来自 aboutme-pets，DeepSeek 大肥鱼动画来自 dsh-pet / DeepWhale-Desktop。\n仅限个人与非商业使用；公开分享须保留署名并采用相同许可（CC BY-NC-SA 4.0）。角色是各模型品牌的同人拟人，非官方合作。")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(brown2)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 通用组件

    private func cardIcon(_ title: String) -> String {
        switch title {
        case "启动与窗口": return "macwindow"
        case "维护": return "wrench.and.screwdriver.fill"
        case "选择角色": return "person.crop.circle.fill"
        case "动作预览": return "play.rectangle.fill"
        case "桌宠大小": return "arrow.up.left.and.arrow.down.right"
        case "气泡透明度": return "bubble.left.fill"
        case "桌宠说话": return "bubble.left.and.bubble.right.fill"
        case "Token 消耗": return "chart.bar.fill"
        case "单价设置": return "yensign.circle.fill"
        case "空闲休眠": return "moon.zzz.fill"
        case "显示与位置": return "eye.fill"
        case "连接方式": return "network"
        case "当前活跃模型": return "cpu"
        case "OpenMoyu": return "info.circle.fill"
        case "素材署名与许可": return "checkmark.seal.fill"
        default: return "circle.fill"
        }
    }

    private func card<Content: View>(title: String, note: String = "", @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: cardIcon(title)).font(.system(size: 11, weight: .bold)).foregroundColor(leaf)
                Text(title).font(.system(size: 13.5, weight: .heavy)).foregroundColor(brown)
                Spacer(minLength: 0)
                if !note.isEmpty {
                    Text(note)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(Color(hex: "#3d8a63"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color(hex: "#e3f5e6")))
                        .overlay(Capsule().stroke(Color.white, lineWidth: 1.5))
                }
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: "#fffdf7"))
                .shadow(color: brown2.opacity(0.14), radius: 0, x: 0, y: 3)
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white, lineWidth: 2.5))
        .overlay(RoundedRectangle(cornerRadius: 19.5, style: .continuous).strokeBorder(brown2.opacity(0.14), lineWidth: 1.5).padding(-2))
    }

    private func settingRow<Content: View>(_ title: String, detail: String, @ViewBuilder trailing: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .bold)).foregroundColor(brown)
                Text(detail).font(.system(size: 10.5, weight: .semibold)).foregroundColor(brown2).lineLimit(1)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 9)
    }

    private var rowDivider: some View {
        Rectangle().fill(Color(hex: "#efe5d3")).frame(height: 1.5)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .bold)).foregroundColor(brown2)
    }

    private func acTextField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(brown)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(hex: "#fffefb")))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(line, lineWidth: 2))
    }

    private func acSecureField(_ placeholder: String, text: Binding<String>, revealed: Binding<Bool>) -> some View {
        HStack(spacing: 6) {
            Group {
                if revealed.wrappedValue {
                    TextField(placeholder, text: text)
                } else {
                    SecureField(placeholder, text: text)
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(brown)
            Button(revealed.wrappedValue ? "隐藏" : "显示") {
                revealed.wrappedValue.toggle()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(brown2)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(hex: "#fffefb")))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(line, lineWidth: 2))
    }

    private func choiceButton(_ title: String, selected: Bool, fullWidth: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                ZStack {
                    Circle().strokeBorder(selected ? green : Color(hex: "#d8c9b4"), lineWidth: 2).frame(width: 13, height: 13)
                    if selected {
                        Circle().fill(green).frame(width: 13, height: 13)
                        Circle().fill(Color.white).frame(width: 5, height: 5)
                    }
                }
                Text(title)
                    .font(.system(size: 12, weight: selected ? .heavy : .semibold))
                    .foregroundColor(selected ? brown : brown2)
                    .lineLimit(1)
                if fullWidth { Spacer(minLength: 0) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color(hex: "#eef9f1") : Color(hex: "#fffefb"))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color(hex: "#7ac97f") : line, lineWidth: selected ? 2 : 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .heavy))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: "#86dcbb"), Color(hex: "#58c0a0")], startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color(hex: "#3a9577"), radius: 0, x: 0, y: 2)
                )
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private func softButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(brown2)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(hex: "#fbf3e4")))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white, lineWidth: 2))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1.5).padding(-0.5))
        }
        .buttonStyle(.plain)
    }

    private func dangerButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Color(hex: "#b25a48"))
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(hex: "#fff0ea")))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color(hex: "#f2b6a4"), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func pill(_ text: String, muted isMuted: Bool) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(isMuted ? brown3 : Color(hex: "#3d8a63"))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(isMuted ? Color(hex: "#f4efe4") : Color(hex: "#e3f5e6")))
            .overlay(Capsule().stroke(isMuted ? Color(hex: "#ece3d3") : Color.white, lineWidth: 1.5))
    }

    private func skinPalette(_ id: String) -> (bg: Color, ring: Color) {
        switch id {
        case "claude": return (Color(hex: "#fff0e4"), Color(hex: "#ffa47c"))
        case "gpt": return (Color(hex: "#e2faf2"), Color(hex: "#6fd0b0"))
        case "gemini": return (Color(hex: "#f0eaff"), Color(hex: "#b39fe8"))
        default: return (Color(hex: "#e3f6fd"), Color(hex: "#7ac7e0"))
        }
    }
}
