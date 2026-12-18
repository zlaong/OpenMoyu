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
        "deepseek": ("蓝毛小女仆", "DeepSeek"),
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

    // UI
    var statusItem: NSStatusItem?
    var menuBarFrame = false
    var menuBarTimer: Timer?
    var menuBarMood: Mood?
    var petWindow: PetPanel?
    let petView = PetView(frame: NSRect(x: 0, y: 0, width: 360, height: 300))
    var settingsWindow: NSWindow?
    var globalMouseMonitor: Any?
    var localMouseMonitor: Any?

    // 网络 / 状态机
    struct SessionMeta { var title: String = "未命名会话"; var model: String = ""; var agent: String = "" }
    final class Sig {
        var toolOpen: Int = 0
        var lastDelta: Double = 0
        var lastToolEnd: Double = 0
        /// 当前正在执行的工具名（按开始顺序）
        var openTools: [String] = []
        /// 最近一次工具名，用于收尾窗口内保留图标
        var lastToolName: String? = nil
    }
    struct ToolEvent { var name: String; var at: Double }

    let T_TICK: Double = 0.25
    let T_STABLE: Double = 1.2
    let T_HOLD_WORKING: Double = 2.5
    let T_TAIL_THINKING: Double = 3.0
    let T_RESULT_MAX: Double = 4.0
    let T_DWELL: Double = 4.0
    let T_FORCE_AFTER: Double = 3.0
    let T_ATOMIC: Double = 4.5
    let T_DEDUP: Double = 2.0
    let T_SKIN_DEBOUNCE: Double = 1.2

    let toolNames: [String: String] = [
        "shell": "跑命令", "bash": "跑命令", "read": "读文件", "edit": "改文件", "write": "写文件",
        "apply_patch": "改文件", "grep": "搜代码", "glob": "找文件", "task": "派任务",
        "todowrite": "记待办", "webfetch": "读网页", "list": "列目录", "execute": "执行",
        "question": "等你回答", "skill": "用技能", "browser": "开浏览器",
    ]

    var sessionsMeta: [String: SessionMeta] = [:]
    var running = Set<String>()
    /// 正在等用户确认/回答的会话（权限弹窗或表单提问）
    var awaitingSessions = Set<String>()
    var sigs: [String: Sig] = [:]
    var toolStats: [String: [ToolEvent]] = [:]
    var doneDedup: [String: Double] = [:]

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

    var tickTimer: Timer?
    var sseTask: Task<Void, Never>?
    var lastPublishKey: String = ""
    var lastPublishAt: Double = 0
    var lastState: RuntimeState?
    var lastMenuKey: String = ""

    // 播放器
    var clipGen = 0
    var currentPlayer: AVPlayer?
    var clipObserver: NSObjectProtocol?
    var sleepWorkItem: DispatchWorkItem?
    var rollWorkItem: DispatchWorkItem?
    var sleepStarted = false

    private override init() {
        super.init()
    }

    // MARK: - 启动
    func start() {
        loadManifest()
        loadConfig()
        effectiveSkinId = config.skinMode == "fixed" ? config.skinId : "deepseek"
        createPetWindow()
        createStatusItem()
        installMouseMonitors()
        NotificationCenter.default.addObserver(self, selector: #selector(onPetClicked), name: .petClicked, object: nil)
        petView.onDragStarted = { [weak self] in self?.handleDragStart() }
        petView.onDragEnded = { [weak self] in self?.handleDragEnd() }
        petView.onOpenOpenCode = { [weak self] in self?.openOpenCode() }
        petView.onPlayClip = { [weak self] name, loop, onEnded in self?.playClip(name, loop: loop, onEnded: onEnded) }

        tickTimer = Timer.scheduledTimer(timeInterval: T_TICK, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(tickTimer!, forMode: .common)

        Task { @MainActor in
            await syncSessionsMeta()
            await syncActive(force: true)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                await syncActive()
            }
        }
        Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                await syncSessionsMeta()
            }
        }
        sseTask = Task { @MainActor in
            await runEventStream()
        }
        updateSettingsSnapshot()
        publishState(force: true)
    }

    func stop() {
        tickTimer?.invalidate()
        sseTask?.cancel()
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m) }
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
        saveConfig()
    }

    // MARK: - OpenCode 连接解析
    struct ServerInfo {
        let url: String
        let password: String
    }

    func localServiceInfo() -> ServerInfo? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let files = [
            home.appendingPathComponent(".local/state/opencode/service.json"),
            home.appendingPathComponent(".config/opencode/service.json"),
        ]
        for file in files {
            guard let data = try? Data(contentsOf: file),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let password = obj["password"] as? String else { continue }
            var url = (obj["url"] as? String) ?? "http://127.0.0.1:4096"
            while url.hasSuffix("/") { url.removeLast() }
            return ServerInfo(url: url, password: password)
        }
        return nil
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
        sseTask?.cancel()
        sseTask = nil
        sseConnected = false
        connectErrors = 0
        offlineError = nil
        syncedOnce = false
        running.removeAll()
        sigs.removeAll()
        toolStats.removeAll()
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
        Task { @MainActor in
            await syncSessionsMeta()
            await syncActive(force: true)
        }
        sseTask = Task { @MainActor in
            await runEventStream()
        }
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
            sigs.removeAll()
            toolStats.removeAll()
            curTier = nil
            cand = nil
            pending = nil
            atomic = nil
            syncedOnce = false
            publishState(force: true)
        }
    }

    func syncSessionsMeta() async {
        do {
            let obj = try await ocGet("/api/session?limit=40", timeout: 5)
            guard let root = obj as? [String: Any], let list = root["data"] as? [[String: Any]] else { return }
            var updated: [String: SessionMeta] = [:]
            for s in list {
                guard let id = s["id"] as? String else { continue }
                var meta = SessionMeta()
                meta.title = (s["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "未命名会话"
                meta.model = ((s["model"] as? [String: Any])?["id"] as? String) ?? ""
                meta.agent = (s["agent"] as? String) ?? ""
                updated[id] = meta
            }
            sessionsMeta = updated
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
                running.insert(sid)
                _ = ensureSig(sid)
            }
            let toRemove = running.filter { !activeIds.contains($0) }
            for sid in toRemove {
                running.remove(sid)
                awaitingSessions.remove(sid)
                onCompletion(sid: sid, ok: true, now: now)
            }
            // 轮询兜底：权限请求 / 表单提问挂起时，说明会话在等用户确认
            var waiting = Set<String>()
            if let pobj = try? await ocGet("/api/permission/request", timeout: 2.0) {
                let proot = pobj as? [String: Any]
                let plist = proot?["data"] as? [[String: Any]] ?? []
                for item in plist {
                    if let sid = item["sessionID"] as? String { waiting.insert(sid) }
                }
            }
            for sid in activeIds {
                if let fobj = try? await ocGet("/api/session/\(sid)/form", timeout: 2.0) {
                    let froot = fobj as? [String: Any]
                    let flist = froot?["data"] as? [[String: Any]] ?? []
                    if !flist.isEmpty { waiting.insert(sid) }
                }
            }
            awaitingSessions = waiting
            lastSyncOk = now
            syncedOnce = true
            if force { publishState(force: true) }
        } catch {
            if !sseConnected { markError(error) }
        }
    }

    let workTypes: Set<String> = [
        "session.reasoning.delta", "session.text.delta", "session.reasoning.started", "session.step.started",
        "session.tool.input.started", "session.tool.success", "session.tool.failed",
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
        if type == "permission.asked" || type == "form.created" {
            if let sid = d["sessionID"] as? String {
                awaitingSessions.insert(sid)
                running.insert(sid)
                _ = ensureSig(sid)
                lastAnyActivity = now
                updateLastActive(sid)
                publishState(force: true)
            }
            return
        }
        if type == "permission.replied" || type == "form.replied" || type == "form.cancelled" {
            if let sid = d["sessionID"] as? String {
                awaitingSessions.remove(sid)
                publishState(force: true)
            }
            return
        }
        guard workTypes.contains(type) else { return }
        guard let sid = d["sessionID"] as? String else { return }
        if type == "session.execution.started" {
            running.insert(sid)
            _ = ensureSig(sid)
            lastAnyActivity = now
            updateLastActive(sid)
            return
        }
        if type == "session.execution.succeeded" || type == "session.execution.failed" {
            let ok = type == "session.execution.succeeded"
            let wasActive = running.contains(sid) || sigs[sid] != nil
            running.remove(sid)
            awaitingSessions.remove(sid)
            if wasActive {
                updateLastActive(sid)
                onCompletion(sid: sid, ok: ok, now: now)
            }
            return
        }
        if type == "session.execution.interrupted" {
            running.remove(sid)
            awaitingSessions.remove(sid)
            sigs.removeValue(forKey: sid)
            return
        }
        running.insert(sid)
        let s = ensureSig(sid)
        lastAnyActivity = now
        updateLastActive(sid)
        switch type {
        case "session.reasoning.started", "session.step.started", "session.reasoning.delta", "session.text.delta":
            s.lastDelta = now
        case "session.tool.input.started":
            s.toolOpen += 1
            let name = (d["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "tool"
            s.openTools.append(name)
            s.lastToolName = name
            var list = toolStats[sid] ?? []
            list.append(ToolEvent(name: name, at: now))
            toolStats[sid] = Array(list.suffix(30))
        case "session.tool.success", "session.tool.failed":
            s.toolOpen = max(0, s.toolOpen - 1)
            let doneName = d["name"] as? String
            if let n = doneName, let idx = s.openTools.lastIndex(of: n) {
                s.openTools.remove(at: idx)
            } else if !s.openTools.isEmpty {
                s.openTools.removeLast()
            }
            s.lastToolEnd = now
        default:
            break
        }
        publishState()
    }

    func updateLastActive(_ sid: String) {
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
            guard let key = sig.openTools.last ?? sig.lastToolName else { continue }
            let cnt = sig.openTools.isEmpty ? 1 : sig.openTools.filter { $0 == key }.count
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
            let label = toolNames[name] ?? name
            return c > 1 ? "\(label)×\(c)" : label
        }.joined(separator: "、")
    }

    // MARK: - 状态机
    func activeSessionList() -> [(sid: String, title: String, model: String, agent: String, at: Double)] {
        running.map { sid -> (String, String, String, String, Double) in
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

    func onCompletion(sid: String, ok: Bool, now: Double) {
        if now - (doneDedup[sid] ?? -1e9) < T_DEDUP { return }
        doneDedup[sid] = now
        let meta = metaFor(sid)
        if sid == lastActiveSid || running.isEmpty {
            lastActiveTitle = meta.title
            lastActiveModel = meta.model
        }
        if running.isEmpty && atomic == nil {
            atomic = (kind: ok ? .success : .error, start: now, sid: sid)
            curTier = nil
            cand = nil
            pending = nil
            clipStart = now
        }
    }

    func buildState(now: Double) -> RuntimeState {
        updateEffectiveSkin(now: now)
        let offline = connectErrors >= 2 && !sseConnected
        var mood: Mood = .connecting
        if offline { mood = .offline }
        else if let a = atomic { mood = a.kind }
        else if let c = curTier { mood = c }
        else if syncedOnce { mood = .idle }

        if mood != currentMood {
            currentMood = mood
            moodSince = now
        }
        let actives = activeSessionList()
        let activeModels = activeModelsFor(actives)
        let top = actives.first(where: { $0.sid == lastActiveSid }) ?? actives.first
        let title = top?.title ?? lastActiveTitle
        let model = top?.model ?? lastActiveModel
        let tool = mood == .working ? toolLine() : nil
        let toolKey = mood == .working ? latestToolName() : nil
        let tasks = mood == .working ? activeTasks(actives) : []
        return RuntimeState(
            mood: mood, count: actives.count, title: title, model: model, tool: tool, toolKey: toolKey, tasks: tasks,
            activeModels: activeModels, skinId: effectiveSkinId, skinMode: config.skinMode,
            scale: config.scale, bubbleOpacity: config.bubbleOpacity,
            since: moodSince, error: offline ? (offlineError ?? "连接失败") : nil, now: now
        )
    }

    @objc func tick() {
        let now = nowSec()
        for sid in sigs.keys where !running.contains(sid) { sigs.removeValue(forKey: sid) }
        for (sid, list) in toolStats {
            let kept = list.filter { now - $0.at <= 90 }
            if kept.isEmpty { toolStats.removeValue(forKey: sid) } else { toolStats[sid] = kept }
        }
        doneDedup = doneDedup.filter { now - $0.value <= 60 }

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
        let now = nowSec()
        let st = buildState(now: now)
        let modelsKey = st.activeModels.map { "\($0.skinId):\($0.count)" }.joined(separator: ",")
        let key = "\(st.mood.rawValue)|\(st.count)|\(st.title)|\(st.model)|\(st.tool ?? "")|\(modelsKey)|\(st.skinId)|\(st.skinMode)|\(st.scale)|\(st.since)|\(st.error ?? "")"
        if force || key != lastPublishKey || now - lastPublishAt > 1.0 {
            lastPublishKey = key
            lastPublishAt = now
            lastState = st
            petView.apply(state: st, manifest: manifest)
            refreshTray(state: st)
            updateSettingsSnapshot(state: st)
            if st.mood == .idle || st.mood == .connecting || st.mood == .offline {
                scheduleIdleLife(state: st)
            } else {
                cancelIdleLife()
            }
        }
    }

    // MARK: - 待机动作 / 睡眠 / 点击
    func cancelIdleLife() {
        sleepWorkItem?.cancel()
        sleepWorkItem = nil
        rollWorkItem?.cancel()
        rollWorkItem = nil
        sleepStarted = false
    }

    func scheduleIdleLife(state st: RuntimeState) {
        guard st.mood == .idle, !sleepStarted else { return }
        if rollWorkItem == nil {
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
        if sleepWorkItem == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.sleepWorkItem = nil
                guard let cur = self.lastState, cur.mood == .idle, !self.petView.dragging, let def = self.manifest.skins[self.effectiveSkinId] else { return }
                self.sleepStarted = true
                if let start = def.clips.sleepStart, def.files[start] != nil {
                    self.playClip(start, loop: false) { [weak self] in
                        guard let self = self, self.sleepStarted else { return }
                        self.playClip(def.clips.sleep ?? def.clips.idle, loop: true, onEnded: nil)
                    }
                } else {
                    self.playClip(def.clips.sleep ?? def.clips.idle, loop: true, onEnded: nil)
                }
            }
            sleepWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: work)
        }
    }

    func playRandomIdleAction() {
        guard let def = manifest.skins[effectiveSkinId] else { return }
        let pool = def.random.filter { def.files[$0] != nil }
        guard let name = pool.randomElement() else { return }
        playClip(name, loop: false) { [weak self] in
            guard let self = self, let cur = self.lastState, cur.mood == .idle, !self.sleepStarted, !self.petView.dragging, let curDef = self.manifest.skins[self.effectiveSkinId] else { return }
            self.playClip(curDef.clips.idle, loop: true, onEnded: nil)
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
        let wasSleeping = sleepStarted
        sleepStarted = false
        cancelIdleLife()
        if wasSleeping, let wake = def.clips.sleepWake, def.files[wake] != nil {
            playClip(wake, loop: false) { [weak self] in
                guard let self = self, let cur = self.lastState else { return }
                self.petView.playMoodClip(cur.mood, def: def, force: true)
                self.scheduleIdleLife(state: cur)
            }
            return
        }
        let pool = def.clicks.filter { def.files[$0] != nil }
        if let name = pool.randomElement() {
            playClip(name, loop: false) { [weak self] in
                guard let self = self, let cur = self.lastState else { return }
                if cur.mood == .idle {
                    self.playClip(def.clips.idle, loop: true, onEnded: nil)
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
        if let cur = lastState, let def = manifest.skins[effectiveSkinId] {
            if cur.mood == .idle {
                sleepStarted = false
                playClip(def.clips.idle, loop: true, onEnded: nil)
                scheduleIdleLife(state: cur)
            } else {
                petView.playMoodClip(cur.mood, def: def, force: true)
            }
        }
    }

    // MARK: - 视频播放
    func playClip(_ name: String?, loop: Bool, onEnded: (() -> Void)?) {
        guard let name = name, let def = manifest.skins[effectiveSkinId],
              let rel = def.files[name], let url = mediaURL(rel) else { return }
        clipGen += 1
        let gen = clipGen
        if let obs = clipObserver {
            NotificationCenter.default.removeObserver(obs)
            clipObserver = nil
        }
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = loop ? .none : .pause
        currentPlayer = player
        petView.presentPlayer(player)
        player.play()
        if loop {
            clipObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, self.clipGen == gen, let p = self.currentPlayer else { return }
                    p.seek(to: .zero)
                    p.play()
                }
            }
        } else if let cb = onEnded {
            clipObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self = self, self.clipGen == gen else { return }
                    cb()
                }
            }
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

    func setPetVisible(_ visible: Bool) {
        config.petVisible = visible
        saveConfig()
        if visible {
            petWindow?.orderFrontRegardless()
            if let cur = lastState { petView.apply(state: cur, manifest: manifest) }
        } else {
            cancelIdleLife()
            petWindow?.orderOut(nil)
            currentPlayer?.pause()
        }
        updateSettingsSnapshot()
    }

    func setAlwaysOnTop(_ enabled: Bool) {
        config.alwaysOnTop = enabled
        saveConfig()
        petWindow?.level = enabled ? .floating : .normal
        refreshTray(state: lastState)
    }

    func resetPosition() {
        config.pos = nil
        saveConfig()
        movePetToDefault()
    }

    func isLoginAtStartup() -> Bool {
        SMAppService.mainApp.status == .enabled
    }

    func setLoginAtStartup(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            // 忽略失败
        }
        refreshTray(state: lastState)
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
        snap.skins = skinOrder.compactMap { id in
            guard let def = skinTable[id] else { return nil }
            return SkinOption(id: id, label: def.label, modelLabel: def.modelLabel)
        }
        if let s = st ?? lastState {
            snap.activeModels = s.activeModels
            snap.mood = s.mood
            snap.model = s.model
            snap.tool = s.tool
        }
        if snap != settingsSnapshot {
            settingsSnapshot = snap
        }
    }

    // MARK: - 窗口 / 托盘
    func petDims() -> NSSize {
        NSSize(width: max(1, (360.0 * config.scale).rounded()), height: max(1, (300.0 * config.scale).rounded()))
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
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return NSRect(x: 100, y: 100, width: 360, height: 300) }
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
        if config.petVisible {
            panel.orderFrontRegardless()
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
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            let loc = NSEvent.mouseLocation
            Task { @MainActor in self?.updateMouseAtScreen(loc) }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            let loc = NSEvent.mouseLocation
            Task { @MainActor in self?.updateMouseAtScreen(loc) }
            return event
        }
    }

    func updateMouseAtScreen(_ screenPoint: NSPoint) {
        guard let win = petWindow, config.petVisible else { return }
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
        statusItem = item
        refreshTray(state: lastState)
    }

    /// 干活中、等你确认需要动画；其余状态静止
    func syncMenuBarAnimation(_ mood: Mood) {
        guard mood == .working || mood == .waiting else {
            menuBarTimer?.invalidate()
            menuBarTimer = nil
            menuBarMood = nil
            menuBarFrame = false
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
        let login = isLoginAtStartup()
        let modelsLine = (st?.activeModels ?? []).map { $0.modelLabel.isEmpty ? $0.label : $0.modelLabel }.joined(separator: "、")
        let menuKey = [label, st?.title ?? "", st?.model ?? "", st?.tool ?? "", "\(st?.activeModels.count ?? 0)", "\(st?.count ?? 0)", effectiveSkinId, config.skinMode, "\(config.petVisible)", "\(config.alwaysOnTop)", "\(login)", modelsLine, config.tokenHubUrl].joined(separator: "|")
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
        if menuKey == lastMenuKey { return }
        lastMenuKey = menuKey

        let menu = NSMenu()
        func addHeader(_ text: String) {
            let it = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            it.isEnabled = false
            menu.addItem(it)
        }
        addHeader("OpenMoyu · \(label)")
        if let t = st?.title, !t.isEmpty { addHeader("会话：\(shortTitle(t, 30))") }
        if let m = st?.model, !m.isEmpty { addHeader("模型：\(m)") }
        if let tool = st?.tool, !tool.isEmpty { addHeader("在做什么：\(shortTitle(tool, 30))") }
        let skinLabel = skinTable[effectiveSkinId]?.label ?? effectiveSkinId
        addHeader("形象：\(skinLabel)（\(config.skinMode == "auto" ? "自动" : "固定")）")
        if !modelsLine.isEmpty { addHeader("活跃模型：\(shortTitle(modelsLine, 30))") }
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettingsAction), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let hideShow = NSMenuItem(title: config.petVisible ? "隐藏桌面宠物" : "显示桌面宠物", action: #selector(togglePetVisibleAction), keyEquivalent: "")
        hideShow.target = self
        menu.addItem(hideShow)

        let topItem = NSMenuItem(title: "窗口置顶", action: #selector(toggleAlwaysOnTopAction), keyEquivalent: "")
        topItem.target = self
        topItem.state = config.alwaysOnTop ? .on : .off
        menu.addItem(topItem)

        let resetItem = NSMenuItem(title: "回到默认位置（右下角）", action: #selector(resetPositionAction), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)
        menu.addItem(.separator())

        if !config.tokenHubUrl.isEmpty {
            let hub = NSMenuItem(title: "打开 Token Hub 看板", action: #selector(openTokenHubAction), keyEquivalent: "")
            hub.target = self
            menu.addItem(hub)
        }

        let loginItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleLoginAction), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = login ? .on : .off
        menu.addItem(loginItem)

        let refreshItem = NSMenuItem(title: "立即刷新状态", action: #selector(refreshNowAction), keyEquivalent: "")
        refreshItem.target = self
        menu.addItem(refreshItem)
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 OpenMoyu", action: #selector(quitAction), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
    }

    func shortTitle(_ s: String, _ max: Int) -> String {
        let t = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.count > max ? String(t.prefix(max)) + "…" : t
    }

    @objc func openSettingsAction() { openSettingsWindow() }
    @objc func togglePetVisibleAction() { setPetVisible(!config.petVisible) }
    @objc func toggleAlwaysOnTopAction() { setAlwaysOnTop(!config.alwaysOnTop) }
    @objc func resetPositionAction() { resetPosition() }
    @objc func openTokenHubAction() {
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
        let url = URL(fileURLWithPath: "/Applications/OpenCode.app")
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    func openSettingsWindow() {
        if let w = settingsWindow {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 430, height: 760), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "OpenMoyu · 设置"
        w.isReleasedWhenClosed = false
        w.center()
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(calibratedRed: 15/255, green: 23/255, blue: 38/255, alpha: 1)
        let hosting = NSHostingController(rootView: SettingsView(app: self))
        w.contentViewController = hosting
        settingsWindow = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
