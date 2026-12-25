import Foundation

/// 台词情绪：决定头顶气泡左侧的像素图标与强调色
enum SpeechEmotion: String, Equatable {
    case normal, proud, complain, worry, comfort
}

/// 一句台词（id 递增，PetView 靠它判断是不是新的一句）
struct SpeechLine: Equatable {
    let id: Int
    let text: String
    let emotion: SpeechEmotion
}

/// 任务计划里的一步（来自 OpenCode 的待办工具）
struct PlanStep: Equatable {
    var text: String
    var done: Bool
}

/// 桌宠"看得见"的任务近况：只包含标题、工具名、文件名/命令名、待办、耗时、失败次数，
/// 绝不包含文件内容、对话原文或命令输出。
struct SpeechSnapshot {
    var sessionId: String = ""
    var title: String = ""
    var mood: Mood = .idle
    var toolLabel: String = ""
    var target: String = ""
    var plan: [PlanStep] = []
    var runStartedAt: Double = 0
    var elapsed: Double = 0
    var failures: Int = 0
    var repeatTarget: String = ""
    var repeatCount: Int = 0
    var waitKind: String = ""
    var waitAction: String = ""
    var waitResource: String = ""
    var waitMessage: String = ""
    var errorDetail: String = ""
    var stepCount: Int = 0
    var sessionCount: Int = 0
    var skinId: String = "deepseek"
}

/// 说话配置快照（由 PetController 的 config 提供）
struct TalkConfig {
    var enabled: Bool
    var baseUrl: String
    var model: String
    var apiKey: String
    var cadence: String

    var active: Bool {
        enabled
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// 说话的"导演"：本地规则决定什么时候开口，模型只负责把这一句写成人话。
/// 不填密钥或关闭时整条链路完全不启动，不发任何请求。
@MainActor
final class PetTalker {
    enum Kind {
        case start, stuck, waiting, overtime, done, error, idle
    }

    struct Cadence {
        let minGap: Double
        let window: Double
        let maxCalls: Int
    }

    var configProvider: (() -> TalkConfig)?
    var snapshotProvider: (() -> SpeechSnapshot?)?
    var onLine: ((SpeechLine) -> Void)?

    private var seq = 0
    private var lastMood: Mood?
    private var lastSpokeAt: Double = -1e9
    private var callTimes: [Double] = []
    private var announcedRunKey: String = ""
    private var pendingStart: DispatchWorkItem?
    private var lastStuckAt: Double = -1e9
    private var spokenOvertimeRun: String = ""
    private var idleSpoken = false
    private var inFlight = 0
    private var latestState: RuntimeState?
    private static let maxInFlight = 2

    static func cadence(_ key: String) -> Cadence {
        switch key {
        case "quiet": return Cadence(minGap: 90, window: 600, maxCalls: 2)
        case "chatty": return Cadence(minGap: 20, window: 300, maxCalls: 6)
        default: return Cadence(minGap: 45, window: 300, maxCalls: 3)
        }
    }

    /// 每次状态发布时调用；内部只做轻量判断，真正需要说话时才发请求
    func observe(state st: RuntimeState, now: Double) {
        let mood = st.mood
        latestState = st
        defer { lastMood = mood }

        guard let cfg = configProvider?(), cfg.active else {
            cancelPendingStart()
            announcedRunKey = ""
            idleSpoken = false
            return
        }

        let busy: Set<Mood> = [.working, .thinking, .result]
        let prev = lastMood

        // 空闲闲聊：一直空闲超过 10 分钟，只说一次
        if mood == .idle {
            cancelPendingStart()
            announcedRunKey = ""
            if !idleSpoken, now - st.since >= 600 {
                if fire(.idle, emotion: .normal) { idleSpoken = true }
            }
            return
        }
        idleSpoken = false
        if mood == .connecting || mood == .offline {
            cancelPendingStart()
            return
        }

        // 进入等待 / 完成 / 出错
        if mood != prev {
            if mood == .waiting {
                _ = fire(.waiting, emotion: .worry)
            } else if mood == .success {
                _ = fire(.done, emotion: .proud)
            } else if mood == .error {
                _ = fire(.error, emotion: .comfort)
            }
        }

        guard busy.contains(mood) || mood == .waiting else {
            if !busy.contains(mood) && mood != .waiting { cancelPendingStart() }
            return
        }
        guard let snap = snapshotProvider?() else { return }
        let runKey = "\(snap.sessionId)|\(Int(snap.runStartedAt))"

        // 新的一轮开工：等 1.6 秒让工具先跑起来，再复述"打算怎么干"
        if busy.contains(mood), !runKey.hasPrefix("|"), runKey != announcedRunKey {
            announcedRunKey = runKey
            scheduleStart(runKey: runKey)
        }

        // 卡住：连续失败或对着同一个地方反复改
        if busy.contains(mood) {
            let stuck = snap.failures >= 2 || (snap.repeatCount >= 3 && !snap.repeatTarget.isEmpty)
            if stuck, now - lastStuckAt >= 120 {
                if fire(.stuck, emotion: .complain) { lastStuckAt = now }
            }
            // 拖太久：一轮连续干活超过 5 分钟，只说一次
            if snap.elapsed >= 300, spokenOvertimeRun != runKey {
                if fire(.overtime, emotion: .worry) { spokenOvertimeRun = runKey }
            }
        }
    }

    private func scheduleStart(runKey: String) {
        cancelPendingStart()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingStart = nil
            guard let cfg = self.configProvider?(), cfg.active else { return }
            guard let cur = self.latestState else { return }
            let busy: Set<Mood> = [.working, .thinking, .result]
            guard busy.contains(cur.mood) else { return }
            guard let snap = self.snapshotProvider?() else { return }
            let key = "\(snap.sessionId)|\(Int(snap.runStartedAt))"
            guard key == runKey else { return }
            _ = self.fire(.start, emotion: .normal)
        }
        pendingStart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    private func cancelPendingStart() {
        pendingStart?.cancel()
        pendingStart = nil
    }

    @discardableResult
    private func fire(_ kind: Kind, emotion: SpeechEmotion) -> Bool {
        guard let cfg = configProvider?(), cfg.active else { return false }
        guard inFlight < PetTalker.maxInFlight else { return false }
        guard let snap = snapshotProvider?() else { return false }
        let now = nowSec()
        let cad = PetTalker.cadence(cfg.cadence)
        callTimes.removeAll { now - $0 > cad.window }
        guard now - lastSpokeAt >= cad.minGap, callTimes.count < cad.maxCalls else { return false }
        lastSpokeAt = now
        callTimes.append(now)

        seq += 1
        let id = seq
        let (system, user) = PetTalker.buildPrompt(kind: kind, snap: snap, emotion: emotion)
        inFlight += 1
        // URLSession 的 async 请求本身不占主线程，这里直接挂在主 actor 的 Task 上，回来再更新状态
        Task { [weak self] in
            let text = await PetTalkClient.requestLine(
                baseUrl: cfg.baseUrl, model: cfg.model, apiKey: cfg.apiKey,
                system: system, user: user
            )
            guard let self else { return }
            self.inFlight = max(0, self.inFlight - 1)
            guard let text else { return }
            guard let cur = self.configProvider?(), cur.active else { return }
            self.onLine?(SpeechLine(id: id, text: text, emotion: emotion))
        }
        return true
    }

    // MARK: - 提示词

    static func persona(_ skinId: String) -> (name: String, style: String) {
        switch skinId {
        case "claude":
            return ("花花娘", "温柔体贴、慢条斯理，像大姐姐一样照顾主人；会安抚、会提醒休息，偶尔轻声夸赞，称用户为「你」。")
        case "gpt":
            return ("白龙娘", "自信、干练、带点小骄傲；汇报简洁利落，搞定了会大方邀功，称用户为「你」。")
        case "gemini":
            return ("猫娘", "慵懒、爱吐槽、有点小傲娇；嘴上嫌弃，其实一直在偷偷帮忙，称用户为「主人」。")
        default:
            return ("蓝毛小女仆", "认真、爱操心、嘴硬心软；会认真复述任务进展，偶尔小声吐槽，但始终站在主人这边，称用户为「主人」。")
        }
    }

    private static func sceneName(_ kind: Kind) -> String {
        switch kind {
        case .start: return "开工复述"
        case .stuck: return "卡住吐槽"
        case .waiting: return "等你确认"
        case .overtime: return "拖太久"
        case .done: return "搞定庆祝"
        case .error: return "出错安慰"
        case .idle: return "空闲闲聊"
        }
    }

    private static func sceneInstruction(_ kind: Kind) -> String {
        switch kind {
        case .start: return "刚开工，用一句话复述你理解的「打算怎么干」，让主人知道你有数"
        case .stuck: return "事情卡住了（反复改同一处或连续失败），轻轻吐槽这件事难缠，顺便给自己和主人打气"
        case .waiting: return "轮到主人确认或回答，提醒主人过来看一眼"
        case .overtime: return "这一轮拖得有点久，小声抱怨等得腿酸，或者催一催"
        case .done: return "搞定了，简短庆祝并求夸"
        case .error: return "出错了，先安慰主人，再表示没关系、可以重来"
        case .idle: return "没在干活，随口和主人搭一句话（困了、摸鱼、关心都行）"
        }
    }

    private static func emotionGuidance(_ emotion: SpeechEmotion) -> String {
        switch emotion {
        case .normal: return "语气认真、自然，像在旁边随口汇报或搭话"
        case .proud: return "语气得意、开心，可以求夸"
        case .complain: return "语气是小小的抱怨吐槽，但别刻薄、别怪主人"
        case .worry: return "语气有点着急或担心，像在催主人、提醒主人"
        case .comfort: return "语气温柔打气，先安慰主人"
        }
    }

    static func buildPrompt(kind: Kind, snap: SpeechSnapshot, emotion: SpeechEmotion) -> (String, String) {
        let p = persona(snap.skinId)
        let system = """
        你是桌面宠物「\(p.name)」，\(p.style)
        你在主人的电脑桌面上陪着 ta 用 AI 写代码，现在要根据「任务近况」说一句应景的话。
        硬性要求：
        1. 只输出这一句台词本身：不要引号、不要括号动作描写、不要表情符号、不要换行、不要解释。
        2. 15 到 30 个汉字，自然的中文口语，可以带一个语气词。
        3. 必须扣住任务近况里的具体内容（提到具体在做什么、改什么、卡在哪），不要空泛。
        4. \(emotionGuidance(emotion))
        """

        var lines: [String] = []
        lines.append("场景：\(sceneName(kind)) —— \(sceneInstruction(kind))")
        if kind == .idle {
            lines.append("任务近况：主人现在没在干活，桌面很安静。")
        } else {
            lines.append("任务近况：")
            if !snap.title.isEmpty { lines.append("- 对话主题：\(snap.title)") }
            let doing = [snap.toolLabel, snap.target.isEmpty ? "" : "（\(snap.target)）"].joined()
            if !doing.isEmpty { lines.append("- 正在做：\(doing)") }
            let done = snap.plan.filter { $0.done }.map(\.text).prefix(3)
            let todo = snap.plan.filter { !$0.done }.map(\.text).prefix(4)
            if !done.isEmpty { lines.append("- 计划里已经做完：\(done.joined(separator: "、"))") }
            if !todo.isEmpty { lines.append("- 计划里接下来要做：\(todo.joined(separator: "、"))") }
            if snap.elapsed >= 5 {
                let mins = Int(snap.elapsed) / 60
                let secs = Int(snap.elapsed) % 60
                lines.append("- 这一轮已经干了 \(mins) 分 \(secs) 秒，走了 \(max(1, snap.stepCount)) 步")
            }
            if snap.failures > 0 { lines.append("- 最近两分钟内失败了 \(snap.failures) 次") }
            if snap.repeatCount >= 2, !snap.repeatTarget.isEmpty {
                lines.append("- 同一个地方已经动了 \(snap.repeatCount) 次：\(snap.repeatTarget)")
            }
            if kind == .waiting {
                let what = snap.waitKind == "form" ? "回答问题" : "确认操作"
                let detail = [snap.waitAction, snap.waitResource].filter { !$0.isEmpty }.joined(separator: " ")
                lines.append("- 在等主人：\(what) \(detail)".trimmingCharacters(in: .whitespaces))
            }
            if kind == .error, !snap.errorDetail.isEmpty {
                lines.append("- 报错信息：\(snap.errorDetail)")
            }
            if snap.sessionCount > 1 { lines.append("- 同时还有 \(snap.sessionCount - 1) 个对话在跑") }
        }
        return (system, lines.joined(separator: "\n"))
    }
}

// MARK: - 模型通道（OpenAI 兼容 chat/completions，独立密钥，不走 OpenCode）

enum PetTalkClient {
    static func endpoint(_ baseUrl: String) -> URL? {
        var u = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while u.hasSuffix("/") { u.removeLast() }
        guard !u.isEmpty else { return nil }
        if u.hasSuffix("/chat/completions") { return URL(string: u) }
        return URL(string: u + "/chat/completions")
    }

    private static func payload(url: URL, model: String, system: String, user: String, maxTokens: Int) -> Data? {
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user],
            ],
            "temperature": 0.9,
            "max_tokens": maxTokens,
            "stream": false,
        ]
        // 百炼的 DeepSeek Flash 默认会先想一大段再回答，一句台词会被思考耗光 token 导致正文为空；
        // 百炼系域名统一关掉思考，其他 OpenAI 兼容服务不传这个字段以免不认。
        if let host = url.host?.lowercased(), host.hasSuffix("aliyuncs.com") {
            body["enable_thinking"] = false
        }
        return try? JSONSerialization.data(withJSONObject: body)
    }

    private static func errorMessage(from data: Data) -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if let err = obj["error"] as? [String: Any], let m = err["message"] as? String { return String(m.prefix(90)) }
        if let m = obj["message"] as? String { return String(m.prefix(90)) }
        return ""
    }

    private static func makeRequest(url: URL, apiKey: String, body: Data, timeout: Double) -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        req.httpBody = body
        return req
    }

    private static func parseContent(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let content = msg["content"] as? String
        else { return nil }
        return clean(content)
    }

    /// 要一句台词；任何失败/超时都返回 nil（当没这句，不报错不打扰）
    static func requestLine(baseUrl: String, model: String, apiKey: String, system: String, user: String) async -> String? {
        guard let url = endpoint(baseUrl), let body = payload(url: url, model: model, system: system, user: user, maxTokens: 160) else { return nil }
        let req = makeRequest(url: url, apiKey: apiKey, body: body, timeout: 9)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200
        else { return nil }
        return parseContent(data)
    }

    /// 设置页「测试一下」
    static func test(baseUrl: String, model: String, apiKey: String) async -> String {
        let urlText = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelText = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let keyText = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if urlText.isEmpty { return "请先填写服务地址" }
        let lower = urlText.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://"), let url = endpoint(urlText) else {
            return "服务地址需要以 http:// 或 https:// 开头"
        }
        if modelText.isEmpty { return "请先填写模型名" }
        if keyText.isEmpty { return "请先填写密钥" }
        guard let body = payload(url: url, model: modelText, system: "你是一个测试助手。", user: "请只回复两个字：你好", maxTokens: 32) else {
            return "请求构造失败"
        }
        do {
            let (data, resp) = try await URLSession.shared.data(for: makeRequest(url: url, apiKey: keyText, body: body, timeout: 12))
            guard let http = resp as? HTTPURLResponse else { return "连接失败：没有收到响应" }
            if http.statusCode != 200 {
                let detail = errorMessage(from: data)
                return "连接失败：HTTP \(http.statusCode)\(detail.isEmpty ? "" : " · \(detail)")"
            }
            if let text = parseContent(data) {
                return "连接成功 · 模型回复：\(text)"
            }
            return "连接成功，但模型没有返回文字内容"
        } catch {
            if error is CancellationError { return "测试超时" }
            return "连接失败：\((error as NSError).localizedDescription)"
        }
    }

    /// 清理模型输出：只留一句、去掉引号/前缀、限制长度
    static func clean(_ raw: String) -> String? {
        let lines = raw.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard var s = lines.first else { return nil }
        for prefix in ["台词：", "台词:", "回答：", "回答:", "小女仆：", "桌宠：", "花花娘：", "白龙娘：", "猫娘："] {
            if s.hasPrefix(prefix) { s = String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces) }
        }
        let pairs: [(Character, Character)] = [
            ("“", "”"), ("\"", "\""), ("「", "」"), ("『", "』"), ("'", "'"), ("（", "）"), ("(", ")"),
        ]
        var changed = true
        while changed && s.count >= 2 {
            changed = false
            for (l, r) in pairs where s.first == l && s.last == r {
                s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                changed = true
            }
        }
        s = s.replacingOccurrences(of: "**", with: "")
        if s.count > 40 { s = String(s.prefix(40)) + "…" }
        return s.isEmpty ? nil : s
    }
}
