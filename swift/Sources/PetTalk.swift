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
    /// 主人最近一次有实质内容的输入（来自会话消息，不是自动生成的会话标题）
    var goal: String = ""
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
    var visible: Bool = true
    var tone: String = "normal"
    var eventSummary: Bool = true
    var eventWait: Bool = true
    var eventResult: Bool = true
    var eventProgress: Bool = true
    var eventIdle: Bool = false

    var active: Bool {
        enabled
            && visible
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
        case start, stuck, waiting, overtime, progress, done, error, idle
    }

    struct Cadence {
        let minGap: Double
        let window: Double
        let maxCalls: Int
    }

    var configProvider: (() -> TalkConfig)?
    var snapshotProvider: (() -> SpeechSnapshot?)?
    var onLine: ((SpeechLine) -> Void)?
    /// 每次真正发出并拿到用量的请求回调（模型名 + token 用量），供本地统计
    var onUsage: ((String, TalkUsage) -> Void)?

    private var seq = 0
    private var lastMood: Mood?
    private var lastSpokeAt: Double = -1e9
    private var callTimes: [Double] = []
    private var announcedRunKey: String = ""
    private var pendingStart: DispatchWorkItem?
    private var lastStuckAt: Double = -1e9
    private var spokenOvertimeRun: String = ""
    private var progressRunKey: String = ""
    private var lastProgressAt: Double = -1e9
    private var planLastAt: Double = -1e9
    private var planTimes: [Double] = []
    private var planSpokenRunKey: String = ""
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

    /// 思考完说计划的节奏单独算：不受"情绪时刻"的 45 秒冷却限制，但也不能刷屏
    static func planCadence(_ key: String) -> Cadence {
        switch key {
        case "quiet": return Cadence(minGap: 30, window: 300, maxCalls: 4)
        case "chatty": return Cadence(minGap: 5, window: 300, maxCalls: 15)
        default: return Cadence(minGap: 10, window: 300, maxCalls: 8)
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
            progressRunKey = ""
            idleSpoken = false
            return
        }

        let busy: Set<Mood> = [.working, .thinking, .result]
        let prev = lastMood

        // 空闲闲聊：一直空闲超过 10 分钟，只说一次
        if mood == .idle {
            cancelPendingStart()
            announcedRunKey = ""
            progressRunKey = ""
            if cfg.eventIdle, !idleSpoken, now - st.since >= 600 {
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
            if mood == .waiting, cfg.eventWait {
                _ = fire(.waiting, emotion: .worry, urgent: true)
            } else if mood == .success, cfg.eventResult {
                _ = fire(.done, emotion: .proud, urgent: true)
            } else if mood == .error, cfg.eventResult {
                _ = fire(.error, emotion: .comfort, urgent: true)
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
            if cfg.eventSummary { scheduleStart(runKey: runKey) }
        }

        // 卡住属于阶段总结
        if busy.contains(mood), cfg.eventSummary {
            let stuck = snap.failures >= 2 || (snap.repeatCount >= 3 && !snap.repeatTarget.isEmpty)
            if stuck, now - lastStuckAt >= 120 {
                if fire(.stuck, emotion: .complain) { lastStuckAt = now }
            }
        }
        // 拖太久 / 定期进度汇报：属于定期进度汇报
        if busy.contains(mood), cfg.eventProgress {
            // 拖太久：一轮连续干活超过 5 分钟，只说一次
            if snap.elapsed >= 300, spokenOvertimeRun != runKey {
                if fire(.overtime, emotion: .worry) { spokenOvertimeRun = runKey }
            }
            // 进度汇报：活干久了偶尔报一下做到哪了（每 2.5 分钟一次，至少干满 2 分钟才报）
            if progressRunKey != runKey {
                progressRunKey = runKey
                lastProgressAt = now
            }
            if snap.elapsed >= 120, now - lastProgressAt >= 150 {
                if fire(.progress, emotion: .normal) { lastProgressAt = now }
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
            guard key == runKey, self.planSpokenRunKey != runKey else { return }
            _ = self.fire(.start, emotion: .normal)
        }
        pendingStart = work
        // 兜底：先等 6 秒，给"思考完总结计划"让路；没有思考文本的模型才会用到开工复述
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: work)
    }

    private func cancelPendingStart() {
        pendingStart?.cancel()
        pendingStart = nil
    }

    @discardableResult
    private func fire(_ kind: Kind, emotion: SpeechEmotion, urgent: Bool = false) -> Bool {
        guard let cfg = configProvider?(), cfg.active else { return false }
        guard inFlight < PetTalker.maxInFlight else { return false }
        guard let snap = snapshotProvider?() else { return false }
        let now = nowSec()
        let cad = PetTalker.cadence(cfg.cadence)
        callTimes.removeAll { now - $0 > cad.window }
        // 等你确认 / 搞定 / 出错 属于重要时刻，不受"两句至少隔 45 秒"的限制
        if !urgent {
            guard now - lastSpokeAt >= cad.minGap, callTimes.count < cad.maxCalls else { return false }
        }
        lastSpokeAt = now
        callTimes.append(now)

        seq += 1
        let id = seq
        let modelName = cfg.model
        let (system, user) = PetTalker.buildPrompt(kind: kind, snap: snap, emotion: emotion, tone: cfg.tone)
        inFlight += 1
        // URLSession 的 async 请求本身不占主线程，这里直接挂在主 actor 的 Task 上，回来再更新状态
        Task { [weak self] in
            let result = await PetTalkClient.requestLine(
                baseUrl: cfg.baseUrl, model: cfg.model, apiKey: cfg.apiKey,
                system: system, user: user
            )
            guard let self else { return }
            self.inFlight = max(0, self.inFlight - 1)
            if let usage = result.usage { self.onUsage?(modelName, usage) }
            guard let text = result.line else { return }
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
            return ("大肥鱼", "认真、爱操心、嘴硬心软；会认真复述任务进展，偶尔小声吐槽，但始终站在主人这边，称用户为「主人」。")
        }
    }

    private static func sceneName(_ kind: Kind) -> String {
        switch kind {
        case .start: return "开工复述"
        case .stuck: return "卡住吐槽"
        case .waiting: return "等你确认"
        case .overtime: return "拖太久"
        case .progress: return "进度汇报"
        case .done: return "搞定庆祝"
        case .error: return "出错安慰"
        case .idle: return "空闲闲聊"
        }
    }

    private static func sceneInstruction(_ kind: Kind) -> String {
        switch kind {
        case .start: return "刚开工，根据主人刚交代的任务，用一句话复述你打算怎么干"
        case .stuck: return "事情卡住了（反复改同一处或连续失败），轻轻吐槽这件事难缠，顺便给自己和主人打气"
        case .waiting: return "轮到主人确认或回答，提醒主人过来看一眼"
        case .overtime: return "这一轮拖得有点久，小声抱怨等得腿酸，或者催一催"
        case .progress: return "活已经干了一会儿，围绕主人交代的任务，简短汇报现在做到哪一步、接下来要做什么，不要复述整个计划"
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

    /// 编程助手一轮思考结束时调用：把刚想完的思路压成一句"接下来打算怎么做"，显性显示出来
    func noteReasoningEnded(text: String) {
        guard let cfg = configProvider?(), cfg.active, cfg.eventSummary else { return }
        guard inFlight < PetTalker.maxInFlight else { return }
        let reasoning = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard reasoning.count >= 40 else { return }   // 太短的思考没啥好总结
        let now = nowSec()
        let cad = PetTalker.planCadence(cfg.cadence)
        planTimes.removeAll { now - $0 > cad.window }
        guard now - planLastAt >= cad.minGap, planTimes.count < cad.maxCalls else { return }
        planLastAt = now
        planTimes.append(now)
        // 有思考总结了，就不需要再发兜底的"开工复述"
        cancelPendingStart()
        let snap = snapshotProvider?()
        let runKey = snap.map { "\($0.sessionId)|\(Int($0.runStartedAt))" } ?? ""
        planSpokenRunKey = runKey
        let excerpt = reasoning.count > 900 ? String(reasoning.suffix(900)) : reasoning
        let modelName = cfg.model
        let (system, user) = PetTalker.buildPlanPrompt(reasoning: excerpt, snap: snap, emotion: .normal, tone: cfg.tone)
        seq += 1
        let id = seq
        inFlight += 1
        Task { [weak self] in
            let result = await PetTalkClient.requestLine(
                baseUrl: cfg.baseUrl, model: cfg.model, apiKey: cfg.apiKey,
                system: system, user: user
            )
            guard let self else { return }
            self.inFlight = max(0, self.inFlight - 1)
            if let usage = result.usage { self.onUsage?(modelName, usage) }
            guard let line = result.line, let cur = self.configProvider?(), cur.active else { return }
            self.onLine?(SpeechLine(id: id, text: line, emotion: .normal))
        }
    }

    /// 思考完总结的提示词：基于助手刚想完的思路，只取"接下来要做什么"
    static func toneGuidance(_ tone: String) -> String {
        switch tone {
        case "tease": return "整体语气可以带一点轻微吐槽和傲娇，但不要刻薄、不要怪主人"
        case "encourage": return "整体语气多给鼓励和安慰，温柔打气，别给主人压力"
        default: return "整体语气认真自然、像陪在旁边的伙伴"
        }
    }

    static func buildPlanPrompt(reasoning: String, snap: SpeechSnapshot?, emotion: SpeechEmotion, tone: String = "normal") -> (String, String) {
        let p = persona(snap?.skinId ?? "deepseek")
        let system = """
        你是桌面宠物「\(p.name)」，\(p.style)
        你在主人的电脑桌面上陪着 ta 用 AI 写代码。编程助手刚刚想完一段思路，现在请你用一句话告诉主人：它接下来打算怎么做。
        硬性要求：
        1. 只输出这一句台词本身：不要引号、不要括号动作描写、不要表情符号、不要换行、不要解释。
        2. 要短：10 个字左右，连同标点最多 16 个字，超过就算不合格；只说一个动作，不要罗列两件事，宁短勿长。
        3. 直接用动作开头说接下来要做什么，像自己嘀咕一句：比如「查下 auth.ts 的令牌校验」「先跑一遍登录测试」「补一个过期令牌的测试」；不要用「它要…」「它打算…」这种第三人称转述，不要照抄原文、不要空泛。
        4. \(emotionGuidance(emotion))；\(toneGuidance(tone))
        5. 用 [[ ]] 包住句子里最多一处最想让主人看到的关键短语（2~8 个字，如「先跑 [[登录测试]]」）；只在确实有重点时用，不要每句都用，不要使用其他 Markdown 符号。
        """
        var lines: [String] = []
        lines.append("场景：思考完了 —— 用一句话总结助手接下来打算怎么做")
        if let snap {
            if !snap.goal.isEmpty {
                lines.append("- 主人交代的任务：\(snap.goal)")
            } else if !snap.title.isEmpty {
                lines.append("- 对话主题（仅供参考）：\(snap.title)")
            }
            if !snap.toolLabel.isEmpty {
                let doing = [snap.toolLabel, snap.target.isEmpty ? "" : "（\(snap.target)）"].joined()
                lines.append("- 最近在做的：\(doing)")
            }
        }
        lines.append("- 助手刚才的思路（可能很长、可能是英文，只取它接下来打算做什么）：")
        lines.append(reasoning)
        return (system, lines.joined(separator: "\n"))
    }

    static func buildPrompt(kind: Kind, snap: SpeechSnapshot, emotion: SpeechEmotion, tone: String = "normal") -> (String, String) {
        let p = persona(snap.skinId)
        let system = """
        你是桌面宠物「\(p.name)」，\(p.style)
        你在主人的电脑桌面上陪着 ta 用 AI 写代码，现在要根据「任务近况」说一句应景的话。
        硬性要求：
        1. 只输出这一句台词本身：不要引号、不要括号动作描写、不要表情符号、不要换行、不要解释。
        2. 要短：10 个字左右，连同标点最多 16 个字，超过就算不合格；只说一个动作，不要罗列两件事，宁短勿长。
        3. 必须扣住任务近况里的具体内容（主人交代的任务、正在做什么、改什么、卡在哪），不要拿对话标题代替任务内容，也不要空泛。
        4. \(emotionGuidance(emotion))；\(toneGuidance(tone))
        5. 用 [[ ]] 包住句子里最多一处最想让主人看到的关键短语（2~8 个字，如「补一个 [[过期令牌的测试]]」）；只在确实有重点时用，不要每句都用，不要使用其他 Markdown 符号。
        """

        var lines: [String] = []
        lines.append("场景：\(sceneName(kind)) —— \(sceneInstruction(kind))")
        if kind == .idle {
            lines.append("任务近况：主人现在没在干活，桌面很安静。")
        } else {
            lines.append("任务近况：")
            if !snap.goal.isEmpty {
                lines.append("- 主人刚交代的任务：\(snap.goal)")
            } else if !snap.title.isEmpty {
                // 还没拿到主人输入时才退回对话标题（标题是自动起的，可能滞后）
                lines.append("- 对话主题（仅供参考）：\(snap.title)")
            }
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

    private static func parseContent(_ obj: [String: Any]) -> String? {
        guard let choices = obj["choices"] as? [[String: Any]],
              let msg = choices.first?["message"] as? [String: Any],
              let content = msg["content"] as? String
        else { return nil }
        return clean(content)
    }

    private static func parseContent(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return parseContent(obj)
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }

    /// 从兼容 OpenAI 的 usage 字段里取 token 用量；缓存命中兼容两种常见写法
    static func parseUsage(_ obj: [String: Any]) -> TalkUsage? {
        guard let u = obj["usage"] as? [String: Any] else { return nil }
        let input = intValue(u["prompt_tokens"]) ?? intValue(u["input_tokens"]) ?? 0
        let output = intValue(u["completion_tokens"]) ?? intValue(u["output_tokens"]) ?? 0
        guard input > 0 || output > 0 else { return nil }
        var cached = 0
        if let details = u["prompt_tokens_details"] as? [String: Any] {
            cached = intValue(details["cached_tokens"]) ?? 0
        }
        if let hit = intValue(u["prompt_cache_hit_tokens"]) {
            cached = max(cached, hit)
        }
        return TalkUsage(inputTokens: max(0, input), outputTokens: max(0, output), cachedTokens: min(max(0, cached), max(0, input)))
    }

    /// 要一句台词；任何失败/超时都返回 nil（当没这句，不报错不打扰）
    static func requestLine(baseUrl: String, model: String, apiKey: String, system: String, user: String) async -> (line: String?, usage: TalkUsage?) {
        guard let url = endpoint(baseUrl), let body = payload(url: url, model: model, system: system, user: user, maxTokens: 32) else { return (nil, nil) }
        let req = makeRequest(url: url, apiKey: apiKey, body: body, timeout: 9)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return (nil, nil) }
        return (parseContent(obj), parseUsage(obj))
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
        // 不要"它要… / 它打算…"这种第三人称转述，直接说动作
        let thirdPerson = ["它要", "它打算", "它准备", "它会", "它想", "它先", "助手要", "助手打算", "助手准备", "助手会", "助手想", "助手"]
        var stripped = true
        while stripped {
            stripped = false
            for lead in thirdPerson where s.hasPrefix(lead) {
                let rest = String(s.dropFirst(lead.count)).trimmingCharacters(in: .whitespaces)
                if rest.count >= 2 {
                    s = rest
                    stripped = true
                    break
                }
            }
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
        // 模型偶尔还是用 Markdown 粗体：转成统一的 [[重点]] 标记，保留双色高亮
        if s.contains("**") {
            let parts = s.components(separatedBy: "**")
            var rebuilt = parts[0]
            var highlighting = true
            for part in parts.dropFirst() {
                rebuilt += (highlighting ? "[[" : "]]") + part
                highlighting.toggle()
            }
            if !highlighting { rebuilt += "]]" }
            s = rebuilt
        }
        // 按去标记后的可见字数限长，避免把 [[/]] 截断成半截符号
        let plainCount = s.replacingOccurrences(of: "[[", with: "").replacingOccurrences(of: "]]", with: "").count
        if plainCount > 28 {
            var cut = ""
            var visible = 0
            var open = 0
            var i = s.startIndex
            while i < s.endIndex && visible < 28 {
                if s[i...].hasPrefix("[[") {
                    cut += "[["
                    open += 1
                    i = s.index(i, offsetBy: 2)
                } else if s[i...].hasPrefix("]]") {
                    cut += "]]"
                    open = max(0, open - 1)
                    i = s.index(i, offsetBy: 2)
                } else {
                    cut.append(s[i])
                    visible += 1
                    i = s.index(after: i)
                }
            }
            if open > 0 { cut += "]]" }
            s = cut + "…"
        }
        return s.isEmpty ? nil : s
    }
}
