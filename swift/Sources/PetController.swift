import Cocoa
import SwiftUI
import AVFoundation
import ServiceManagement

@MainActor
final class PetController: NSObject, ObservableObject {
    static let shared = PetController()

    @Published var settingsSnapshot = SettingsSnapshot()

    let skinOrder = ["deepseek", "claude", "gpt", "gemini"]
    let skinTable: [String: (label: String, modelLabel: String)] = [
        "deepseek": ("大肥鱼", "DeepSeek"),
        "claude": ("花花娘", "Claude"),
        "gpt": ("白龙娘", "GPT"),
        "gemini": ("猫娘", "Gemini"),
    ]
    let menuBarLabels: [Mood: String] = [
        .working: "干活", .thinking: "思考", .result: "整理", .waiting: "等你",
        .success: "完成", .error: "出错", .idle: "空闲", .offline: "离线", .connecting: "连接",
    ]
    let moodLabels: [Mood: String] = [
        .working: "干活中", .thinking: "思考中", .result: "整理中", .waiting: "等你",
        .success: "完成", .error: "出错", .idle: "空闲", .offline: "离线", .connecting: "连接中",
    ]

    // 配置 / 素材
    var config = PetConfig()
    var manifest = SkinManifest(skins: [:])
    let configURL: URL = {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = base.appendingPathComponent("OpenMoyu", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("config.json")
        let legacy = base.appendingPathComponent("OpenCodePet/config.json")
        if !FileManager.default.fileExists(atPath: target.path),
           FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.copyItem(at: legacy, to: target)
        }
        return target
    }()

    let usageURL: URL = {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = base.appendingPathComponent("OpenMoyu", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("usage.json")
    }()
    var talkUsageDays: [String: TalkUsageTotals] = [:]

    // 小监工工作台：播报记录 / 会话复盘 / 页面路由
    let workbench = WorkbenchStore()
    var journal = JournalData()
    let journalURL: URL = {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = base.appendingPathComponent("OpenMoyu", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("journal.json")
    }()
    var mutedUntil: Double = 0
    var snoozedUntil: Double = 0
    var journalRevision: Int = 0
    var workbenchWeb: WorkbenchWebController?
    private let journalSaveQueue = DispatchQueue(label: "openmoyu.journal-save", qos: .utility)

    // UI
    var statusItem: NSStatusItem?
    var menuBarFrame = false
    var menuBarTimer: Timer?
    var menuBarMood: Mood?
    var petWindow: PetPanel?
    let petView = PetView(frame: NSRect(x: 0, y: 0, width: 416, height: 372))
    var settingsWindow: NSWindow?
    var petMenuPanel: PetContextMenuPanel?
    var mousePollTimer: Timer?
    private var mousePollNear = false
    var localMouseMonitor: Any?
    var pollTask: Task<Void, Never>?
    var metaTask: Task<Void, Never>?
    var isSystemSuspended = false

    // 网络 / 状态机
    struct SessionMeta { var title: String = "未命名会话"; var model: String = ""; var agent: String = ""; var parentID: String = "" }
    struct OpenTool { var id: String; var name: String; var detail: String = "" }
    struct WaitInfo {
        var kind: String
        var label: String
        var detail: String
        var at: Double
        var requestId: String = ""
        var formId: String = ""
        var sessionID: String = ""
        var actionLabel: String = ""
        var resources: [String] = []
        var message: String = ""
        var title: String = ""
        var fields: [FormFieldItem] = []
    }
    final class Sig {
        var toolOpen: Int = 0
        var lastDelta: Double = 0
        var lastToolEnd: Double = 0
        /// 当前正在执行的工具（按开始顺序，带调用 ID）
        var openTools: [OpenTool] = []
        /// 最近一次工具名，用于收尾窗口内保留图标
        var lastToolName: String? = nil
        var startedAt: Double = nowSec()
    }
    struct ToolEvent { var name: String; var at: Double; var id: String = ""; var detail: String = "" }
    struct StepEvent { var id: String; var name: String; var detail: String; var at: Double; var status: String }

    let T_TICK: Double = 0.25
    let T_STABLE: Double = 1.2
    let T_HOLD_WORKING: Double = 2.5
    let T_TAIL_THINKING: Double = 3.0
    let T_RESULT_MAX: Double = 4.0
    let T_DWELL: Double = 4.0
    let T_FORCE_AFTER: Double = 3.0
    let T_ATOMIC: Double = 4.5
    let T_DEDUP: Double = 8.0
    let T_SKIN_DEBOUNCE: Double = 1.2

    let toolNames: [String: String] = [
        "shell": "跑命令", "bash": "跑命令", "execute": "跑代码", "terminal": "跑命令", "command": "跑命令", "pty": "跑命令", "shell_command": "跑命令",
        "read": "读文件", "read_file": "读文件", "view": "看文件", "cat": "读文件", "open": "打开文件",
        "edit": "改文件", "write": "写文件", "apply_patch": "改文件", "patch": "改文件", "multiedit": "改文件", "replace": "改文件", "edit_file": "改文件", "write_file": "写文件",
        "grep": "搜代码", "glob": "找文件", "list": "列目录", "ls": "列目录", "find": "查找",
        "webfetch": "读网页", "websearch": "搜网页", "web_search": "搜网页", "search": "搜索", "browser": "开浏览器", "browse": "开浏览器", "fetch": "抓网页",
        "task": "派任务", "subagent": "派任务", "todowrite": "记待办", "todo": "记待办", "todo_write": "记待办", "plan": "做计划", "skill": "用技能",
        "question": "等你回答", "ask": "等你回答", "ask_user": "等你回答", "gear": "干活",
    ]
    let externalToolLabel = "外部工具"

    var sessionsMeta: [String: SessionMeta] = [:]
    var running = Set<String>()
    /// 正在等用户确认/回答的会话（权限弹窗或表单提问）
    var awaitingSessions = Set<String>()
    var awaitingInfo: [String: WaitInfo] = [:]
    var sigs: [String: Sig] = [:]
    var toolStats: [String: [ToolEvent]] = [:]
    var sessionSteps: [String: [StepEvent]] = [:]
    var pendingFailureDetail: [String: String] = [:]
    var lastResult: CompletionNoticeItem?
    var dismissedResultIds = Set<String>()
    var avatarCache: [String: NSImage] = [:]
    var doneDedup: [String: Double] = [:]
    enum CompletionSource { case sse, pollInferred }
    var pollCompletionPending: [String: Double] = [:]
    var completionRecords: [String: (ok: Bool, at: Double)] = [:]
    let T_POLL_COMPLETION_GRACE: Double = 1.5
    private var localServiceCache: ServerInfo?
    private var localServiceCacheAt: Double = 0
    private var lastMouseCheckAt: Double = 0

    var sseConnected = false
    var syncedOnce = false
    var connectErrors = 0
    var offlineError: String?
    var lastSyncOk: Double = 0
    var lastAnyActivity: Double = 0

    var curTier: Mood? = nil
    var cand: Mood? = nil
    var candSince: Double = 0
    var pending: Mood? = nil
    var clipStart: Double = 0
    var atomic: (kind: Mood, start: Double, sid: String)?
    var lastActiveSid: String?
    var lastActiveTitle: String = ""
    var lastActiveModel: String = ""
    var moodSince: Double = nowSec()
    var currentMood: Mood = .connecting

    var effectiveSkinId: String = "deepseek"
    var pendingSkin: String?
    var pendingSkinSince: Double = 0

    // 桌宠说话：导演 + 当前台词 + 任务近况素材（不提原文，只留标题、工具名、文件名、待办、失败次数）
    let talker = PetTalker()
    var speechLine: SpeechLine?
    struct PlanRecord { var items: [PlanStep]; var at: Double }
    var sessionPlans: [String: PlanRecord] = [:]
    var sessionFailures: [String: [Double]] = [:]
    /// 每个会话最近一次有实质内容的用户输入（来自会话消息，不是自动生成的会话标题）
    var sessionGoal: [String: (text: String, at: Double)] = [:]
    private var goalFetching = Set<String>()
    private var goalFetchAt: [String: Double] = [:]

    var tickTimer: Timer?
    var sseTask: Task<Void, Never>?
    var lastPublishKey: String = ""
    var lastPublishAt: Double = 0
    @Published var lastState: RuntimeState?
    var menuPanel: MenuPanelWindow?
    var menuPanelHiddenAt: Double = 0

    // 播放器
    var clipGen = 0
    var sleepWorkItem: DispatchWorkItem?
    var rollWorkItem: DispatchWorkItem?
    var hibernateWorkItem: DispatchWorkItem?
    var sleepStarted = false
    var autoHidden = false
    private var cachedLoginAtStartup = false
    private var loginStatusRefreshing = false

    private override init() {
        super.init()
    }

    // MARK: - 启动
    func start(launchedAtLogin: Bool = false) {
        loadManifest()
        loadConfig()
        loadUsage()
        loadJournal()
        effectiveSkinId = config.skinMode == "fixed" ? config.skinId : "deepseek"
        // 登录自启时不露桌宠（视同休眠退场），等 OpenCode 有活跃消息时自动唤醒
        if launchedAtLogin { autoHidden = true }
        createPetWindow()
        createStatusItem()
        installMouseMonitors()
        NotificationCenter.default.addObserver(self, selector: #selector(onPetClicked), name: .petClicked, object: nil)
        petView.onDragStarted = { [weak self] in self?.handleDragStart() }
        petView.onDragEnded = { [weak self] in self?.handleDragEnd() }
        petView.onOpenOpenCode = { [weak self] in self?.openOpenCode() }
        petView.onRightClick = { [weak self] event in self?.showPetContextMenu(event) }
        petView.onPlayClip = { [weak self] name, loop, onEnded in self?.playClip(name, loop: loop, onEnded: onEnded) }
        talker.configProvider = { [weak self] in
            guard let self else { return TalkConfig(enabled: false, baseUrl: "", model: "", apiKey: "", cadence: "normal") }
            var previewMute = false
            #if PREVIEW
            previewMute = PreviewSupport.isDemo
            #endif
            return TalkConfig(
                enabled: self.config.sayEnabled,
                baseUrl: self.config.sayBaseUrl,
                model: self.config.sayModel,
                apiKey: self.config.sayApiKey,
                cadence: self.config.sayCadence,
                visible: !previewMute && self.config.petVisible && !self.autoHidden && !self.isSystemSuspended && self.mutedUntil <= nowSec() && self.snoozedUntil <= nowSec(),
                tone: self.config.sayTone,
                eventSummary: self.config.sayEventSummary,
                eventWait: self.config.sayEventWait,
                eventResult: self.config.sayEventResult,
                eventProgress: self.config.sayEventProgress,
                eventIdle: self.config.sayEventIdle
            )
        }
        talker.snapshotProvider = { [weak self] in self?.buildSpeechSnapshot() }
        talker.onLine = { [weak self] line in
            guard let self else { return }
            if self.mutedUntil > nowSec() || self.snoozedUntil > nowSec() { return }
            self.speechLine = line
            self.recordSpeechReport(line)
            self.publishState(force: true)
        }
        talker.onUsage = { [weak self] model, usage in
            self?.recordTalkUsage(model: model, usage: usage)
        }

        startTickTimer()
        startNetworkLoops()
        installSystemSleepObservers()
        refreshLoginStatusAsync()
        updateSettingsSnapshot()
        publishState(force: true)
        #if PREVIEW
        PreviewSupport.attach(app: self)
        #endif
        if Self.isSystemLockedOrAsleep() {
            suspendForSystemSleep()
        }
    }

    func stop() {
        tickTimer?.invalidate()
        tickTimer = nil
        pollTask?.cancel()
        metaTask?.cancel()
        sseTask?.cancel()
        sseTask = nil
        stopMousePollTimer()
        menuBarTimer?.invalidate()
        menuBarTimer = nil
        cancelResumeCheck()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        if let m = localMouseMonitor { NSEvent.removeMonitor(m) }
    }

    private func startTickTimer() {
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: T_TICK, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func startNetworkLoops() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.syncSessionsMeta()
            if Task.isCancelled { return }
            await self.syncActive(force: true)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if Task.isCancelled { break }
                await self.syncActive()
            }
        }
        metaTask?.cancel()
        metaTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                if Task.isCancelled { break }
                await self.syncSessionsMeta()
            }
        }
        startSSELoop()
    }

    private func startSSELoop() {
        sseTask?.cancel()
        sseTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runEventStream()
        }
    }

    // MARK: - 锁屏 / 休眠暂停
    private func installSystemSleepObservers() {
        let wc = NSWorkspace.shared.notificationCenter
        wc.addObserver(self, selector: #selector(onSystemSleep), name: NSWorkspace.willSleepNotification, object: nil)
        wc.addObserver(self, selector: #selector(onSystemWake), name: NSWorkspace.didWakeNotification, object: nil)
        wc.addObserver(self, selector: #selector(onSystemSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wc.addObserver(self, selector: #selector(onSystemWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        wc.addObserver(self, selector: #selector(onSystemSleep), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        wc.addObserver(self, selector: #selector(onSystemWake), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        let dc = DistributedNotificationCenter.default()
        dc.addObserver(self, selector: #selector(onSystemSleep), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dc.addObserver(self, selector: #selector(onSystemWake), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    @objc private func onSystemSleep() { suspendForSystemSleep() }
    @objc private func onSystemWake() { attemptResumeFromSystemSleep() }

    private var resumeCheckWork: DispatchWorkItem?

    private static func isScreenLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) == true
    }

    private static func isSystemLockedOrAsleep() -> Bool {
        if isScreenLocked() { return true }
        guard !NSScreen.screens.isEmpty else { return false }
        return NSScreen.screens.allSatisfy { screen in
            let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return num.map { CGDisplayIsAsleep(CGDirectDisplayID($0.uint32Value)) != 0 } ?? false
        }
    }

    private func cancelResumeCheck() {
        resumeCheckWork?.cancel()
        resumeCheckWork = nil
    }

    private func scheduleResumeCheck() {
        cancelResumeCheck()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isSystemSuspended else { return }
            self.resumeCheckWork = nil
            self.attemptResumeFromSystemSleep(afterWakeEvent: false)
        }
        resumeCheckWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    /// 唤醒通知可能在锁屏标记清除前到达；只要仍锁屏就每 2 秒复查，避免永久停在暂停态
    private func attemptResumeFromSystemSleep(afterWakeEvent: Bool = true) {
        guard isSystemSuspended else { return }
        guard !Self.isScreenLocked() else {
            scheduleResumeCheck()
            return
        }
        // 定时复查时确认屏幕真的醒了；唤醒事件本身刚到时屏幕状态可能还没翻转，直接恢复避免画面停顿
        if !afterWakeEvent && Self.isSystemLockedOrAsleep() {
            scheduleResumeCheck()
            return
        }
        cancelResumeCheck()
        isSystemSuspended = false
        startTickTimer()
        startNetworkLoops()
        syncMousePollTimer()
        if config.petVisible, !autoHidden, let cur = lastState, let def = manifest.skins[effectiveSkinId] {
            petView.playMoodClip(cur.mood, def: def, force: true)
        }
        lastPublishKey = ""
        publishState(force: true)
        refreshTray(state: lastState)
    }

    func suspendForSystemSleep() {
        guard !isSystemSuspended else { return }
        isSystemSuspended = true
        tickTimer?.invalidate()
        tickTimer = nil
        stopMousePollTimer()
        menuBarTimer?.invalidate()
        menuBarTimer = nil
        menuBarMood = nil
        menuBarFrame = false
        pollTask?.cancel()
        pollTask = nil
        metaTask?.cancel()
        metaTask = nil
        sseTask?.cancel()
        sseTask = nil
        sseConnected = false
        cancelIdleLife()
        // 真正停掉解码队列与阅读器，锁屏期间只保留低频解锁复查
        petView.stopVideo()
        if let p = menuPanel, p.isVisible { hideMenuPanel() }
        lastPublishKey = ""
        scheduleResumeCheck()
    }

    func loadManifest() {
        let url = Bundle.main.resourceURL?.appendingPathComponent("assets/swift/skins.json")
        if let url = url, let data = try? Data(contentsOf: url),
           let m = try? JSONDecoder().decode(SkinManifest.self, from: data) {
            manifest = m
        } else {
            fputs("Swift pet: skins.json not found in bundle\n", stderr)
        }
    }

    func loadConfig() {
        if let data = try? Data(contentsOf: configURL),
           let c = try? JSONDecoder().decode(PetConfig.self, from: data) {
            config = c
        } else {
            config = PetConfig()
        }
        if config.connectionMode != "custom" { config.connectionMode = "local" }
        if config.skinMode != "fixed" { config.skinMode = "auto" }
        if manifest.skins[config.skinId] == nil { config.skinId = "deepseek" }
        config.scale = min(1.8, max(0.6, config.scale))
        config.bubbleOpacity = min(1.0, max(0.3, config.bubbleOpacity))
        config.idleSleepMinutes = min(120, max(0, config.idleSleepMinutes))
        if !["quiet", "normal", "chatty"].contains(config.sayCadence) { config.sayCadence = "normal" }
        if !["normal", "tease", "encourage"].contains(config.sayTone) { config.sayTone = "normal" }
        config.sayBaseUrl = config.sayBaseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.sayBaseUrl.isEmpty { config.sayBaseUrl = defaultSayBaseUrl }
        config.sayModel = config.sayModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.sayModel.isEmpty { config.sayModel = defaultSayModel }
        config.sayApiKey = config.sayApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        saveConfig()
    }

    // MARK: - OpenCode 连接解析
    struct ServerInfo {
        let url: String
        let password: String
    }

    func localServiceInfo(force: Bool = false) -> ServerInfo? {
        let now = nowSec()
        if !force, localServiceCacheAt > 0, now - localServiceCacheAt < 5 {
            return localServiceCache
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let files = [
            home.appendingPathComponent(".local/state/opencode/service.json"),
            home.appendingPathComponent(".config/opencode/service.json"),
        ]
        var found: ServerInfo?
        for file in files {
            guard let data = try? Data(contentsOf: file),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let password = obj["password"] as? String else { continue }
            var url = (obj["url"] as? String) ?? "http://127.0.0.1:4096"
            while url.hasSuffix("/") { url.removeLast() }
            found = ServerInfo(url: url, password: password)
            break
        }
        localServiceCache = found
        localServiceCacheAt = now
        return found
    }

    func currentServer() throws -> ServerInfo {
        if config.connectionMode == "local" {
            guard let local = localServiceInfo() else {
                throw NSError(domain: "OpenCode", code: -1, userInfo: [NSLocalizedDescriptionKey: "未检测到本地 OpenCode 服务，请确认 OpenCode 正在运行，或在设置里填写自定义地址"])
            }
            return local
        }
        var url = config.opencodeUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while url.hasSuffix("/") { url.removeLast() }
        if url.isEmpty {
            throw NSError(domain: "OpenCode", code: -2, userInfo: [NSLocalizedDescriptionKey: "还没有填写 OpenCode 服务地址"])
        }
        let lower = url.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            throw NSError(domain: "OpenCode", code: -3, userInfo: [NSLocalizedDescriptionKey: "服务地址需要以 http:// 或 https:// 开头"])
        }
        return ServerInfo(url: url, password: config.opencodePassword)
    }

    func restartConnection() {
        localServiceCacheAt = 0
        sseTask?.cancel()
        sseTask = nil
        sseConnected = false
        connectErrors = 0
        offlineError = nil
        syncedOnce = false
        running.removeAll()
        awaitingSessions.removeAll()
        awaitingInfo.removeAll()
        sigs.removeAll()
        toolStats.removeAll()
        sessionSteps.removeAll()
        pendingFailureDetail.removeAll()
        doneDedup.removeAll()
        curTier = nil
        cand = nil
        candSince = 0
        pending = nil
        atomic = nil
        currentMood = .connecting
        moodSince = nowSec()
        lastActiveSid = nil
        lastActiveTitle = ""
        lastActiveModel = ""
        publishState(force: true)
        guard !isSystemSuspended else { return }
        startNetworkLoops()
    }

    func saveConfig() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    func mediaURL(_ rel: String) -> URL? {
        Bundle.main.resourceURL?.appendingPathComponent("assets/swift/media").appendingPathComponent(rel)
    }

    // MARK: - 网络
    func authHeader(password: String) -> String {
        let raw = "opencode:\(password)"
        return "Basic " + Data(raw.utf8).base64EncodedString()
    }

    func ocGet(_ path: String, timeout: Double = 4) async throws -> Any {
        let server = try currentServer()
        guard let url = URL(string: server.url + path) else { throw NSError(domain: "OpenCode", code: -1) }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "accept")
        req.setValue(authHeader(password: server.password), forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "OpenCode", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    func ocPost(_ path: String, body: [String: Any]? = nil, timeout: Double = 5) async throws -> Any? {
        let server = try currentServer()
        guard let url = URL(string: server.url + path) else { throw NSError(domain: "OpenCode", code: -1) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "accept")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(authHeader(password: server.password), forHTTPHeaderField: "Authorization")
        if let body = body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 || http.statusCode == 204 else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let suffix = text.isEmpty ? "" : " \(String(text.prefix(120)))"
            throw NSError(domain: "OpenCode", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)\(suffix)"])
        }
        if data.isEmpty || http.statusCode == 204 { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    func markOk() {
        connectErrors = 0
        offlineError = nil
    }

    func markError(_ error: Error) {
        connectErrors += 1
        let ns = error as NSError
        offlineError = ns.localizedDescription
        if connectErrors >= 2 && !sseConnected {
            running.removeAll()
            awaitingSessions.removeAll()
            awaitingInfo.removeAll()
            sigs.removeAll()
            toolStats.removeAll()
            sessionSteps.removeAll()
            pendingFailureDetail.removeAll()
            curTier = nil
            cand = nil
            pending = nil
            atomic = nil
            syncedOnce = false
            publishState(force: true)
        }
    }

    func normTool(_ name: String?) -> String {
        (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func toolDisplayLabel(_ name: String?) -> String {
        let k = normTool(name)
        if let v = toolNames[k] { return v }
        if k.isEmpty || k == "tool" { return "干活" }
        return externalToolLabel
    }

    func shortText(_ value: Any?, _ max: Int = 36) -> String {
        let raw: String
        if let s = value as? String { raw = s }
        else if let n = value as? NSNumber { raw = n.stringValue }
        else { raw = "" }
        let t = raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return t.count > max ? String(t.prefix(max)) + "…" : t
    }

    /// OpenCode 的 execute（代码模式）会通过 tools.xxx 调用 MCP/外部工具，按真正被调用的工具归类
    func effectiveToolName(_ name: String?, _ input: Any?) -> String {
        let original = name ?? ""
        guard normTool(name) == "execute", let dict = input as? [String: Any], let code = dict["code"] as? String, !code.isEmpty else {
            return original
        }
        guard let re = try? NSRegularExpression(pattern: "tools\\s*(?:\\[\\s*[\"']([^\"']+)[\"']\\s*\\]|\\.([A-Za-z_$][A-Za-z0-9_$]*))") else {
            return original
        }
        let ns = code as NSString
        guard let m = re.firstMatch(in: code, range: NSRange(location: 0, length: ns.length)) else { return original }
        for group in [1, 2] {
            let r = m.range(at: group)
            if r.location != NSNotFound {
                let k = normTool(ns.substring(with: r))
                if !k.isEmpty { return k }
            }
        }
        return original
    }

    func toolInputDetail(_ name: String, _ input: Any?) -> String {
        guard let dict = input as? [String: Any] else { return "" }
        let keys = ["filePath", "file_path", "path", "file", "target", "url", "command", "cmd", "pattern", "query", "description", "prompt", "title"]
        for k in keys {
            if let v = dict[k] as? String, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return shortText(v, 52)
            }
        }
        if let code = dict["code"] as? String, !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let first = code.split(separator: "\n").first.map(String.init) ?? code
            return shortText(first, 52)
        }
        return ""
    }

    func extractErrorDetail(_ err: Any?) -> String {
        if let s = err as? String { return shortText(s, 70) }
        if let d = err as? [String: Any] {
            for key in ["message", "reason", "name"] {
                if let v = d[key] as? String, !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return shortText(v, 70)
                }
            }
            if let nested = d["data"] as? [String: Any], let m = nested["message"] as? String, !m.isEmpty {
                return shortText(m, 70)
            }
            if let nested = d["error"] as? [String: Any], let m = nested["message"] as? String, !m.isEmpty {
                return shortText(m, 70)
            }
        }
        return ""
    }

    let permissionActions: [String: String] = [
        "shell": "跑命令", "bash": "跑命令", "execute": "执行", "edit": "改文件", "write": "写文件",
        "apply_patch": "改文件", "read": "读文件", "webfetch": "读网页", "websearch": "搜网页",
        "external_directory": "访问外部目录",
    ]

    func permissionWaitInfo(_ data: [String: Any], now: Double) -> WaitInfo {
        let action = (data["action"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let actionLabel = permissionActions[action.lowercased()] ?? (action.isEmpty ? "确认操作" : action)
        let rawResources = ((data["resources"] as? [Any]) ?? []).compactMap { $0 as? String }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let resources = rawResources.prefix(4).map { shortText($0, 70) }
        let message = shortText(data["message"], 80)
        let detail = ([actionLabel] + rawResources.prefix(2).map { shortText($0, 32) } + (message.isEmpty ? [] : [shortText(message, 40)])).joined(separator: " · ")
        return WaitInfo(
            kind: "permission",
            label: "等你确认：\(actionLabel)",
            detail: detail,
            at: now,
            requestId: (data["id"] as? String) ?? "",
            sessionID: (data["sessionID"] as? String) ?? "",
            actionLabel: actionLabel,
            resources: Array(resources),
            message: message
        )
    }

    func sanitizeFormFields(_ fields: Any?) -> [FormFieldItem] {
        guard let rawList = fields as? [[String: Any]] else { return [] }
        var out: [FormFieldItem] = []
        for f in rawList.prefix(6) {
            if (f["hidden"] as? Bool) == true { continue }
            let key = (f["key"] as? String) ?? ""
            let type = (f["type"] as? String) ?? "string"
            let title = (f["title"] as? String) ?? key
            let desc = (f["description"] as? String) ?? ""
            let required = (f["required"] as? Bool) ?? false
            let placeholder = (f["placeholder"] as? String) ?? ""
            let custom = (f["custom"] as? Bool) ?? false
            let url = type == "external" ? ((f["url"] as? String) ?? "") : ""
            var options: [FormFieldOption] = []
            if let rawOpts = f["options"] as? [[String: Any]] {
                for o in rawOpts.prefix(10) {
                    guard let ov = o["value"].map({ "\($0)" }) else { continue }
                    let label = (o["label"] as? String) ?? ov
                    let detail = (o["description"] as? String) ?? ""
                    options.append(FormFieldOption(value: ov, label: label, detail: detail))
                }
            }
            out.append(FormFieldItem(key: key, type: type, title: title, detail: desc, required: required, placeholder: placeholder, custom: custom, url: url, options: options))
        }
        return out
    }

    func formWaitInfo(_ form: [String: Any], fallbackSid: String = "", now: Double) -> WaitInfo {
        let rawTitle = (form["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = shortText(rawTitle.isEmpty ? "回答提问" : rawTitle, 12)
        let fields = sanitizeFormFields(form["fields"])
        let labels = fields.map { $0.title.isEmpty ? $0.key : $0.title }.prefix(3)
        let detailParts = [shortText(rawTitle, 60), labels.isEmpty ? "" : "需填写：\(labels.joined(separator: "、"))"].filter { !$0.isEmpty }
        let formSid = (form["sessionID"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallbackSid
        return WaitInfo(
            kind: "form",
            label: "等你回答：\(title)",
            detail: detailParts.joined(separator: " · "),
            at: now,
            formId: (form["id"] as? String) ?? "",
            sessionID: formSid,
            title: rawTitle.isEmpty ? "回答提问" : rawTitle,
            fields: fields
        )
    }

    func setAwaiting(_ sid: String, _ info: WaitInfo) {
        let prev = awaitingInfo[sid]
        let same = prev != nil && (
            (info.kind == "permission" && !info.requestId.isEmpty && prev?.requestId == info.requestId) ||
            (info.kind == "form" && !info.formId.isEmpty && prev?.formId == info.formId)
        )
        var next = info
        if same, let prevAt = prev?.at, prevAt > 0 { next.at = prevAt }
        awaitingInfo.removeValue(forKey: sid)
        awaitingSessions.insert(sid)
        awaitingInfo[sid] = next
    }

    func clearAwaiting(_ sid: String) {
        awaitingSessions.remove(sid)
        awaitingInfo.removeValue(forKey: sid)
    }

    func latestWaitInfo() -> WaitInfo? {
        var best: WaitInfo?
        for sid in awaitingSessions {
            guard let info = awaitingInfo[sid] else { continue }
            if best == nil || info.at >= best!.at { best = info }
        }
        if let b = best { return b }
        return awaitingSessions.isEmpty ? nil : WaitInfo(kind: "permission", label: "等你确认…", detail: "", at: 0)
    }

    func isChildSession(_ sid: String) -> Bool {
        !(sessionsMeta[sid]?.parentID ?? "").isEmpty
    }

    func mainSessionId(_ sid: String) -> String {
        var cur = sid
        var depth = 0
        while depth < 8, let p = sessionsMeta[cur]?.parentID, !p.isEmpty {
            cur = p
            depth += 1
        }
        return cur
    }

    func reconcileJournalWithMeta() {
        let childIds = Set(sessionsMeta.filter { !$0.value.parentID.isEmpty }.map { $0.key })
        var changed = false
        let beforeCount = journal.sessions.count + journal.reports.count
        if !childIds.isEmpty {
            journal.sessions.removeAll { childIds.contains($0.id) || !(($0.parentId ?? "").isEmpty) }
            let journalChildIds = Set(journal.sessions.filter { childIds.contains($0.id) || !(($0.parentId ?? "").isEmpty) }.map { $0.id })
            journal.reports.removeAll { childIds.contains($0.sessionId) || journalChildIds.contains($0.sessionId) }
        }
        for i in journal.sessions.indices {
            if let meta = sessionsMeta[journal.sessions[i].id], !meta.parentID.isEmpty { continue }
            if let meta = sessionsMeta[journal.sessions[i].id],
               !meta.title.isEmpty, meta.title != "未命名会话",
               journal.sessions[i].title.isEmpty || journal.sessions[i].title == "未命名会话" || journal.sessions[i].title == "未命名对话" {
                journal.sessions[i].title = meta.title
                changed = true
            }
        }
        if journal.sessions.count + journal.reports.count != beforeCount { changed = true }
        if changed {
            journalRevision += 1
            saveJournal()
            updateWorkbenchSnapshot()
        }
    }

    func syncSessionsMeta() async {
        do {
            let obj = try await ocGet("/api/session?limit=100", timeout: 5)
            guard let root = obj as? [String: Any], let list = root["data"] as? [[String: Any]] else { return }
            var updated: [String: SessionMeta] = [:]
            for s in list {
                guard let id = s["id"] as? String else { continue }
                var meta = SessionMeta()
                meta.title = (s["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "未命名会话"
                meta.model = ((s["model"] as? [String: Any])?["id"] as? String) ?? ""
                meta.agent = (s["agent"] as? String) ?? ""
                meta.parentID = (s["parentID"] as? String) ?? ""
                updated[id] = meta
            }
            sessionsMeta = updated
            reconcileJournalWithMeta()
            markOk()
        } catch {
            // 元数据失败不单独判定离线
        }
    }

    func syncActive(force: Bool = false) async {
        do {
            let obj = try await ocGet("/api/session/active", timeout: 2.5)
            markOk()
            let root = obj as? [String: Any]
            let data = root?["data"] as? [String: Any] ?? [:]
            let activeIds = Set(data.keys)
            let now = nowSec()
            for sid in activeIds {
                // 5 秒轮询和 SSE 完成事件存在竞态：刚完成不久的会话不要再被过期快照塞回 running，
                // 否则下一轮会重复触发一次「完成」礼花
                if let doneAt = doneDedup[sid], now - doneAt < T_DEDUP { continue }
                pollCompletionPending.removeValue(forKey: sid)
                if !running.contains(sid) { completionRecords.removeValue(forKey: sid) }
                running.insert(sid)
                _ = ensureSig(sid)
                if !isChildSession(sid) && sessionGoal[sid] == nil { refreshGoalSoon(sid) }
            }
            let toRemove = running.filter { !activeIds.contains($0) }
            for sid in toRemove {
                running.remove(sid)
                clearAwaiting(sid)
                // 轮询只能说明会话离开了 active 集合，不能直接断言成功；留一点宽限期等 SSE 的权威结果
                pollCompletionPending[sid] = max(pollCompletionPending[sid] ?? 0, now + T_POLL_COMPLETION_GRACE)
            }
            // 轮询兜底：权限请求 / 表单提问挂起时，说明会话在等用户确认
            var waiting: [String: WaitInfo] = [:]
            if let pobj = try? await ocGet("/api/permission/request", timeout: 2.0) {
                let proot = pobj as? [String: Any]
                let plist = proot?["data"] as? [[String: Any]] ?? []
                for item in plist {
                    if let sid = item["sessionID"] as? String {
                        waiting[sid] = permissionWaitInfo(item, now: now)
                    }
                }
            }
            for sid in activeIds {
                if let fobj = try? await ocGet("/api/session/\(sid)/form", timeout: 2.0) {
                    let froot = fobj as? [String: Any]
                    let flist = froot?["data"] as? [[String: Any]] ?? []
                    for form in flist {
                        let fsid = (form["sessionID"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? sid
                        waiting[fsid] = formWaitInfo(form, fallbackSid: sid, now: now)
                    }
                }
            }
            let prevAwaiting = awaitingInfo
            awaitingSessions.removeAll()
            awaitingInfo.removeAll()
            for (sid, info) in waiting {
                var next = info
                if let p = prevAwaiting[sid], p.kind == info.kind,
                   ((info.kind == "permission" && !info.requestId.isEmpty && p.requestId == info.requestId) ||
                    (info.kind == "form" && !info.formId.isEmpty && p.formId == info.formId)),
                   p.at > 0 {
                    next.at = p.at
                }
                setAwaiting(sid, next)
            }
            lastSyncOk = now
            syncedOnce = true
            if force { publishState(force: true) }
        } catch {
            // 锁屏暂停时任务会被取消，取消不是连接失败
            if Task.isCancelled { return }
            if !sseConnected { markError(error) }
        }
    }

    let workTypes: Set<String> = [
        "session.reasoning.delta", "session.text.delta", "session.reasoning.started", "session.reasoning.ended", "session.step.started",
        "session.tool.input.started", "session.tool.called", "session.tool.success", "session.tool.failed",
        "session.execution.started", "session.execution.succeeded", "session.execution.failed",
        "session.execution.interrupted",
    ]

    func runEventStream() async {
        var backoff: UInt64 = 800_000_000
        while !Task.isCancelled {
            do {
                let server = try currentServer()
                guard let url = URL(string: server.url + "/api/event") else { return }
                var req = URLRequest(url: url)
                req.timeoutInterval = 3600
                req.setValue("text/event-stream", forHTTPHeaderField: "accept")
                req.setValue(authHeader(password: server.password), forHTTPHeaderField: "Authorization")
                let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                    throw NSError(domain: "OpenCode", code: (resp as? HTTPURLResponse)?.statusCode ?? -1)
                }
                sseConnected = true
                backoff = 800_000_000
                markOk()
                Task { @MainActor in await syncActive(force: true) }
                // OpenCode 的 SSE 每个事件是单行 JSON（data: {...}）。
                // 注意 AsyncLineSequence 会跳过空行，不能等空行再派发，否则事件全丢。
                for try await line in bytes.lines {
                    if line.hasPrefix("data:") {
                        let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                        if !payload.isEmpty { handleEventPayload(payload) }
                    }
                }
                sseConnected = false
            } catch {
                if Task.isCancelled { return }
                if !sseConnected { markError(error) }
                sseConnected = false
            }
            if Task.isCancelled { return }
            try? await Task.sleep(nanoseconds: backoff)
            backoff = min(5_000_000_000, backoff * 3 / 2)
        }
    }

    func handleEventPayload(_ payload: String) {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        if type == "server.connected" {
            sseConnected = true
            markOk()
            Task { @MainActor in await syncActive(force: true) }
            return
        }
        let d = obj["data"] as? [String: Any] ?? [:]
        let now = nowSec()
        // 需要用户确认/回答的事件：单独处理，不走普通工作事件
        if type == "permission.asked" {
            if let sid = d["sessionID"] as? String {
                setAwaiting(sid, permissionWaitInfo(d, now: now))
                running.insert(sid)
                _ = ensureSig(sid)
                lastAnyActivity = now
                updateLastActive(sid)
                publishState(force: true)
            }
            return
        }
        if type == "form.created" {
            let form = d["form"] as? [String: Any] ?? [:]
            let sid = (form["sessionID"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (d["sessionID"] as? String)
            if let sid = sid {
                setAwaiting(sid, formWaitInfo(form, fallbackSid: sid, now: now))
                running.insert(sid)
                _ = ensureSig(sid)
                lastAnyActivity = now
                updateLastActive(sid)
                publishState(force: true)
            }
            return
        }
        if type == "permission.replied" {
            if let sid = d["sessionID"] as? String {
                let info = awaitingInfo[sid]
                let rid = (d["requestID"] as? String) ?? ""
                if info == nil || info?.kind != "permission" || rid.isEmpty || info?.requestId == rid { clearAwaiting(sid) }
                publishState(force: true)
            }
            return
        }
        if type == "form.replied" || type == "form.cancelled" {
            let form = d["form"] as? [String: Any]
            let sid = (d["sessionID"] as? String) ?? (form?["sessionID"] as? String)
            if let sid = sid {
                let info = awaitingInfo[sid]
                let fid = (d["formID"] as? String) ?? (d["formId"] as? String) ?? (d["id"] as? String) ?? (form?["id"] as? String) ?? ""
                if info == nil || info?.kind != "form" || fid.isEmpty || info?.formId == fid { clearAwaiting(sid) }
                publishState(force: true)
            }
            return
        }
        guard workTypes.contains(type) else { return }
        guard let sid = d["sessionID"] as? String else { return }
        if type == "session.execution.started" {
            let wasRunning = running.contains(sid)
            running.insert(sid)
            let s = ensureSig(sid)
            if !wasRunning {
                doneDedup.removeValue(forKey: sid)
                pollCompletionPending.removeValue(forKey: sid)
                completionRecords.removeValue(forKey: sid)
                s.startedAt = now
                s.openTools.removeAll()
                s.toolOpen = 0
                s.lastToolName = nil
                sessionSteps.removeValue(forKey: sid)
                pendingFailureDetail.removeValue(forKey: sid)
                sessionFailures.removeValue(forKey: sid)
                if !isChildSession(sid) { refreshGoalSoon(sid, force: true) }
            }
            lastAnyActivity = now
            updateLastActive(sid)
            return
        }
        if type == "session.execution.succeeded" || type == "session.execution.failed" {
            let ok = type == "session.execution.succeeded"
            let wasActive = running.contains(sid) || sigs[sid] != nil
            if ok {
                pendingFailureDetail.removeValue(forKey: sid)
            } else {
                let errText = extractErrorDetail(d["error"])
                if !errText.isEmpty { pendingFailureDetail[sid] = errText }
            }
            running.remove(sid)
            clearAwaiting(sid)
            pollCompletionPending.removeValue(forKey: sid)
            if wasActive || !ok {
                if !isChildSession(sid) { updateLastActive(sid) }
                onCompletion(sid: sid, ok: ok, now: now, source: .sse)
            }
            return
        }
        if type == "session.execution.interrupted" {
            running.remove(sid)
            clearAwaiting(sid)
            sigs.removeValue(forKey: sid)
            toolStats.removeValue(forKey: sid)
            sessionSteps.removeValue(forKey: sid)
            pendingFailureDetail.removeValue(forKey: sid)
            sessionFailures.removeValue(forKey: sid)
            publishState(force: true)
            return
        }
        let wasRunning = running.contains(sid)
        running.insert(sid)
        let s = ensureSig(sid)
        if !wasRunning {
            s.startedAt = now
            s.openTools.removeAll()
            s.toolOpen = 0
            s.lastToolName = nil
            sessionSteps.removeValue(forKey: sid)
            pendingFailureDetail.removeValue(forKey: sid)
            sessionFailures.removeValue(forKey: sid)
            pollCompletionPending.removeValue(forKey: sid)
            completionRecords.removeValue(forKey: sid)
        }
        lastAnyActivity = now
        updateLastActive(sid)
        switch type {
        case "session.reasoning.started", "session.step.started", "session.reasoning.delta", "session.text.delta", "session.reasoning.ended":
            s.lastDelta = now
        case "session.tool.input.started":
            let name = (d["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "tool"
            let id = (d["id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "anon-\(now)-\(s.openTools.count)"
            s.openTools.append(OpenTool(id: id, name: name))
            s.toolOpen = s.openTools.count
            s.lastToolName = name
            var list = toolStats[sid] ?? []
            list.append(ToolEvent(name: name, at: now, id: id))
            toolStats[sid] = Array(list.suffix(30))
            var steps = sessionSteps[sid] ?? []
            steps.append(StepEvent(id: id, name: name, detail: "", at: now, status: "open"))
            sessionSteps[sid] = Array(steps.suffix(6))
        case "session.tool.called":
            let id = d["id"] as? String ?? ""
            if let idx = s.openTools.firstIndex(where: { $0.id == id }) {
                let target = effectiveToolName(s.openTools[idx].name, d["input"])
                let detail = toolInputDetail(target, d["input"])
                if target != s.openTools[idx].name {
                    s.openTools[idx].name = target
                    if idx == s.openTools.count - 1 { s.lastToolName = target }
                }
                s.openTools[idx].detail = detail
                if var list = toolStats[sid], let li = list.lastIndex(where: { $0.id == id }) {
                    list[li].name = target
                    list[li].detail = detail
                    toolStats[sid] = list
                }
                if var steps = sessionSteps[sid], let si = steps.lastIndex(where: { $0.id == id }) {
                    steps[si].name = target
                    steps[si].detail = detail
                    sessionSteps[sid] = steps
                }
                if ["todowrite", "todo", "todo_write", "plan"].contains(normTool(target)),
                   let items = parsePlanInput(d["input"]), !items.isEmpty {
                    sessionPlans[sid] = PlanRecord(items: items, at: now)
                }
            }
        case "session.tool.success", "session.tool.failed":
            let ok = type == "session.tool.success"
            let id = d["id"] as? String ?? ""
            var removed: OpenTool?
            if let idx = s.openTools.firstIndex(where: { $0.id == id }) {
                removed = s.openTools.remove(at: idx)
            } else if !s.openTools.isEmpty {
                removed = s.openTools.removeLast()
            }
            if let r = removed { s.lastToolName = r.name }
            s.toolOpen = s.openTools.count
            s.lastToolEnd = now
            if var steps = sessionSteps[sid] {
                if let si = steps.lastIndex(where: { $0.id == id }) ?? steps.lastIndex(where: { $0.status == "open" }) {
                    steps[si].status = ok ? "done" : "failed"
                    steps[si].at = now
                    sessionSteps[sid] = steps
                }
            }
            if !ok {
                let errText = extractErrorDetail(d["error"])
                if !errText.isEmpty { pendingFailureDetail[sid] = errText }
                var fails = sessionFailures[sid] ?? []
                fails.append(now)
                sessionFailures[sid] = Array(fails.suffix(12))
            }
        default:
            break
        }
        // 流式逐字事件只更新时间戳，交给 0.25s tick 统一刷新，避免主线程高频重算状态
        if type == "session.reasoning.delta" || type == "session.text.delta" { return }
        // 一轮思考结束：把助手刚想完的思路交给桌宠，压成一句"接下来打算怎么做"显性显示
        if type == "session.reasoning.ended" {
            let reasoning = (d["text"] as? String) ?? ""
            if !reasoning.isEmpty, !isChildSession(sid) {
                talker.noteReasoningEnded(text: reasoning)
            }
            return
        }
        publishState()
    }

    func updateLastActive(_ sid: String) {
        if isChildSession(sid) { return }
        if lastActiveSid != sid {
            lastActiveSid = sid
        }
        let m = metaFor(sid)
        lastActiveTitle = m.title
        lastActiveModel = m.model
    }

    func ensureSig(_ sid: String) -> Sig {
        if let s = sigs[sid] { return s }
        let s = Sig()
        sigs[sid] = s
        return s
    }

    func metaFor(_ sid: String) -> SessionMeta {
        sessionsMeta[sid] ?? SessionMeta()
    }

    /// 干活中图标区：只取“当前确实在执行工具”的会话。
    /// 工具正在执行时用打开的工具名；刚结束 2.5 秒内保留收尾图标；思考中的会话不出图标。
    func activeTasks(_ actives: [(sid: String, title: String, model: String, agent: String, at: Double)]) -> [ActiveTaskInfo] {
        let now = nowSec()
        var out: [ActiveTaskInfo] = []
        for s in actives {
            guard let sig = sigs[s.sid] else { continue }
            let working = sig.toolOpen > 0 || (sig.lastToolEnd > 0 && now - sig.lastToolEnd < T_HOLD_WORKING)
            if !working { continue }
            let open = sig.openTools.last
            guard let key = open?.name ?? sig.lastToolName else { continue }
            let cnt = open == nil ? 1 : sig.openTools.filter { $0.name == key }.count
            out.append(ActiveTaskInfo(toolKey: key, toolCount: max(1, cnt), title: s.title.isEmpty ? "未命名会话" : s.title))
        }
        return out
    }

    /// 最近一次执行的工具原始名（用于气泡图标映射）
    func latestToolName() -> String? {
        let now = nowSec()
        var best: (Double, String)?
        for (_, list) in toolStats {
            guard let last = list.last, now - last.at <= 90 else { continue }
            if best == nil || last.at > best!.0 { best = (last.at, last.name) }
        }
        return best?.1
    }

    func toolLine() -> String? {
        let now = nowSec()
        var bestSid: String?
        var latest = -Double.infinity
        for (sid, list) in toolStats {
            guard let last = list.last?.at else { continue }
            if last > latest {
                latest = last
                bestSid = sid
            }
        }
        guard let sid = bestSid, now - latest <= 90 else { return nil }
        let list = (toolStats[sid] ?? []).filter { now - $0.at <= 90 }
        if list.isEmpty { return nil }
        var counts: [String: Int] = [:]
        var order: [String] = []
        for e in list {
            if counts[e.name] == nil { order.append(e.name) }
            counts[e.name, default: 0] += 1
        }
        return order.prefix(3).map { name in
            let c = counts[name] ?? 1
            let label = toolDisplayLabel(name)
            return c > 1 ? "\(label)×\(c)" : label
        }.joined(separator: "、")
    }

    // MARK: - 状态机
    func activeSessionList() -> [(sid: String, title: String, model: String, agent: String, at: Double)] {
        // 子代理会话挂在父会话下，不算作独立对话
        let top = running.filter { !isChildSession($0) }
        let ids = top.isEmpty ? Array(running) : Array(top)
        return ids.map { sid -> (String, String, String, String, Double) in
            let m = metaFor(sid)
            let s = sigs[sid]
            return (sid, m.title, m.model, m.agent, max(s?.lastDelta ?? 0, s?.lastToolEnd ?? 0))
        }.sorted { $0.4 > $1.4 }
    }

    func skinForModel(_ model: String) -> String? {
        let m = model.lowercased()
        if m.isEmpty { return nil }
        if m.contains("claude") || m.contains("anthropic") || m.contains("sonnet") || m.contains("opus") || m.contains("haiku") { return "claude" }
        if m.contains("gemini") || m.contains("google") { return "gemini" }
        if m.contains("gpt") || m.contains("openai") || m.contains("codex") || m.contains("chatgpt") || m.range(of: "(^|[-_/])o[134]($|[-_])", options: .regularExpression) != nil { return "gpt" }
        if m.contains("deepseek") || m.contains("dsh") { return "deepseek" }
        return nil
    }

    func activeModelsFor(_ actives: [(sid: String, title: String, model: String, agent: String, at: Double)]) -> [ActiveModelInfo] {
        var out: [ActiveModelInfo] = []
        for s in actives {
            let mapped = skinForModel(s.model)
            let skinId = mapped ?? effectiveSkinId
            let def = skinTable[skinId] ?? skinTable["deepseek"]!
            if let idx = out.firstIndex(where: { $0.skinId == skinId }) {
                out[idx].count += 1
                if out[idx].model.isEmpty && !s.model.isEmpty { out[idx].model = s.model }
            } else {
                out.append(ActiveModelInfo(skinId: skinId, label: def.label, modelLabel: def.modelLabel, model: s.model, count: 1))
            }
        }
        return out
    }

    func updateEffectiveSkin(now: Double) {
        var target: String
        if config.skinMode == "fixed" {
            target = manifest.skins[config.skinId] != nil ? config.skinId : "deepseek"
            if target != effectiveSkinId {
                effectiveSkinId = target
                pendingSkin = nil
                pendingSkinSince = 0
            }
            return
        }
        let actives = activeSessionList()
        if let top = actives.first, let mapped = skinForModel(top.model), manifest.skins[mapped] != nil {
            target = mapped
        } else {
            target = effectiveSkinId
        }
        if target == effectiveSkinId {
            pendingSkin = nil
            return
        }
        if pendingSkin != target {
            pendingSkin = target
            pendingSkinSince = now
            return
        }
        if now - pendingSkinSince >= T_SKIN_DEBOUNCE {
            effectiveSkinId = target
            pendingSkin = nil
            pendingSkinSince = 0
        }
    }

    func derivedTier(_ sid: String, now: Double) -> Mood? {
        guard let s = sigs[sid] else { return nil }
        if s.toolOpen > 0 || now - s.lastToolEnd < T_HOLD_WORKING { return .working }
        if now - s.lastDelta < T_TAIL_THINKING { return .thinking }
        if now - s.lastToolEnd < T_RESULT_MAX { return .result }
        return nil
    }

    func computeTarget(now: Double) -> Mood? {
        // 等你确认优先级最高：只要有会话挂着权限/提问，就显示等你确认
        if !awaitingSessions.isEmpty { return .waiting }
        var best: Mood?
        for sid in running {
            guard let d = derivedTier(sid, now: now) else { continue }
            if d == .working { return .working }
            if d == .thinking { best = .thinking }
            else if d == .result && best != .thinking { best = .result }
        }
        if let b = best { return b }
        if !running.isEmpty {
            return .thinking
        }
        return nil
    }

    func onCompletion(sid: String, ok: Bool, now: Double, source: CompletionSource = .sse) {
        let isCorrection = source == .sse && !ok && (completionRecords[sid]?.ok == true)
        if !isCorrection {
            if let rec = completionRecords[sid] {
                // 同一轮已经收过结果（相同结果或已明确失败），不再重复触发
                if rec.ok == ok || rec.ok == false { return }
                return
            }
            if now - (doneDedup[sid] ?? -1e9) < T_DEDUP { return }
        }
        completionRecords[sid] = (ok: ok, at: now)
        doneDedup[sid] = now
        pollCompletionPending.removeValue(forKey: sid)
        let meta = metaFor(sid)
        if !isChildSession(sid) && (sid == lastActiveSid || running.isEmpty) {
            lastActiveTitle = meta.title
            lastActiveModel = meta.model
        }
        if !isChildSession(sid) {
            let s = sigs[sid]
            let steps = sessionSteps[sid] ?? []
            let durationMs = (s?.startedAt ?? 0) > 0 ? max(0, (now - (s?.startedAt ?? now)) * 1000) : 0
            let skin = skinForModel(meta.model) ?? effectiveSkinId
            let title = meta.title.isEmpty ? (lastActiveTitle.isEmpty ? "未命名对话" : lastActiveTitle) : meta.title
            let failureDetail = ok ? "" : (pendingFailureDetail[sid] ?? "执行失败")
            lastResult = CompletionNoticeItem(
                id: "\(sid):\(Int(now * 1000))",
                kind: ok ? "success" : "error",
                sessionTitle: title,
                skinId: skin,
                at: now,
                durationMs: durationMs,
                steps: steps.count,
                detail: failureDetail
            )
            recordCompletionInJournal(sid: sid, ok: ok, title: title, model: meta.model, skin: skin,
                                     durationMs: durationMs, steps: steps.count, detail: failureDetail, now: now)
        }
        pendingFailureDetail.removeValue(forKey: sid)
        sessionSteps.removeValue(forKey: sid)
        if running.isEmpty && atomic == nil {
            atomic = (kind: ok ? .success : .error, start: now, sid: sid)
            curTier = nil
            cand = nil
            pending = nil
            clipStart = now
        }
    }

    func buildWaitingItems(now: Double) -> [PendingWaitItem] {
        var items: [PendingWaitItem] = []
        for (sid, info) in awaitingInfo {
            let meta = metaFor(sid)
            let skin = skinForModel(meta.model) ?? effectiveSkinId
            let sessionTitle = meta.title.isEmpty ? (lastActiveTitle.isEmpty ? "未命名对话" : lastActiveTitle) : meta.title
            let itemId = info.kind == "form" ? "f:\((info.formId.isEmpty ? sid : info.formId))" : "p:\((info.requestId.isEmpty ? sid : info.requestId))"
            items.append(PendingWaitItem(
                id: itemId,
                kind: info.kind == "form" ? "question" : "permission",
                sessionId: sid,
                requestId: info.requestId,
                formId: info.formId,
                sessionTitle: sessionTitle,
                skinId: skin,
                at: info.at > 0 ? info.at : now,
                actionLabel: info.actionLabel,
                resources: info.resources,
                message: info.message,
                title: info.title,
                fields: info.fields
            ))
        }
        return items.sorted { $0.at < $1.at }
    }

    func buildSessionProgress(_ actives: [(sid: String, title: String, model: String, agent: String, at: Double)], now: Double) -> [ActiveSessionProgress] {
        return actives.prefix(5).map { item in
            let sid = item.sid
            let sg = sigs[sid]
            let waitInfo = awaitingInfo[sid]
            let tier: Mood = awaitingSessions.contains(sid) ? .waiting : (derivedTier(sid, now: now) ?? .thinking)
            let skin = skinForModel(item.model) ?? effectiveSkinId
            let doneSteps: [SessionStepInfo] = (sessionSteps[sid] ?? [])
                .filter { $0.status != "open" }
                .suffix(2)
                .enumerated()
                .map { idx, e in
                    SessionStepInfo(
                        id: "\(e.id)-done-\(idx)",
                        state: "done",
                        name: e.name,
                        label: toolDisplayLabel(e.name),
                        detail: e.detail,
                        mono: !e.detail.isEmpty,
                        failed: e.status == "failed",
                        colorHex: "#5fbf9c"
                    )
                }
            let activeStep: SessionStepInfo
            if let w = waitInfo, tier == .waiting {
                if w.kind == "permission" {
                    let res = w.resources.first ?? ""
                    activeStep = SessionStepInfo(
                        id: "active-wait", state: "active", name: "await-confirm", label: "等你确认",
                        detail: [w.actionLabel, res].filter { !$0.isEmpty }.joined(separator: " "),
                        mono: !res.isEmpty, colorHex: "#e9b949"
                    )
                } else {
                    activeStep = SessionStepInfo(
                        id: "active-wait", state: "active", name: "await-answer", label: "等你回答",
                        detail: w.title.isEmpty ? "回答提问" : w.title,
                        mono: false, colorHex: "#e9b949"
                    )
                }
            } else if let open = sg?.openTools.last {
                activeStep = SessionStepInfo(
                    id: "active-tool-\(open.id)", state: "active", name: open.name, label: toolDisplayLabel(open.name),
                    detail: open.detail, mono: !open.detail.isEmpty, colorHex: "#5fbf9c"
                )
            } else if tier == .result {
                activeStep = SessionStepInfo(id: "active-result", state: "active", name: "result", label: "整理中", detail: "", mono: false, colorHex: "#5fbf9c")
            } else if tier == .working {
                activeStep = SessionStepInfo(id: "active-working", state: "active", name: "working", label: "干活中", detail: "", mono: false, colorHex: "#5fbf9c")
            } else {
                activeStep = SessionStepInfo(id: "active-thinking", state: "active", name: "thinking", label: "思考中", detail: "", mono: false, colorHex: "#9a82d6")
            }
            let statusLabel: String
            if let w = waitInfo, tier == .waiting {
                statusLabel = w.kind == "form" ? "等你回答" : "等你确认"
            } else {
                switch tier {
                case .working: statusLabel = "干活中"
                case .thinking: statusLabel = "思考中"
                case .result: statusLabel = "整理中"
                default: statusLabel = "等你"
                }
            }
            return ActiveSessionProgress(
                id: sid,
                title: item.title.isEmpty ? "未命名对话" : item.title,
                model: item.model,
                agent: item.agent,
                skinId: skin,
                status: tier == .waiting ? "waiting" : tier.rawValue,
                statusLabel: statusLabel,
                startedAt: sg?.startedAt ?? now,
                steps: doneSteps + [activeStep]
            )
        }
    }

    func visibleNotice(now: Double) -> CompletionNoticeItem? {
        guard let n = lastResult else { return nil }
        if dismissedResultIds.contains(n.id) { return nil }
        if now - n.at > 15 * 60 { return nil }
        return n
    }

    // MARK: - 桌宠说话：任务近况

    /// 异步刷新某会话的"最近一次有实质内容的用户输入"，失败或超时就保留上一次的结果
    private func refreshGoalSoon(_ sid: String, force: Bool = false) {
        if goalFetching.contains(sid) { return }
        let now = nowSec()
        if !force, now - (goalFetchAt[sid] ?? -1e9) < 10 { return }
        goalFetchAt[sid] = now
        goalFetching.insert(sid)
        Task { @MainActor in
            defer { self.goalFetching.remove(sid) }
            guard let obj = try? await self.ocGet("/api/session/\(self.encPath(sid))/message?limit=12&order=desc", timeout: 3) else { return }
            let root = obj as? [String: Any]
            let list = root?["data"] as? [[String: Any]] ?? []
            var fallback: String?
            for m in list where (m["type"] as? String) == "user" {
                let raw = (m["text"] as? String) ?? ""
                let cleaned = self.normalizeGoalText(raw)
                if cleaned.isEmpty { continue }
                if fallback == nil { fallback = cleaned }
                if self.isMeaningfulGoal(cleaned) {
                    self.sessionGoal[sid] = (cleaned, nowSec())
                    return
                }
            }
            if let f = fallback { self.sessionGoal[sid] = (f, nowSec()) }
        }
    }

    private func normalizeGoalText(_ raw: String) -> String {
        var t = raw.replacingOccurrences(of: "```", with: " ")
        t = t.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return shortText(t, 90)
    }

    /// 过滤掉"继续 / 好的 / 开干"这类没有任务信息的简短回复
    private func isMeaningfulGoal(_ text: String) -> Bool {
        let stripped = text.components(separatedBy: CharacterSet.punctuationCharacters.union(.symbols).union(.whitespacesAndNewlines)).joined()
        if stripped.count < 6 { return false }
        var rest = stripped.lowercased()
        for w in ["继续吧", "继续", "好的", "可以", "开干", "开始吧", "没问题", "这个我看下", "我看下", "知道了", "收到", "嗯嗯", "ok", "行", "嗯"] {
            rest = rest.replacingOccurrences(of: w, with: "")
        }
        return rest.count >= 4
    }

    /// 从待办工具的参数里提取计划（只保留每条内容的前 26 个字和完成状态）
    func parsePlanInput(_ input: Any?) -> [PlanStep]? {
        guard let dict = input as? [String: Any] else { return nil }
        let raw = (dict["todos"] as? [[String: Any]]) ?? (dict["items"] as? [[String: Any]]) ?? []
        guard !raw.isEmpty else { return nil }
        var out: [PlanStep] = []
        for item in raw.prefix(8) {
            let text = (item["content"] as? String) ?? (item["title"] as? String) ?? (item["text"] as? String) ?? ""
            let cleaned = shortText(text, 26)
            if cleaned.isEmpty { continue }
            let status = (item["status"] as? String ?? "").lowercased()
            let done = (item["completed"] as? Bool) == true || status == "completed" || status == "done" || status == "cancelled"
            out.append(PlanStep(text: cleaned, done: done))
        }
        return out
    }

    /// 把工具参数里的路径 / 长命令缩成一个短对象名（只留最后一段）
    private func prettyTarget(_ detail: String) -> String {
        let t = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        let noQuery = t.components(separatedBy: CharacterSet(charactersIn: " ?#")).first ?? t
        let base = (noQuery as NSString).lastPathComponent
        return shortText(base.isEmpty ? t : base, 26)
    }

    /// 只吃不发：给说话导演准备一份任务近况（标题、工具、文件名、待办、耗时、失败次数）
    func buildSpeechSnapshot() -> SpeechSnapshot? {
        let now = nowSec()
        let mood = currentMood
        var snap = SpeechSnapshot()
        snap.mood = mood
        snap.skinId = effectiveSkinId
        snap.sessionCount = running.count

        if (mood == .success || mood == .error), let r = lastResult, now - r.at < 10 {
            snap.title = r.sessionTitle
            snap.elapsed = r.durationMs / 1000
            snap.stepCount = r.steps
            snap.errorDetail = r.detail
            if mood == .error { snap.failures = 1 }
            snap.sessionId = lastActiveSid ?? ""
            if let sid = lastActiveSid { snap.goal = sessionGoal[sid]?.text ?? "" }
            return snap
        }

        var sid: String?
        if mood == .waiting, let w = latestWaitInfo() {
            sid = awaitingInfo.first(where: { $0.value.sessionID == w.sessionID })?.key ?? awaitingInfo.keys.first
        }
        if sid == nil, let last = lastActiveSid, running.contains(last) || awaitingSessions.contains(last) { sid = last }
        if sid == nil { sid = running.first(where: { !isChildSession($0) }) ?? awaitingSessions.first(where: { !isChildSession($0) }) ?? lastActiveSid ?? running.first }
        if let s = sid, isChildSession(s) { sid = mainSessionId(s) }
        guard let sid = sid else { return snap }
        snap.sessionId = sid
        let meta = metaFor(sid)
        snap.title = meta.title == "未命名会话" ? lastActiveTitle : meta.title
        snap.goal = sessionGoal[sid]?.text ?? ""
        if !isChildSession(sid), snap.goal.isEmpty { refreshGoalSoon(sid) }
        if let sg = sigs[sid] {
            snap.runStartedAt = sg.startedAt
            snap.elapsed = max(0, now - sg.startedAt)
            let tools = (toolStats[sid] ?? []).filter { now - $0.at <= 300 && !$0.name.isEmpty }
            snap.stepCount = tools.count
            let open = sg.openTools.last
            let lastTool = open ?? tools.last.map { OpenTool(id: $0.id, name: $0.name, detail: $0.detail) }
            if let t = lastTool, !t.name.isEmpty {
                snap.toolLabel = toolDisplayLabel(t.name)
                let detail = t.detail.isEmpty ? (tools.last?.detail ?? "") : t.detail
                snap.target = prettyTarget(detail)
            }
            snap.failures = (sessionFailures[sid] ?? []).filter { now - $0 <= 120 }.count
            let editTools: Set<String> = ["edit", "write", "apply_patch", "patch", "multiedit", "replace", "edit_file", "write_file"]
            var counts: [String: Int] = [:]
            for t in tools where now - t.at <= 180 && editTools.contains(normTool(t.name)) && !t.detail.isEmpty {
                let key = prettyTarget(t.detail)
                if !key.isEmpty { counts[key, default: 0] += 1 }
            }
            if let best = counts.max(by: { $0.value < $1.value }), best.value >= 2 {
                snap.repeatTarget = best.key
                snap.repeatCount = best.value
            }
        } else {
            snap.runStartedAt = moodSince
            snap.elapsed = max(0, now - moodSince)
        }
        if let rec = sessionPlans[sid], now - rec.at <= 1800 { snap.plan = rec.items }
        if let w = awaitingInfo[sid] {
            snap.waitKind = w.kind
            snap.waitAction = w.actionLabel.isEmpty ? w.label : w.actionLabel
            snap.waitResource = prettyTarget(w.resources.first ?? w.title)
            snap.waitMessage = w.message
        }
        snap.errorDetail = pendingFailureDetail[sid] ?? ""
        return snap
    }

    func buildState(now: Double) -> RuntimeState {
        #if PREVIEW
        if let demo = PreviewSupport.runtimeState(now: now) { return demo }
        #endif
        updateEffectiveSkin(now: now)
        let offline = connectErrors >= 2 && !sseConnected
        var mood: Mood = .connecting
        if offline { mood = .offline }
        else if let a = atomic { mood = a.kind }
        else if let c = curTier { mood = c }
        else if syncedOnce { mood = .idle }

        let busyMoods: Set<Mood> = [.working, .thinking, .result, .waiting]
        if mood != currentMood {
            let wasBusy = busyMoods.contains(currentMood)
            let isBusy = busyMoods.contains(mood)
            currentMood = mood
            // 同一次连续运行里切换阶段（干活↔思考↔整理↔等待）不重置计时，真正进入新一轮才重新开始
            if isBusy && !wasBusy { moodSince = now }
        }
        let actives = activeSessionList()
        let activeModels = activeModelsFor(actives)
        let top = actives.first(where: { $0.sid == lastActiveSid }) ?? actives.first
        let title = top?.title ?? lastActiveTitle
        let model = top?.model ?? lastActiveModel
        let tool = mood == .working ? toolLine() : nil
        let toolKey = mood == .working ? latestToolName() : nil
        let tasks = mood == .working ? activeTasks(actives) : []
        let wait = mood == .waiting ? latestWaitInfo() : nil
        let sessions = actives.prefix(4).map { SessionInfoItem(title: $0.title, model: $0.model, agent: $0.agent) }
        let waitingItems = buildWaitingItems(now: now)
        let progressSessions = buildSessionProgress(actives, now: now)
        let notice = visibleNotice(now: now)
        let base = RuntimeState(
            mood: mood, count: actives.count, title: title, model: model, tool: tool, toolKey: toolKey, tasks: tasks,
            activeModels: activeModels, skinId: effectiveSkinId, skinMode: config.skinMode,
            scale: config.scale, bubbleOpacity: config.bubbleOpacity,
            glowIntensity: config.glowIntensity, glowRadius: config.glowRadius,
            glowEnabled: config.glowEnabled, lowFrameRate: config.lowFrameRate, simpleShadow: config.simpleShadow,
            since: moodSince, error: offline ? (offlineError ?? "连接失败") : nil, now: now,
            waitLabel: wait?.label ?? "", waitDetail: wait?.detail ?? "", sessions: Array(sessions),
            waitingItems: waitingItems, progressSessions: progressSessions, notice: notice,
            speech: (now < mutedUntil || now < snoozedUntil) ? nil : speechLine
        )
        return base
    }

    @objc func tick() {
        let now = nowSec()
        let duePoll = pollCompletionPending.filter { now >= $0.value }.map(\.key)
        for sid in duePoll {
            pollCompletionPending.removeValue(forKey: sid)
            onCompletion(sid: sid, ok: true, now: now, source: .pollInferred)
        }
        completionRecords = completionRecords.filter { now - $0.value.at <= 3600 }
        pollCompletionPending = pollCompletionPending.filter { $0.value >= now - 1 }
        for sid in sigs.keys where !running.contains(sid) { sigs.removeValue(forKey: sid) }
        for sid in sessionSteps.keys where !running.contains(sid) && !awaitingSessions.contains(sid) { sessionSteps.removeValue(forKey: sid) }
        for (sid, list) in toolStats {
            let kept = list.filter { now - $0.at <= 90 }
            if kept.isEmpty { toolStats.removeValue(forKey: sid) } else { toolStats[sid] = kept }
        }
        doneDedup = doneDedup.filter { now - $0.value <= 60 }
        for (sid, list) in sessionFailures {
            let kept = list.filter { now - $0 <= 300 }
            if kept.isEmpty { sessionFailures.removeValue(forKey: sid) } else { sessionFailures[sid] = kept }
        }
        sessionPlans = sessionPlans.filter { sid, rec in now - rec.at <= 1800 || running.contains(sid) || awaitingSessions.contains(sid) }
        if sessionPlans.count > 60 { sessionPlans.removeAll() }
        sessionGoal = sessionGoal.filter { sid, rec in now - rec.at <= 7200 || running.contains(sid) }
        if sessionGoal.count > 80 { sessionGoal.removeAll() }

        if let a = atomic {
            if now - a.start < T_ATOMIC {
                publishState()
                return
            }
            atomic = nil
            curTier = nil
            cand = nil
            candSince = 0
            pending = nil
            clipStart = now
            publishState(force: true)
            return
        }

        let target = computeTarget(now: now)
        if target != cand {
            cand = target
            candSince = now
            pending = nil
        }
        guard let target = cand else {
            if curTier != nil {
                curTier = nil
                publishState(force: true)
            } else {
                publishState()
            }
            return
        }
        if now - candSince >= T_STABLE { pending = target }
        guard let pend = pending, pend != curTier else {
            publishState()
            return
        }
        if curTier == nil {
            curTier = pend
            pending = nil
            clipStart = now
            publishState(force: true)
            return
        }
        // 开始跑工具时优先立刻切到“干活中”，不用等满 DWELL
        if pend == .working || pend == .waiting {
            curTier = pend
            pending = nil
            clipStart = now
            publishState(force: true)
            return
        }
        if now - clipStart < T_DWELL { return }
        if now - candSince - T_STABLE >= T_FORCE_AFTER {
            curTier = pend
            pending = nil
            clipStart = now
            publishState(force: true)
        }
    }

    func publishState(force: Bool = false) {
        guard !isSystemSuspended else { return }
        let now = nowSec()
        let st = buildState(now: now)
        let modelsKey = st.activeModels.map { "\($0.skinId):\($0.count)" }.joined(separator: ",")
        let waitKey = st.waitingItems.map { "\($0.id):\($0.at)" }.joined(separator: ",")
        let sessionsKey = st.progressSessions.map { s in
            "\(s.id):\(s.status):\(s.statusLabel):" + s.steps.map { "\($0.state):\($0.name):\($0.label):\($0.detail)" }.joined(separator: ",")
        }.joined(separator: ";")
        let noticeKey = st.notice?.id ?? ""
        let speechKey = st.speech.map { "\($0.id)" } ?? ""
        let key = "\(st.mood.rawValue)|\(st.count)|\(st.title)|\(st.model)|\(st.tool ?? "")|\(modelsKey)|\(st.skinId)|\(st.skinMode)|\(st.scale)|\(st.since)|\(st.error ?? "")|\(waitKey)|\(sessionsKey)|\(noticeKey)|\(speechKey)|\(st.glowEnabled)|\(st.lowFrameRate)|\(st.simpleShadow)"
        if force || key != lastPublishKey || now - lastPublishAt > 1.0 {
            lastPublishKey = key
            lastPublishAt = now
            lastState = st
            if autoHidden && Self.activeMoods.contains(st.mood) {
                wakeFromHibernate(manual: false)
            }
            // 拖拽中只保移动流畅：气泡、字幕等状态刷新等松手后再补；休眠隐藏时也不要启动隐藏窗口里的视频
            if !autoHidden && !petView.dragging {
                petView.apply(state: st, manifest: manifest)
            }
            refreshTray(state: st)
            updateSettingsSnapshot(state: st)
            syncJournal(st: st, now: now)
            updateWorkbenchSnapshot(st: st, now: now)
            if st.mood == .idle || st.mood == .connecting || st.mood == .offline {
                scheduleIdleLife(state: st)
            } else {
                cancelIdleLife()
            }
            talker.observe(state: st, now: now)
        }
    }

    static let activeMoods: Set<Mood> = [.working, .thinking, .result, .waiting, .success, .error]

    // MARK: - 待机动作 / 睡眠 / 休眠退场
    func cancelIdleLife() {
        sleepWorkItem?.cancel()
        sleepWorkItem = nil
        rollWorkItem?.cancel()
        rollWorkItem = nil
        hibernateWorkItem?.cancel()
        hibernateWorkItem = nil
        sleepStarted = false
    }

    func scheduleIdleLife(state st: RuntimeState) {
        guard st.mood == .idle, !autoHidden, config.petVisible else { return }
        if !sleepStarted, rollWorkItem == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.rollWorkItem = nil
                guard let cur = self.lastState, cur.mood == .idle, !self.sleepStarted, !self.petView.dragging else { return }
                self.playRandomIdleAction()
                self.scheduleIdleLife(state: cur)
            }
            rollWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 9...17), execute: work)
        }
        if !sleepStarted, sleepWorkItem == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.sleepWorkItem = nil
                guard let cur = self.lastState, cur.mood == .idle, !self.petView.dragging, self.config.petVisible, let def = self.manifest.skins[self.effectiveSkinId] else { return }
                self.sleepStarted = true
                // 旧版低清「睡觉-开始 / 睡觉-起来」素材已废弃，直接进入高清「沙发打瞌睡」循环
                self.playClip(def.clips.sleep ?? def.clips.idle, loop: true, onEnded: nil)
            }
            sleepWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: work)
        }
        if hibernateWorkItem == nil, config.idleSleepMinutes > 0 {
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.hibernateWorkItem = nil
                guard let cur = self.lastState, cur.mood == .idle, !self.petView.dragging, self.config.petVisible, !self.autoHidden else { return }
                self.hibernatePet()
            }
            hibernateWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(config.idleSleepMinutes) * 60, execute: work)
        }
    }

    func hibernatePet() {
        guard config.petVisible, !autoHidden else { return }
        autoHidden = true
        cancelIdleLife()
        syncMousePollTimer()
        petView.playLeaveTransition()
        if let win = petWindow {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                win.animator().alphaValue = 0
            }, completionHandler: { [weak self, weak win] in
                Task { @MainActor in
                    guard let self = self, let win = win else { return }
                    if self.autoHidden {
                        win.orderOut(nil)
                        self.petView.stopVideo()
                    }
                    win.alphaValue = 1
                }
            })
        }
        lastPublishKey = ""
        refreshTray(state: lastState)
        updateSettingsSnapshot(state: lastState)
    }

    func wakeFromHibernate(manual: Bool) {
        guard autoHidden else { return }
        autoHidden = false
        syncMousePollTimer()
        guard config.petVisible, let win = petWindow else {
            refreshTray(state: lastState)
            updateSettingsSnapshot(state: lastState)
            return
        }
        win.alphaValue = 0
        win.orderFrontRegardless()
        petView.playEnterTransition()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            win.animator().alphaValue = 1
        }
        if manual {
            if let st = lastState {
                if let def = manifest.skins[effectiveSkinId] {
                    petView.playMoodClip(st.mood, def: def, force: true)
                }
                if st.mood == .idle { scheduleIdleLife(state: st) }
            }
        }
        lastPublishKey = ""
        refreshTray(state: lastState)
        updateSettingsSnapshot(state: lastState)
    }

    func playRandomIdleAction() {
        guard let def = manifest.skins[effectiveSkinId] else { return }
        let pool = def.random.filter { def.files[$0] != nil }
        guard let name = pool.randomElement() else { return }
        playClip(name, loop: false) { [weak self] in
            guard let self = self, let cur = self.lastState, cur.mood == .idle, !self.sleepStarted, !self.petView.dragging, let curDef = self.manifest.skins[self.effectiveSkinId] else { return }
            self.petView.playMoodClip(.idle, def: curDef, force: true)
        }
    }

    @objc func onPetClicked() {
        guard let def = manifest.skins[effectiveSkinId] else { return }
        if let cur = lastState, cur.mood != .idle {
            // 活跃状态：短暂回应一下再回到状态动作
            let pool = def.clicks.filter { def.files[$0] != nil }
            if let name = pool.randomElement() {
                let wasSleeping = sleepStarted
                sleepStarted = false
                playClip(name, loop: false) { [weak self] in
                    guard let self = self, let st = self.lastState else { return }
                    self.petView.playMoodClip(st.mood, def: def, force: true)
                    _ = wasSleeping
                }
            }
            return
        }
        sleepStarted = false
        cancelIdleLife()
        // 不再播放旧版低清「睡觉-起来」，醒来直接用新版点击动作或空闲动作衔接
        let pool = def.clicks.filter { def.files[$0] != nil }
        if let name = pool.randomElement() {
            playClip(name, loop: false) { [weak self] in
                guard let self = self, let cur = self.lastState else { return }
                if cur.mood == .idle {
                    self.petView.playMoodClip(.idle, def: def, force: true)
                    self.scheduleIdleLife(state: cur)
                } else {
                    self.petView.playMoodClip(cur.mood, def: def, force: true)
                }
            }
        } else if let cur = lastState {
            petView.playMoodClip(.idle, def: def, force: true)
            scheduleIdleLife(state: cur)
        }
    }

    func handleDragStart() {
        cancelIdleLife()
        guard let def = manifest.skins[effectiveSkinId], let drag = def.clips.drag else { return }
        playClip(drag, loop: true, onEnded: nil)
    }

    func handleDragEnd() {
        saveWindowPosition()
        if let cur = lastState {
            petView.apply(state: cur, manifest: manifest)
        }
        if let cur = lastState, let def = manifest.skins[effectiveSkinId] {
            if cur.mood == .idle {
                sleepStarted = false
                petView.playMoodClip(.idle, def: def, force: true)
                scheduleIdleLife(state: cur)
            } else {
                petView.playMoodClip(cur.mood, def: def, force: true)
            }
        }
    }

    // MARK: - 视频播放

    func playClip(_ name: String?, loop: Bool, onEnded: (() -> Void)?) {
        guard !isSystemSuspended else { return }
        petView.stopRotationTimer()
        guard let name = name, let def = manifest.skins[effectiveSkinId] else { return }
        guard let rel = def.files[name], let url = mediaURL(rel) else { return }
        clipGen += 1
        let gen = clipGen
        var crop: CGRect?
        if let arr = def.crops?[name], arr.count == 4 {
            crop = CGRect(x: arr[0], y: arr[1], width: arr[2], height: arr[3])
        }
        var alphaURL: URL?
        let combined = def.usesCombined(name)
        if !combined, let arel = def.alphaFiles?[name] {
            alphaURL = mediaURL(arel)
        }
        petView.playVideo(url: url, alphaURL: alphaURL, loop: loop, crop: crop, combined: combined) { [weak self] in
            guard let self = self, self.clipGen == gen else { return }
            onEnded?()
        }
    }

    // MARK: - 配置修改（设置窗口调用）
    func setConnectionMode(_ mode: String) {
        guard mode == "local" || mode == "custom" else { return }
        guard config.connectionMode != mode else { return }
        config.connectionMode = mode
        saveConfig()
        restartConnection()
        updateSettingsSnapshot()
    }

    func applyCustomConnection(url: String, password: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let changed = config.connectionMode != "custom" || config.opencodeUrl != trimmed || config.opencodePassword != password
        config.connectionMode = "custom"
        config.opencodeUrl = trimmed
        config.opencodePassword = password
        saveConfig()
        if changed { restartConnection() }
        updateSettingsSnapshot()
    }

    func testConnection(mode: String, url: String, password: String) async -> String {
        do {
            let server: ServerInfo
            if mode == "local" {
                guard let local = localServiceInfo() else { return "未检测到本地 OpenCode 服务" }
                server = local
            } else {
                var u = url.trimmingCharacters(in: .whitespacesAndNewlines)
                while u.hasSuffix("/") { u.removeLast() }
                if u.isEmpty { return "请先填写服务地址" }
                let lower = u.lowercased()
                if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
                    return "地址需要以 http:// 或 https:// 开头"
                }
                server = ServerInfo(url: u, password: password)
            }
            guard let infoURL = URL(string: server.url + "/api/info") else { return "服务地址格式不正确" }
            var req = URLRequest(url: infoURL)
            req.timeoutInterval = 4
            req.setValue("application/json", forHTTPHeaderField: "accept")
            req.setValue(authHeader(password: server.password), forHTTPHeaderField: "Authorization")
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
                let code = (resp as? HTTPURLResponse)?.statusCode ?? -1
                return "连接失败：HTTP \(code)"
            }
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let version = (obj?["version"] as? String).map { " v\($0)" } ?? ""
            return "连接成功\(version) · \(server.url)"
        } catch {
            let msg = (error as NSError).localizedDescription
            if error is CancellationError { return "测试超时" }
            return "连接失败：\(msg)"
        }
    }

    func setSkinMode(_ mode: String) {
        guard mode == "auto" || mode == "fixed" else { return }
        config.skinMode = mode
        pendingSkin = nil
        pendingSkinSince = 0
        saveConfig()
        updateEffectiveSkin(now: nowSec())
        publishState(force: true)
    }

    func setSkinId(_ id: String) {
        guard manifest.skins[id] != nil else { return }
        config.skinId = id
        saveConfig()
        updateEffectiveSkin(now: nowSec())
        publishState(force: true)
    }

    /// 点选角色预览卡片：直接切成固定形象并选中该角色
    func selectSkin(_ id: String) {
        guard manifest.skins[id] != nil else { return }
        config.skinMode = "fixed"
        config.skinId = id
        pendingSkin = nil
        pendingSkinSince = 0
        saveConfig()
        updateEffectiveSkin(now: nowSec())
        publishState(force: true)
        updateSettingsSnapshot()
    }

    func setScale(_ value: Double) {
        let v = min(1.8, max(0.6, value))
        guard abs(v - config.scale) > 0.001 else { return }
        config.scale = v
        saveConfig()
        resizePetPreservingBottomRight()
        publishState(force: true)
    }

    func setBubbleOpacity(_ value: Double) {
        let v = min(1.0, max(0.3, value))
        guard abs(v - config.bubbleOpacity) > 0.001 else { return }
        config.bubbleOpacity = v
        saveConfig()
        publishState(force: true)
    }

    func setGlowIntensity(_ value: Double) {
        let v = min(1.0, max(0.0, value))
        guard abs(v - config.glowIntensity) > 0.001 else { return }
        config.glowIntensity = v
        saveConfig()
        publishState(force: true)
        updateSettingsSnapshot()
    }

    func setGlowRadius(_ value: Double) {
        let v = min(24.0, max(2.0, value))
        guard abs(v - config.glowRadius) > 0.001 else { return }
        config.glowRadius = v
        saveConfig()
        publishState(force: true)
        updateSettingsSnapshot()
    }

    func setGlowEnabled(_ enabled: Bool) {
        guard config.glowEnabled != enabled else { return }
        config.glowEnabled = enabled
        saveConfig()
        publishState(force: true)
        updateSettingsSnapshot()
    }

    func setLowFrameRate(_ enabled: Bool) {
        guard config.lowFrameRate != enabled else { return }
        config.lowFrameRate = enabled
        saveConfig()
        publishState(force: true)
        updateSettingsSnapshot()
    }

    func setSimpleShadow(_ enabled: Bool) {
        guard config.simpleShadow != enabled else { return }
        config.simpleShadow = enabled
        saveConfig()
        publishState(force: true)
        updateSettingsSnapshot()
    }

    // MARK: - 桌宠说话配置

    func setSayEnabled(_ enabled: Bool) {
        guard config.sayEnabled != enabled else { return }
        config.sayEnabled = enabled
        saveConfig()
        updateSettingsSnapshot()
    }

    func setSayCadence(_ cadence: String) {
        guard ["quiet", "normal", "chatty"].contains(cadence) else { return }
        guard config.sayCadence != cadence else { return }
        config.sayCadence = cadence
        saveConfig()
        updateSettingsSnapshot()
    }

    func setSayPrices(input: Double, output: Double, cache: Double) {
        config.sayPriceInput = max(0, input)
        config.sayPriceOutput = max(0, output)
        config.sayPriceCache = max(0, cache)
        saveConfig()
        updateSettingsSnapshot()
    }

    // MARK: - 桌宠说话 token 统计（仅统计桌宠自身请求，仅存本机）

    private static let usageDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    func usageDayKey(_ date: Date = Date()) -> String {
        Self.usageDayFormatter.string(from: date)
    }

    func loadUsage() {
        if let data = try? Data(contentsOf: usageURL),
           let days = try? JSONDecoder().decode([String: TalkUsageTotals].self, from: data) {
            talkUsageDays = days
        } else {
            talkUsageDays = [:]
        }
    }

    func saveUsage() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(talkUsageDays) {
            try? data.write(to: usageURL, options: .atomic)
        }
    }

    func recordTalkUsage(model: String, usage: TalkUsage) {
        let key = usageDayKey()
        var totals = talkUsageDays[key] ?? TalkUsageTotals()
        totals.calls += 1
        totals.inputTokens += max(0, usage.inputTokens)
        totals.outputTokens += max(0, usage.outputTokens)
        totals.cachedTokens += max(0, usage.cachedTokens)
        talkUsageDays[key] = totals
        saveUsage()
        updateSettingsSnapshot()
    }

    func clearTalkUsage() {
        talkUsageDays = [:]
        saveUsage()
        updateSettingsSnapshot()
    }

    func talkUsageSummary() -> TalkUsageSummary {
        let today = Date()
        let todayKey = usageDayKey(today)
        var weekKeys = Set<String>()
        for offset in 0..<7 {
            if let d = Calendar.current.date(byAdding: .day, value: -offset, to: today) {
                weekKeys.insert(usageDayKey(d))
            }
        }
        var summary = TalkUsageSummary()
        for (key, totals) in talkUsageDays {
            Self.addUsage(totals, into: &summary.all)
            if weekKeys.contains(key) { Self.addUsage(totals, into: &summary.week) }
            if key == todayKey { Self.addUsage(totals, into: &summary.today) }
        }
        return summary
    }

    private static func addUsage(_ src: TalkUsageTotals, into dst: inout TalkUsageTotals) {
        dst.calls += src.calls
        dst.inputTokens += src.inputTokens
        dst.outputTokens += src.outputTokens
        dst.cachedTokens += src.cachedTokens
    }

    func applySayConfig(baseUrl: String, model: String, apiKey: String) {
        let url = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let k = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        config.sayBaseUrl = url.isEmpty ? defaultSayBaseUrl : url
        config.sayModel = m.isEmpty ? defaultSayModel : m
        config.sayApiKey = k
        saveConfig()
        updateSettingsSnapshot()
    }

    func testSay(baseUrl: String, model: String, apiKey: String) async -> String {
        await PetTalkClient.test(baseUrl: baseUrl, model: model, apiKey: apiKey)
    }

    func setIdleSleepMinutes(_ minutes: Int) {
        let v = min(120, max(0, minutes))
        guard v != config.idleSleepMinutes else { return }
        config.idleSleepMinutes = v
        saveConfig()
        if v == 0 && autoHidden {
            wakeFromHibernate(manual: true)
        } else if !autoHidden, let st = lastState {
            cancelIdleLife()
            if st.mood == .idle {
                if let def = manifest.skins[effectiveSkinId] {
                    petView.playMoodClip(.idle, def: def, force: true)
                }
                scheduleIdleLife(state: st)
            }
        }
        updateSettingsSnapshot()
    }

    func setPetVisible(_ visible: Bool) {
        config.petVisible = visible
        saveConfig()
        autoHidden = false
        syncMousePollTimer()
        if visible {
            cancelIdleLife()
            if let win = petWindow {
                win.alphaValue = 1
                win.orderFrontRegardless()
                petView.playEnterTransition()
            }
            if let cur = lastState {
                petView.apply(state: cur, manifest: manifest)
                if let def = manifest.skins[effectiveSkinId] {
                    petView.playMoodClip(cur.mood, def: def, force: true)
                }
                if cur.mood == .idle { scheduleIdleLife(state: cur) }
            }
        } else {
            cancelIdleLife()
            petWindow?.orderOut(nil)
            petView.stopVideo()
        }
        refreshTray(state: lastState)
        updateSettingsSnapshot()
    }

    func setAlwaysOnTop(_ enabled: Bool) {
        config.alwaysOnTop = enabled
        saveConfig()
        petWindow?.level = enabled ? .floating : .normal
        refreshTray(state: lastState)
        updateSettingsSnapshot()
    }

    func resetPosition() {
        config.pos = nil
        saveConfig()
        movePetToDefault()
    }

    func isLoginAtStartup() -> Bool {
        cachedLoginAtStartup
    }

    /// SMAppService.status 是同步 XPC，系统负载高时会阻塞主线程；只在启动/修改设置后异步刷新
    func refreshLoginStatusAsync() {
        if loginStatusRefreshing { return }
        loginStatusRefreshing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let enabled = SMAppService.mainApp.status == .enabled
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.loginStatusRefreshing = false
                if self.cachedLoginAtStartup != enabled {
                    self.cachedLoginAtStartup = enabled
                    self.updateSettingsSnapshot()
                }
            }
        }
    }

    func setLoginAtStartup(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            // 忽略失败
        }
        cachedLoginAtStartup = enabled
        refreshLoginStatusAsync()
        refreshTray(state: lastState)
        updateSettingsSnapshot()
    }

    func updateSettingsSnapshot(state st: RuntimeState? = nil) {
        var snap = SettingsSnapshot()
        let local = localServiceInfo()
        snap.connectionMode = config.connectionMode
        snap.customUrl = config.opencodeUrl
        snap.customPassword = config.opencodePassword
        snap.tokenHubUrl = config.tokenHubUrl
        snap.localAvailable = local != nil
        snap.localUrl = local?.url ?? ""
        snap.skinMode = config.skinMode
        snap.skinId = config.skinId
        snap.effectiveSkinId = effectiveSkinId
        snap.scale = config.scale
        snap.bubbleOpacity = config.bubbleOpacity
        snap.glowIntensity = config.glowIntensity
        snap.glowRadius = config.glowRadius
        snap.glowEnabled = config.glowEnabled
        snap.lowFrameRate = config.lowFrameRate
        snap.simpleShadow = config.simpleShadow
        snap.idleSleepMinutes = config.idleSleepMinutes
        snap.sayEnabled = config.sayEnabled
        snap.sayBaseUrl = config.sayBaseUrl
        snap.sayModel = config.sayModel
        snap.sayApiKey = config.sayApiKey
        snap.sayCadence = config.sayCadence
        snap.sayTone = config.sayTone
        snap.sayEventSummary = config.sayEventSummary
        snap.sayEventWait = config.sayEventWait
        snap.sayEventResult = config.sayEventResult
        snap.sayEventProgress = config.sayEventProgress
        snap.sayEventIdle = config.sayEventIdle
        snap.sayPriceInput = config.sayPriceInput
        snap.sayPriceOutput = config.sayPriceOutput
        snap.sayPriceCache = config.sayPriceCache
        snap.talkUsage = talkUsageSummary()
        snap.petVisible = config.petVisible && !autoHidden
        snap.alwaysOnTop = config.alwaysOnTop
        snap.loginAtStartup = isLoginAtStartup()
        snap.skins = skinOrder.compactMap { id in
            guard let def = skinTable[id] else { return nil }
            return SkinOption(id: id, label: def.label, modelLabel: def.modelLabel)
        }
        if let s = st ?? lastState {
            // 只同步设置页真正用到的字段；mood / tool 每秒都在变，带上它们会让整个设置页跟着重绘
            snap.activeModels = s.activeModels
        }
        if snap != settingsSnapshot {
            settingsSnapshot = snap
        }
    }

    // MARK: - 窗口 / 托盘
    func petDims() -> NSSize {
        NSSize(width: max(1, (PetView.baseSize.width * CGFloat(config.scale)).rounded()), height: max(1, (PetView.baseSize.height * CGFloat(config.scale)).rounded()))
    }

    func convertConfigPosToAppKit(_ H: CGFloat) -> NSPoint? {
        guard let p = config.pos, let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        return NSPoint(x: p.x, y: screen.frame.maxY - p.y - Double(H))
    }

    func saveWindowPosition() {
        guard let win = petWindow, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        config.pos = PetPos(x: Double(win.frame.minX), y: Double(screen.frame.maxY - win.frame.maxY))
        saveConfig()
    }

    func clampFrame(_ frame: NSRect) -> NSRect {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return frame }
        let vf = screen.visibleFrame
        var f = frame
        f.origin.x = min(max(f.origin.x, vf.minX), vf.maxX - f.width)
        f.origin.y = min(max(f.origin.y, vf.minY), vf.maxY - f.height)
        return f
    }

    func defaultFrame() -> NSRect {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return NSRect(x: 100, y: 100, width: PetView.baseSize.width, height: PetView.baseSize.height) }
        let vf = screen.visibleFrame
        let size = petDims()
        return NSRect(x: vf.maxX - size.width - 28, y: vf.minY + 24, width: size.width, height: size.height)
    }

    func createPetWindow() {
        let size = petDims()
        var frame = defaultFrame()
        if let screen = NSScreen.main ?? NSScreen.screens.first, let p = config.pos {
            frame = NSRect(x: p.x, y: screen.frame.maxY - p.y - Double(size.height), width: size.width, height: size.height)
        }
        frame = clampFrame(frame)
        let panel = PetPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = config.alwaysOnTop ? .floating : .normal
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = false
        petView.frame = NSRect(x: 0, y: 0, width: frame.width, height: frame.height)
        panel.contentView = petView
        petView.applyLayout(scale: CGFloat(config.scale))
        petWindow = panel
        NotificationCenter.default.addObserver(self, selector: #selector(petWindowOcclusionChanged(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        if config.petVisible && !autoHidden {
            panel.orderFrontRegardless()
        }
    }

    @objc func petWindowOcclusionChanged(_ note: Notification) {
        guard let win = petWindow, let obj = note.object as? NSWindow, obj === win else { return }
        let visible = win.occlusionState.contains(.visible)
        if visible {
            // 桌宠重新可见时恢复当前状态动作（休眠退场或锁屏暂停时由各自恢复流程处理）
            if !isSystemSuspended, !autoHidden, config.petVisible, let cur = lastState, let def = manifest.skins[effectiveSkinId] {
                petView.playMoodClip(cur.mood, def: def, force: true)
            }
        } else if !autoHidden {
            // 被遮挡时真正停止解码队列，恢复可见时会重新播放当前动作
            petView.stopVideo()
        }
    }

    func resizePetPreservingBottomRight() {
        guard let win = petWindow else { return }
        let old = win.frame
        let size = petDims()
        var f = NSRect(x: old.maxX - size.width, y: old.minY, width: size.width, height: size.height)
        f = clampFrame(f)
        win.setFrame(f, display: true)
        petView.applyLayout(scale: CGFloat(config.scale))
        petView.frame = NSRect(x: 0, y: 0, width: size.width, height: size.height)
        saveWindowPosition()
    }

    func movePetToDefault() {
        guard let win = petWindow else { return }
        win.setFrame(defaultFrame(), display: true)
        petView.frame = NSRect(x: 0, y: 0, width: win.frame.width, height: win.frame.height)
        petView.applyLayout(scale: CGFloat(config.scale))
        saveWindowPosition()
    }

    func installMouseMonitors() {
        // 不用全局 mouseMoved 监听：鼠标在系统里任何地方移动都会把主线程叫醒处理事件。
        // 平时 8Hz 轻量轮询位置，鼠标靠近桌宠时临时提速到 20Hz，只在进入/离开可点区域时切换点击穿透。
        syncMousePollTimer()
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.scheduleMouseCheck(NSEvent.mouseLocation)
            return event
        }
    }

    private func startMousePollTimer(near: Bool) {
        mousePollTimer?.invalidate()
        let interval = near ? 0.05 : 0.125
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            guard let self, self.config.petVisible, !self.autoHidden, !self.isSystemSuspended else { return }
            self.updateMouseAtScreen(NSEvent.mouseLocation)
        }
        timer.tolerance = near ? 0.01 : 0.03
        RunLoop.main.add(timer, forMode: .common)
        mousePollTimer = timer
        mousePollNear = near
    }

    private func stopMousePollTimer() {
        mousePollTimer?.invalidate()
        mousePollTimer = nil
        mousePollNear = false
    }

    func syncMousePollTimer() {
        guard config.petVisible, !autoHidden, !isSystemSuspended else {
            stopMousePollTimer()
            return
        }
        if mousePollTimer == nil { startMousePollTimer(near: false) }
    }

    private func scheduleMouseCheck(_ loc: NSPoint) {
        let now = nowSec()
        guard now - lastMouseCheckAt >= 0.03 else { return }
        lastMouseCheckAt = now
        if Thread.isMainThread {
            updateMouseAtScreen(loc)
        } else {
            DispatchQueue.main.async { [weak self] in self?.updateMouseAtScreen(loc) }
        }
    }

    func updateMouseAtScreen(_ screenPoint: NSPoint) {
        guard let win = petWindow, config.petVisible, !autoHidden, !isSystemSuspended else { return }
        // 靠近桌宠时提速轮询，离开后再降回 8Hz（带回差避免边界抖动）
        let hoverMargin: CGFloat = mousePollNear ? 100 : 60
        let near = win.frame.insetBy(dx: -hoverMargin, dy: -hoverMargin).contains(screenPoint)
        if near != mousePollNear {
            startMousePollTimer(near: near)
        }
        let localInWindow = win.convertPoint(fromScreen: screenPoint)
        let localInView = petView.convert(localInWindow, from: nil)
        let over = petView.isInHitArea(localInView)
        if win.ignoresMouseEvents != !over {
            win.ignoresMouseEvents = !over
        }
    }

    func createStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        refreshTray(state: lastState)
    }

    @objc func statusItemClicked(_ sender: Any?) {
        // 左键和右键都打开同一套面板，不再维护第二套原生菜单
        toggleMenuPanel()
    }

    func toggleMenuPanel() {
        if let p = menuPanel, p.isVisible {
            hideMenuPanel()
            return
        }
        // 点菜单栏图标时面板先因失焦收起，同一次点击不要再弹出来
        if nowSec() - menuPanelHiddenAt < 0.22 { return }
        showMenuPanel()
    }

    func showMenuPanel() {
        let panel = ensureMenuPanel()
        positionMenuPanel(panel)
        // 状态栏应用点图标时不会自动激活 App，必须先激活，否则面板拿不到焦点、点一下就失焦收起
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func hideMenuPanel() {
        guard let p = menuPanel, p.isVisible else { return }
        menuPanelHiddenAt = nowSec()
        p.orderOut(nil)
        // 面板隐藏后释放 SwiftUI 视图，停掉 @ObservedObject 刷新与 TimelineView 计时器
        p.contentView = nil
    }

    private func installMenuPanelContent(_ panel: MenuPanelWindow) {
        let hosting = NSHostingView(rootView: MenuPanelView(app: self))
        hosting.frame = NSRect(x: 0, y: 0, width: 420, height: 480)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
    }

    func ensureMenuPanel() -> MenuPanelWindow {
        if let p = menuPanel {
            if p.contentView == nil { installMenuPanelContent(p) }
            return p
        }
        let panel = MenuPanelWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 480), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.onResign = { [weak self] in self?.hideMenuPanel() }
        installMenuPanelContent(panel)
        menuPanel = panel
        return panel
    }

    func updateMenuPanelHeight(_ height: CGFloat) {
        guard let panel = menuPanel else { return }
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(panel.frame) }) ?? NSScreen.main
        let maxH = max(160, (screen?.visibleFrame.height ?? 900) - 8)
        let target = max(150, min(height.rounded(), maxH))
        let cur = panel.frame
        guard abs(cur.size.height - target) > 0.5 || abs(cur.size.width - 420) > 0.5 else { return }
        var frame = cur
        frame.size = NSSize(width: 420, height: target)
        frame.origin.y = cur.maxY - target
        panel.setFrame(frame, display: true)
        positionMenuPanel(panel)
    }

    func petImage(for skinId: String) -> NSImage? {
        if skinId == "deepseek" || skinId.isEmpty,
           let url = Bundle.main.resourceURL?.appendingPathComponent("assets/design/pet.png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return avatarImage(for: skinId)
    }

    func avatarImage(for skinId: String) -> NSImage? {
        if let img = avatarCache[skinId] { return img }
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("assets/avatars/\(skinId).png") else { return nil }
        guard let img = NSImage(contentsOf: url) else { return nil }
        avatarCache[skinId] = img
        return img
    }

    func encPath(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s
    }

    func errorText(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorTimedOut { return "请求超时" }
        if ns.domain == "OpenCode" { return ns.localizedDescription }
        return ns.localizedDescription
    }

    func replyPermission(item: PendingWaitItem, decision: String) async -> String? {
        guard !item.sessionId.isEmpty, !item.requestId.isEmpty else { return "权限请求信息不完整" }
        do {
            _ = try await ocPost("/api/session/\(encPath(item.sessionId))/permission/\(encPath(item.requestId))/reply", body: ["decision": decision, "message": NSNull()])
            if let info = awaitingInfo[item.sessionId], info.kind == "permission", info.requestId == item.requestId {
                clearAwaiting(item.sessionId)
            }
            publishState(force: true)
            Task { @MainActor in await syncActive(force: true) }
            return nil
        } catch {
            return errorText(error)
        }
    }

    func replyQuestion(item: PendingWaitItem, answer: [String: Any]) async -> String? {
        guard !item.sessionId.isEmpty, !item.formId.isEmpty else { return "回答信息不完整" }
        do {
            _ = try await ocPost("/api/session/\(encPath(item.sessionId))/form/\(encPath(item.formId))/reply", body: ["answer": answer])
            if let info = awaitingInfo[item.sessionId], info.kind == "form", info.formId == item.formId {
                clearAwaiting(item.sessionId)
            }
            publishState(force: true)
            Task { @MainActor in await syncActive(force: true) }
            return nil
        } catch {
            return errorText(error)
        }
    }

    func interruptSession(_ sid: String) async -> String? {
        guard !sid.isEmpty else { return "缺少会话信息" }
        do {
            _ = try await ocPost("/api/session/\(encPath(sid))/interrupt")
            running.remove(sid)
            clearAwaiting(sid)
            sigs.removeValue(forKey: sid)
            toolStats.removeValue(forKey: sid)
            sessionSteps.removeValue(forKey: sid)
            pendingFailureDetail.removeValue(forKey: sid)
            pollCompletionPending.removeValue(forKey: sid)
            completionRecords.removeValue(forKey: sid)
            markJournalInterrupted(sid: sid)
            publishState(force: true)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                await syncActive(force: true)
            }
            return nil
        } catch {
            return errorText(error)
        }
    }

    func dismissNotice(_ id: String) {
        dismissedResultIds.insert(id)
        publishState(force: true)
    }

    func positionMenuPanel(_ panel: NSPanel) {
        guard let btn = statusItem?.button, let btnWin = btn.window else { return }
        let btnScreen = btnWin.convertToScreen(btn.convert(btn.bounds, to: nil))
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(btnScreen) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = panel.frame.size
        var x = btnScreen.midX - size.width / 2
        var y = btnScreen.minY - size.height + 4
        x = max(visible.minX + 6, min(x, visible.maxX - size.width - 6))
        y = max(visible.minY + 6, y)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    /// 干活中（速度线）、思考中（气泡上冒）、连接中（尾巴摆动）需要两帧动画；其余状态静止。
    /// 低帧率动画开启时也保持静止：新版 macOS 每次换菜单栏图标都会重绘状态栏快照，开销不小。
    func syncMenuBarAnimation(_ mood: Mood) {
        let shouldAnimate = !config.lowFrameRate && (mood == .working || mood == .thinking || mood == .connecting)
        guard shouldAnimate else {
            let wasAnimating = menuBarTimer != nil
            menuBarTimer?.invalidate()
            menuBarTimer = nil
            menuBarMood = nil
            menuBarFrame = false
            if wasAnimating, let btn = statusItem?.button {
                let img = MenuBarIcon.image(mood, frame: false)
                if btn.image !== img { btn.image = img }
            }
            return
        }
        if menuBarTimer != nil && menuBarMood == mood { return }
        menuBarTimer?.invalidate()
        menuBarMood = mood
        menuBarFrame = false
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.menuBarFrame.toggle()
            self.statusItem?.button?.image = MenuBarIcon.image(mood, frame: self.menuBarFrame)
        }
        RunLoop.main.add(t, forMode: .common)
        menuBarTimer = t
    }

    func refreshTray(state st: RuntimeState?) {
        guard let item = statusItem else { return }
        let mood = st?.mood ?? .connecting
        let label = moodLabels[mood] ?? "连接中"
        let shortLabel = menuBarLabels[mood] ?? "连接"
        let title = " " + shortLabel
        if item.button?.title != title { item.button?.title = title }
        if menuBarMood != mood || menuBarTimer == nil {
            let img = MenuBarIcon.image(mood, frame: false)
            if item.button?.image !== img { item.button?.image = img }
        }
        syncMenuBarAnimation(mood)
        let detail = (st?.title ?? "").isEmpty ? "" : " · " + shortTitle(st?.title ?? "", 40)
        let tip = "OpenMoyu · \(label)\(detail)" + ((st?.tool ?? "").isEmpty ? "" : " · \(st?.tool ?? "")")
        if item.button?.toolTip != tip { item.button?.toolTip = tip }
    }

    func shortTitle(_ s: String, _ max: Int) -> String {
        let t = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.count > max ? String(t.prefix(max)) + "…" : t
    }

    @objc func openSettingsAction() { openSettingsWindow() }
    @objc func togglePetVisibleAction() {
        if config.petVisible && autoHidden {
            wakeFromHibernate(manual: true)
        } else {
            setPetVisible(!config.petVisible)
        }
    }
    @objc func toggleAlwaysOnTopAction() { setAlwaysOnTop(!config.alwaysOnTop) }
    @objc func resetPositionAction() { resetPosition() }
    @objc func openTokenHubAction() {
        hideMenuPanel()
        if let url = URL(string: config.tokenHubUrl), !config.tokenHubUrl.isEmpty { NSWorkspace.shared.open(url) }
    }
    @objc func toggleLoginAction() { setLoginAtStartup(!isLoginAtStartup()) }
    @objc func refreshNowAction() {
        Task { @MainActor in
            await syncActive(force: true)
            await syncSessionsMeta()
        }
    }
    @objc func quitAction() {
        NSApp.terminate(nil)
    }

    func openOpenCode() {
        hideMenuPanel()
        let url = URL(fileURLWithPath: "/Applications/OpenCode.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    // MARK: - 小监工工作台：播报记录 / 会话复盘 / 轻量操作

    func stripMarkup(_ text: String) -> String {
        text.replacingOccurrences(of: "[[", with: "")
            .replacingOccurrences(of: "]]", with: "")
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fmtClock(_ at: Double) -> String {
        guard at > 0 else { return "--:--" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSinceReferenceDate: at))
    }

    func loadJournal() {
        #if PREVIEW
        if let demo = PreviewSupport.journal() {
            journal = demo
            updateWorkbenchSnapshot(now: nowSec())
            return
        }
        #endif
        if let data = try? Data(contentsOf: journalURL),
           let saved = try? JSONDecoder().decode(JournalData.self, from: data) {
            journal = saved
        }
        // 上次退出时还在进行中的会话，重启后按已结束处理，避免一直挂着「进行中」
        let now = nowSec()
        var changed = false
        for i in journal.sessions.indices where journal.sessions[i].status == "running" {
            journal.sessions[i].status = "done"
            journal.sessions[i].endedAt = now
            if journal.sessions[i].conclusion.isEmpty { journal.sessions[i].conclusion = "会话已结束" }
            changed = true
        }
        if changed { saveJournal() }
        pruneJournal(now: now)
        updateWorkbenchSnapshot(now: now)
    }

    func saveJournal() {
        let snapshot = journal
        let url = journalURL
        journalSaveQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    func pruneJournal(now: Double) {
        let cutoff = now - 30 * 24 * 3600
        journal.reports = Array(journal.reports.filter { $0.at >= cutoff }.suffix(500))
        journal.sessions = Array(journal.sessions.filter { $0.status == "running" || max($0.startedAt, $0.endedAt) >= cutoff }.sorted { $0.startedAt < $1.startedAt }.suffix(200))
    }

    func ensureJournalSession(id: String, title: String, model: String, skinId: String, startedAt: Double, now: Double) -> Int {
        if let idx = journal.sessions.firstIndex(where: { $0.id == id }) {
            if journal.sessions[idx].title.isEmpty || journal.sessions[idx].title == "未命名对话", !title.isEmpty {
                journal.sessions[idx].title = title
            }
            if !model.isEmpty { journal.sessions[idx].model = model }
            if !skinId.isEmpty { journal.sessions[idx].skinId = skinId }
            return idx
        }
        let rec = JournalSession(
            id: id,
            title: title.isEmpty ? "未命名会话" : title,
            model: model,
            skinId: skinId.isEmpty ? effectiveSkinId : skinId,
            status: "running",
            startedAt: startedAt > 0 ? startedAt : now,
            parentId: sessionsMeta[id]?.parentID.isEmpty == false ? sessionsMeta[id]?.parentID : nil
        )
        journal.sessions.append(rec)
        return journal.sessions.count - 1
    }

    func reportKindAndState(mood: Mood?) -> (kind: String, state: String) {
        switch mood {
        case .waiting: return ("wait", "等你确认")
        case .success: return ("done", "完成")
        case .error: return ("error", "出错")
        case .idle: return ("idle", "空闲")
        case .offline, .connecting: return ("idle", "离线")
        default: return ("summary", "干活中")
        }
    }

    func nodeTitle(for kind: String) -> String {
        switch kind {
        case "wait": return "需要你拍板"
        case "done": return "完成"
        case "error": return "遇到问题"
        case "idle": return "空闲闲聊"
        default: return "阶段总结"
        }
    }

    func recordSpeechReport(_ line: SpeechLine) {
        let now = nowSec()
        let snap = buildSpeechSnapshot()
        let st = lastState
        var sid: String = snap?.sessionId ?? st?.progressSessions.first?.id ?? lastActiveSid ?? ""
        if !sid.isEmpty && isChildSession(sid) {
            let parent = mainSessionId(sid)
            guard parent != sid && !parent.isEmpty else { return }
            sid = parent
        }
        let fallbackTitle = journal.sessions.first(where: { $0.id == sid })?.title ?? ""
        let snapTitle = (!sid.isEmpty && sid == snap?.sessionId) ? (snap?.title ?? "") : metaFor(sid).title
        let title = snapTitle.isEmpty ? (lastActiveTitle.isEmpty ? fallbackTitle : lastActiveTitle) : snapTitle
        let (kind, state) = reportKindAndState(mood: st?.mood)
        let rawText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = stripMarkup(rawText)
        guard !text.isEmpty else { return }
        let skin = snap?.skinId ?? effectiveSkinId
        let rid = "\(Int(now * 1000))-\(line.id)"
        let report = JournalReport(id: rid, at: now, text: rawText, emotion: line.emotion.rawValue,
                                   kind: kind, state: state, sessionId: sid, sessionTitle: title.isEmpty ? "未命名会话" : title, skinId: skin)
        journal.reports.append(report)

        if !sid.isEmpty {
            let idx = ensureJournalSession(id: sid, title: title, model: lastActiveModel, skinId: skin,
                                           startedAt: snap?.runStartedAt ?? now, now: now)
            let node = JournalNode(id: rid, at: now, title: nodeTitle(for: kind), text: rawText)
            if !journal.sessions[idx].nodes.contains(where: { $0.id == rid }) {
                journal.sessions[idx].nodes.append(node)
                if journal.sessions[idx].nodes.count > 40 { journal.sessions[idx].nodes.removeFirst(journal.sessions[idx].nodes.count - 40) }
            }
            if journal.sessions[idx].status == "running" {
                journal.sessions[idx].conclusion = text
                journal.sessions[idx].conclusionSub = "最新播报（\(fmtClock(now))）：\(text)"
            }
        }
        pruneJournal(now: now)
        journalRevision += 1
        saveJournal()
        updateWorkbenchSnapshot()
    }

    func syncJournal(st: RuntimeState, now: Double) {
        guard !st.progressSessions.isEmpty else { return }
        var changed = false
        for p in st.progressSessions where !p.id.isEmpty && !isChildSession(p.id) {
            let existed = journal.sessions.contains(where: { $0.id == p.id })
            let idx = ensureJournalSession(id: p.id, title: p.title, model: p.model, skinId: p.skinId, startedAt: p.startedAt, now: now)
            if !existed { changed = true }
            if journal.sessions[idx].status != "running" {
                journal.sessions[idx].status = "running"
                journal.sessions[idx].endedAt = 0
                journal.sessions[idx].conclusion = ""
                changed = true
            }
            for step in p.steps {
                let sid = "\(p.id):\(step.id)"
                if !journal.sessions[idx].steps.contains(where: { $0.id == sid }) {
                    journal.sessions[idx].steps.append(JournalStep(id: sid, label: step.label, detail: step.detail, failed: step.failed))
                    if journal.sessions[idx].steps.count > 40 {
                        journal.sessions[idx].steps.removeFirst(journal.sessions[idx].steps.count - 40)
                    }
                    changed = true
                }
            }
        }
        if changed {
            pruneJournal(now: now)
            journalRevision += 1
            saveJournal()
            updateWorkbenchSnapshot(st: st, now: now)
        }
    }

    func recordCompletionInJournal(sid: String, ok: Bool, title: String, model: String, skin: String, durationMs: Double, steps: Int, detail: String, now: Double) {
        let idx = ensureJournalSession(id: sid, title: title, model: model, skinId: skin, startedAt: now - durationMs / 1000, now: now)
        journal.sessions[idx].status = ok ? "done" : "error"
        journal.sessions[idx].endedAt = now
        journal.sessions[idx].durationMs = durationMs
        let latest = journal.reports.last(where: { $0.sessionId == sid })
        if ok {
            let summary = latest.map { stripMarkup($0.text) } ?? ""
            journal.sessions[idx].conclusion = summary.isEmpty ? "任务已成功完成。" : summary
            journal.sessions[idx].conclusionSub = "完成播报（\(fmtClock(now))）：\(summary)"
            journal.sessions[idx].nodes.append(JournalNode(id: "done-\(sid)-\(Int(now))", at: now, title: "完成", text: summary.isEmpty ? "任务已完成" : summary))
        } else {
            journal.sessions[idx].conclusion = detail.isEmpty ? "执行失败" : detail
            journal.sessions[idx].conclusionSub = "出错播报（\(fmtClock(now))）：\(detail.isEmpty ? "执行失败" : detail)"
            journal.sessions[idx].nodes.append(JournalNode(id: "err-\(sid)-\(Int(now))", at: now, title: "出错", text: detail.isEmpty ? "执行失败" : detail))
        }
        if journal.sessions[idx].nodes.count > 40 {
            journal.sessions[idx].nodes.removeFirst(journal.sessions[idx].nodes.count - 40)
        }
        pruneJournal(now: now)
        journalRevision += 1
        saveJournal()
        updateWorkbenchSnapshot(now: now)
    }

    func markJournalInterrupted(sid: String) {
        guard let idx = journal.sessions.firstIndex(where: { $0.id == sid }) else { return }
        let now = nowSec()
        journal.sessions[idx].status = "done"
        journal.sessions[idx].endedAt = now
        if journal.sessions[idx].conclusion.isEmpty { journal.sessions[idx].conclusion = "已手动中断。" }
        journal.sessions[idx].conclusionSub = "已手动中断（\(fmtClock(now))）"
        journal.sessions[idx].nodes.append(JournalNode(id: "stop-\(sid)-\(Int(now))", at: now, title: "手动中断", text: "主人中断了这个会话"))
        journalRevision += 1
        saveJournal()
        updateWorkbenchSnapshot(now: now)
    }

    func todayTalkCost(_ usage: TalkUsageTotals) -> Double {
        let cached = min(usage.cachedTokens, usage.inputTokens)
        let uncached = max(0, usage.inputTokens - cached)
        return (Double(uncached) * config.sayPriceInput + Double(cached) * config.sayPriceCache + Double(usage.outputTokens) * config.sayPriceOutput) / 1_000_000
    }

    func updateWorkbenchSnapshot(st: RuntimeState? = nil, now: Double? = nil) {
        // 工作台数据由 Web 桥接按 key 直接构建；这里只负责通知桥接层检查是否有变化
        workbenchWeb?.schedulePush()
    }

    var testingWorkbenchPushBypass: Bool {
        #if PREVIEW
        return PreviewSupport.shotPath != nil || PreviewSupport.panelKind != nil
        #else
        return false
        #endif
    }

    func reviewText(sessionId: String) -> String? {
        guard let s = journal.sessions.first(where: { $0.id == sessionId }) else { return nil }
        var lines: [String] = ["## \(s.title)", s.conclusion.isEmpty ? "" : "结论：\(s.conclusion)"]
        if !s.nodes.isEmpty {
            lines.append("执行思路：")
            for n in s.nodes { lines.append("- \(fmtClock(n.at)) \(n.title)：\(n.text)") }
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    func workbenchPayloadKey() -> String {
        let st = lastState
        let runKey = (st?.progressSessions ?? []).map { p in
            "\(p.id):\(p.statusLabel):\(p.title):" + p.steps.map { "\($0.state):\($0.label):\($0.detail)" }.joined(separator: ",")
        }.joined(separator: ";")
        let waitKey = (st?.waitingItems ?? []).map { "\($0.id):\($0.sessionTitle):\($0.actionLabel):\($0.resources.first ?? "")" }.joined(separator: ";")
        let usage = talkUsageSummary().today
        let modeKey = "\(config.skinMode):\(config.skinId):\(effectiveSkinId):\(config.sayCadence):\(config.sayTone):\(config.sayEventSummary):\(config.sayEventWait):\(config.sayEventResult):\(config.sayEventProgress):\(config.sayEventIdle):\(config.sayEnabled)"
        return "\(journalRevision)|\(st?.mood.rawValue ?? "")|\(runKey)|\(waitKey)|\(usage.inputTokens + usage.outputTokens)|\(syncedOnce || sseConnected)|\(modeKey)"
    }

    func workbenchPayloadJSON() -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: workbenchPayload(), options: []),
              let str = String(data: data, encoding: .utf8) else { return nil }
        return str.replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    func workbenchPayload() -> [String: Any] {
        let st = lastState
        let now = nowSec()
        let running: [[String: Any]] = (st?.progressSessions ?? []).map { p in
            [
                "id": p.id, "title": p.title, "model": p.model, "skinId": p.skinId,
                "status": p.status, "statusLabel": p.statusLabel, "startedAt": p.startedAt,
                "steps": p.steps.map { ["label": $0.label, "state": $0.state, "failed": $0.failed] }
            ]
        }
        let waiting: [[String: Any]] = (st?.waitingItems ?? []).map { w in
            [
                "id": w.id, "kind": w.kind, "sessionId": w.sessionId, "sessionTitle": w.sessionTitle,
                "skinId": w.skinId, "actionLabel": w.actionLabel, "resources": w.resources,
                "message": w.message, "title": w.title, "at": w.at
            ]
        }
        let journalChildIds = Set(journal.sessions.filter { !(($0.parentId ?? "").isEmpty) || isChildSession($0.id) }.map { $0.id })
        let sessions: [[String: Any]] = journal.sessions
            .filter { !journalChildIds.contains($0.id) && !isChildSession($0.id) }
            .sorted { $0.startedAt > $1.startedAt }
            .map { s in
            [
                "id": s.id, "title": s.title, "model": s.model, "skinId": s.skinId,
                "status": s.status, "startedAt": s.startedAt, "endedAt": s.endedAt,
                "durationMs": s.durationMs, "conclusion": s.conclusion, "conclusionSub": s.conclusionSub,
                "nodes": s.nodes.map { ["id": $0.id, "at": $0.at, "title": $0.title, "text": $0.text, "flagged": $0.flagged] },
                "steps": s.steps.map { ["id": $0.id, "label": $0.label, "detail": $0.detail, "failed": $0.failed] }
            ] as [String: Any]
        }
        let reports: [[String: Any]] = journal.reports
            .filter { $0.sessionId.isEmpty || (!journalChildIds.contains($0.sessionId) && !isChildSession($0.sessionId)) }
            .sorted { $0.at > $1.at }
            .prefix(400)
            .map { r in
            [
                "id": r.id, "at": r.at, "text": r.text, "emotion": r.emotion, "kind": r.kind,
                "state": r.state, "sessionId": r.sessionId, "sessionTitle": r.sessionTitle, "skinId": r.skinId
            ]
        }
        let skins: [[String: Any]] = skinOrder.compactMap { id in
            guard let info = skinTable[id] else { return nil }
            return ["id": id, "label": info.label, "modelLabel": info.modelLabel]
        }
        let usage = talkUsageSummary().today
        let connected = syncedOnce || sseConnected
        let localInfo = localServiceInfo()
        let settings: [String: Any] = [
            "alwaysOnTop": config.alwaysOnTop,
            "loginAtStartup": isLoginAtStartup(),
            "petVisible": config.petVisible && !autoHidden,
            "sayEnabled": config.sayEnabled,
            "sayBaseUrl": config.sayBaseUrl,
            "sayModel": config.sayModel,
            "sayApiKey": config.sayApiKey,
            "sayCadence": config.sayCadence,
            "todayCost": todayTalkCost(usage),
            "todayInputTokens": usage.inputTokens,
            "todayOutputTokens": usage.outputTokens,
            "scale": config.scale,
            "bubbleOpacity": config.bubbleOpacity,
            "glowEnabled": config.glowEnabled,
            "glowIntensity": config.glowIntensity,
            "glowRadius": config.glowRadius,
            "lowFrameRate": config.lowFrameRate,
            "simpleShadow": config.simpleShadow,
            "idleSleepMinutes": config.idleSleepMinutes,
            "sayPriceInput": config.sayPriceInput,
            "sayPriceOutput": config.sayPriceOutput,
            "sayPriceCache": config.sayPriceCache,
            "tokenHubUrl": config.tokenHubUrl,
            "connectionMode": config.connectionMode,
            "opencodeUrl": config.opencodeUrl,
            "opencodePassword": config.opencodePassword,
            "localAvailable": localInfo != nil,
            "localUrl": localInfo?.url ?? "",
            "activeModelSummary": activeModelsFor(activeSessionList()).map { "\($0.label) · \($0.count)" }.joined(separator: " / ")
        ]
        return [
            "settings": settings,
            "page": workbench.page.rawValue,
            "selectedSessionId": workbench.selectedSessionId ?? "",
            "connected": connected,
            "now": now,
            "statusLabel": moodLabels[st?.mood ?? .idle] ?? "空闲",
            "mood": st?.mood.rawValue ?? "idle",
            "skinId": effectiveSkinId,
            "activeSkin": config.skinMode == "fixed" ? config.skinId : effectiveSkinId,
            "sayEnabled": config.sayEnabled,
            "sayCadence": config.sayCadence,
            "sayTone": config.sayTone,
            "sayEventSummary": config.sayEventSummary,
            "sayEventWait": config.sayEventWait,
            "sayEventResult": config.sayEventResult,
            "sayEventProgress": config.sayEventProgress,
            "sayEventIdle": config.sayEventIdle,
            "skins": skins,
            "running": running,
            "waiting": waiting,
            "sessions": sessions,
            "reports": reports,
            "todayTalkCost": todayTalkCost(usage),
            "todayTokens": usage.inputTokens + usage.outputTokens,
            "todayCalls": usage.calls,
            "activeCount": st?.count ?? 0
        ]
    }

    func openWorkbench(page: WorkbenchPage, sessionId: String? = nil) {
        hideMenuPanel()
        workbench.page = page
        if let sid = sessionId { workbench.selectedSessionId = sid }
        if let web = workbenchWeb, settingsWindow?.isVisible == true {
            web.navigate(to: page.rawValue, sessionId: sessionId)
        } else {
            openSettingsWindow()
        }
    }

    func setTokenHubURL(_ url: String) {
        config.tokenHubUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        saveConfig()
        updateSettingsSnapshot()
    }

    func setSayTone(_ tone: String) {
        guard ["normal", "tease", "encourage"].contains(tone) else { return }
        config.sayTone = tone
        saveConfig()
        updateSettingsSnapshot()
    }

    func setSayEvent(_ key: String, _ enabled: Bool) {
        switch key {
        case "summary": config.sayEventSummary = enabled
        case "wait": config.sayEventWait = enabled
        case "result": config.sayEventResult = enabled
        case "progress": config.sayEventProgress = enabled
        case "idle": config.sayEventIdle = enabled
        default: return
        }
        saveConfig()
        updateSettingsSnapshot()
    }

    func clearJournalForWorkbench() {
        journal = JournalData()
        journalRevision += 1
        saveJournal()
        updateWorkbenchSnapshot()
    }

    func toggleJournalNodeFlag(sessionId: String, nodeId: String) {
        guard let si = journal.sessions.firstIndex(where: { $0.id == sessionId }),
              let ni = journal.sessions[si].nodes.firstIndex(where: { $0.id == nodeId }) else { return }
        journal.sessions[si].nodes[ni].flagged.toggle()
        journalRevision += 1
        saveJournal()
        updateWorkbenchSnapshot()
    }

    func hidePetContextMenu() {
        guard let p = petMenuPanel else { return }
        p.orderOut(nil)
        p.contentView = nil
        petMenuPanel = nil
    }

    func showPetMenuFromWorkbench() {
        let anchor: NSPoint
        if let f = petWindow?.frame {
            anchor = NSPoint(x: f.maxX - 24, y: f.midY + 40)
        } else {
            anchor = NSPoint(x: 500, y: 500)
        }
        showPetMenu(kind: "main", near: anchor)
    }

    func showPetContextMenu(_ event: NSEvent) {
        hideMenuPanel()
        hidePetContextMenu()
        let anchor = NSEvent.mouseLocation
        showPetMenu(kind: "main", near: anchor)
    }

    func showPetMenu(kind: String, near anchor: NSPoint) {
        hidePetContextMenu()
        let size = kind == "roles" ? NSSize(width: 206, height: 204) : NSSize(width: 206, height: 152)
        let panel = PetContextMenuPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = true
        panel.onResign = { [weak self] in
            DispatchQueue.main.async { self?.hidePetContextMenu() }
        }
        let root: AnyView
        let handler: (String) -> Void = { [weak self] action in
            guard let self else { return }
            switch action {
            case "mute":
                self.mutedUntil = nowSec() + 30 * 60
                self.speechLine = nil
                self.publishState(force: true)
                self.hidePetContextMenu()
            case "snooze":
                self.snoozedUntil = nowSec() + 60 * 60
                self.speechLine = nil
                self.publishState(force: true)
                self.hidePetContextMenu()
            case "roles":
                let origin = panel.frame.origin
                self.showPetMenu(kind: "roles", near: origin)
            case "back":
                let origin = panel.frame.origin
                self.showPetMenu(kind: "main", near: origin)
            case "hide":
                self.setPetVisible(false)
                self.hidePetContextMenu()
            default:
                if action.hasPrefix("skin:") {
                    let id = String(action.dropFirst(5))
                    self.selectSkin(id)
                    self.hidePetContextMenu()
                }
            }
        }
        if kind == "roles" {
            root = AnyView(PetRoleMenuView(app: self, onPick: handler))
        } else {
            root = AnyView(PetContextMenuView(app: self, onPick: handler))
        }
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        panel.onResign = { [weak self, weak panel] in
            DispatchQueue.main.async {
                if let self, let cur = self.petMenuPanel, cur === panel { self.hidePetContextMenu() }
            }
        }
        // kind == roles: anchor is panel origin passed from caller; main: anchor is mouse location
        var origin: NSPoint
        if kind == "roles" {
            origin = anchor
        } else {
            origin = NSPoint(x: anchor.x - 14, y: anchor.y - size.height + 14)
        }
        let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) ?? NSScreen.main
        if let vis = screen?.visibleFrame {
            origin.x = max(vis.minX + 4, min(origin.x, vis.maxX - size.width - 4))
            origin.y = max(vis.minY + 4, min(origin.y, vis.maxY - size.height - 4))
        }
        panel.setFrameOrigin(origin)
        petMenuPanel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func openSettingsWindow() {
        hideMenuPanel()
        #if PREVIEW
        if let p = PreviewSupport.page { workbench.page = p }
        #endif
        // 主窗口打开期间按普通 App 显示在 Dock，关闭后恢复纯菜单栏模式
        NSApp.setActivationPolicy(.regular)
        if let w = settingsWindow {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let vis = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let winW = min(1260, max(1100, vis.width - 100))
        let winH = min(880, max(760, vis.height - 100))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: winW, height: winH), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "OpenMoyu"
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 1080, height: 720)
        w.appearance = NSAppearance(named: .aqua)
        w.backgroundColor = NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.92, alpha: 1)
        w.titlebarAppearsTransparent = true
        let web = WorkbenchWebController(app: self)
        let vc = WorkbenchWebViewController(webView: web.webView)
        w.contentViewController = vc
        w.setContentSize(NSSize(width: winW, height: winH))
        w.center()
        settingsWindow = w
        workbenchWeb = web
        NotificationCenter.default.addObserver(self, selector: #selector(settingsWindowWillClose(_:)), name: NSWindow.willCloseNotification, object: w)
        w.makeKeyAndOrderFront(nil)
        web.attachWindow(w)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func settingsWindowWillClose(_ note: Notification) {
        guard let w = note.object as? NSWindow, w === settingsWindow else { return }
        NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: w)
        // 真正销毁窗口与设置页（连同动作预览播放器），桌宠和菜单栏继续留在后台
        workbenchWeb?.tearDown()
        workbenchWeb = nil
        DispatchQueue.main.async { [weak self, weak w] in
            guard let w = w else { return }
            w.contentViewController = nil
            if self?.settingsWindow === w {
                self?.settingsWindow = nil
                // 主窗口关掉后退出 Dock，只保留菜单栏图标和桌宠
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
