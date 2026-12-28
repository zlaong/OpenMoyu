import Foundation
import Combine

func nowSec() -> Double { Date().timeIntervalSinceReferenceDate }

/// 桌宠说话默认走百炼的 DeepSeek Flash（与 OpenCode 里起标题用的小模型一致），密钥单独填在 OpenMoyu 里。
/// 普通 sk-ws- 工作空间 Key 直接配 DashScope 官方兼容域名即可（工作空间专属域名认的鉴权方式不同，直连会 401）。
let defaultSayBaseUrl = "https://dashscope.aliyuncs.com/compatible-mode/v1"
/// 旧版本默认填过的专属域名：启动时自动迁回官方域名，避免用户还得手动改
let legacySayBaseUrl = "https://llm-t7leir97nr80o2nc.cn-beijing.maas.aliyuncs.com/compatible-mode/v1"
let defaultSayModel = "deepseek-v4.1-flash-1214"
/// 默认按 DeepSeek-V4.1-Flash 忙时价（元 / 百万 token）估算，可在设置里修改
let defaultSayPriceInput: Double = 2.0
let defaultSayPriceOutput: Double = 8.0
let defaultSayPriceCache: Double = 0.04

/// 一次桌宠说话请求的 token 用量（来自服务端返回的 usage）
struct TalkUsage: Equatable {
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cachedTokens: Int = 0
}

/// 某一天累计的桌宠说话消耗
struct TalkUsageTotals: Codable, Equatable {
    var calls: Int = 0
    var inputTokens: Int = 0
    var outputTokens: Int = 0
    var cachedTokens: Int = 0
}

struct TalkUsageSummary: Equatable {
    var today = TalkUsageTotals()
    var week = TalkUsageTotals()
    var all = TalkUsageTotals()
}

struct PetPos: Codable {
    var x: Double
    var y: Double
}

struct PetConfig: Codable {
    var connectionMode: String = "local"
    var opencodeUrl: String = ""
    var opencodePassword: String = ""
    var tokenHubUrl: String = ""
    var petVisible: Bool = true
    var alwaysOnTop: Bool = true
    var pos: PetPos? = nil
    var skinMode: String = "auto"
    var skinId: String = "deepseek"
    var scale: Double = 1.0
    var bubbleOpacity: Double = 1.0
    var glowIntensity: Double = 0.65
    var glowRadius: Double = 8.0
    var glowEnabled: Bool = true
    var lowFrameRate: Bool = false
    var simpleShadow: Bool = false
    var idleSleepMinutes: Int = 5
    // 桌宠说话：独立密钥，关闭或没填密钥时完全不启用
    var sayEnabled: Bool = false
    var sayBaseUrl: String = defaultSayBaseUrl
    var sayModel: String = defaultSayModel
    var sayApiKey: String = ""
    var sayCadence: String = "normal"
    var sayPriceInput: Double = defaultSayPriceInput
    var sayPriceOutput: Double = defaultSayPriceOutput
    var sayPriceCache: Double = defaultSayPriceCache

    enum CodingKeys: String, CodingKey {
        case connectionMode, opencodeUrl, opencodePassword, tokenHubUrl, petVisible, alwaysOnTop, pos, skinMode, skinId, scale, bubbleOpacity, glowIntensity, glowRadius, glowEnabled, lowFrameRate, simpleShadow, idleSleepMinutes
        case sayEnabled, sayBaseUrl, sayModel, sayApiKey, sayCadence
        case sayPriceInput, sayPriceOutput, sayPriceCache
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let savedUrl = try c.decodeIfPresent(String.self, forKey: .opencodeUrl)
        let savedPwd = try c.decodeIfPresent(String.self, forKey: .opencodePassword)
        let savedMode = try c.decodeIfPresent(String.self, forKey: .connectionMode)
        if let m = savedMode, m == "local" || m == "custom" {
            connectionMode = m
        } else {
            // 旧版本没连接模式：填过远程地址/密码的按自定义，否则默认本地
            connectionMode = ((savedUrl ?? "").isEmpty && (savedPwd ?? "").isEmpty) ? "local" : "custom"
        }
        opencodeUrl = (savedUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        opencodePassword = savedPwd ?? ""
        tokenHubUrl = (try c.decodeIfPresent(String.self, forKey: .tokenHubUrl) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        petVisible = try c.decodeIfPresent(Bool.self, forKey: .petVisible) ?? true
        alwaysOnTop = try c.decodeIfPresent(Bool.self, forKey: .alwaysOnTop) ?? true
        pos = try c.decodeIfPresent(PetPos.self, forKey: .pos)
        skinMode = try c.decodeIfPresent(String.self, forKey: .skinMode) ?? "auto"
        skinId = try c.decodeIfPresent(String.self, forKey: .skinId) ?? "deepseek"
        scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? 1.0
        bubbleOpacity = try c.decodeIfPresent(Double.self, forKey: .bubbleOpacity) ?? 1.0
        glowIntensity = try c.decodeIfPresent(Double.self, forKey: .glowIntensity) ?? 0.65
        glowRadius = try c.decodeIfPresent(Double.self, forKey: .glowRadius) ?? 8.0
        glowEnabled = try c.decodeIfPresent(Bool.self, forKey: .glowEnabled) ?? true
        lowFrameRate = try c.decodeIfPresent(Bool.self, forKey: .lowFrameRate) ?? false
        simpleShadow = try c.decodeIfPresent(Bool.self, forKey: .simpleShadow) ?? false
        idleSleepMinutes = try c.decodeIfPresent(Int.self, forKey: .idleSleepMinutes) ?? 5
        sayEnabled = try c.decodeIfPresent(Bool.self, forKey: .sayEnabled) ?? false
        let savedSayUrl = (try c.decodeIfPresent(String.self, forKey: .sayBaseUrl) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        sayBaseUrl = (savedSayUrl.isEmpty || savedSayUrl == legacySayBaseUrl) ? defaultSayBaseUrl : savedSayUrl
        let savedSayModel = (try c.decodeIfPresent(String.self, forKey: .sayModel) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        sayModel = savedSayModel.isEmpty ? defaultSayModel : savedSayModel
        sayApiKey = try c.decodeIfPresent(String.self, forKey: .sayApiKey) ?? ""
        let savedCadence = try c.decodeIfPresent(String.self, forKey: .sayCadence) ?? "normal"
        sayCadence = ["quiet", "normal", "chatty"].contains(savedCadence) ? savedCadence : "normal"
        sayPriceInput = max(0, try c.decodeIfPresent(Double.self, forKey: .sayPriceInput) ?? defaultSayPriceInput)
        sayPriceOutput = max(0, try c.decodeIfPresent(Double.self, forKey: .sayPriceOutput) ?? defaultSayPriceOutput)
        sayPriceCache = max(0, try c.decodeIfPresent(Double.self, forKey: .sayPriceCache) ?? defaultSayPriceCache)
    }
}

struct SkinClips: Codable {
    let idle: String
    let sleep: String?
    let sleepStart: String?
    let sleepWake: String?
    let drag: String?
    let thinking: String?
    let working: String?
    let workingEdit: String?
    let workingSearch: String?
    let result: String?
    let waiting: String?
    let success: String?
    let error: String?

    func workingClip(for variant: String) -> String? {
        switch variant {
        case "write": return workingEdit ?? working
        case "search": return workingSearch ?? working
        default: return working
        }
    }

    func clip(for mood: Mood) -> String? {
        switch mood {
        case .working: return working
        case .thinking: return thinking
        case .result: return result
        case .waiting: return waiting
        case .success: return success
        case .error: return error
        case .offline: return error
        case .connecting: return thinking
        case .idle: return idle
        }
    }
}

struct SkinDef: Codable {
    let label: String
    let modelLabel: String
    let files: [String: String]
    let alphaFiles: [String: String]?
    let combined: [String]?
    let clips: SkinClips
    let clicks: [String]
    let random: [String]
    let crops: [String: [Double]]?
    let clipPools: [String: [String]]?
    let durations: [String: Double]?

    func usesCombined(_ clip: String) -> Bool {
        combined?.contains(clip) ?? false
    }
}

struct SkinManifest: Codable {
    let skins: [String: SkinDef]
}

struct SkinOption: Identifiable, Equatable {
    let id: String
    let label: String
    let modelLabel: String
}

/// 头顶状态栏里的一个任务位：当前动作的工具原始名、同类动作次数、会话标题
struct ActiveTaskInfo: Equatable {
    var toolKey: String
    var toolCount: Int
    var title: String
}

struct ActiveModelInfo: Equatable {
    var skinId: String
    var label: String
    var modelLabel: String
    var model: String
    var count: Int
}

struct SessionInfoItem: Equatable {
    var title: String
    var model: String
    var agent: String
}

struct SessionStepInfo: Equatable, Identifiable {
    var id: String
    var state: String
    var name: String
    var label: String
    var detail: String
    var mono: Bool
    var failed: Bool = false
    var colorHex: String
}

struct ActiveSessionProgress: Equatable, Identifiable {
    var id: String
    var title: String
    var model: String
    var agent: String
    var skinId: String
    var status: String
    var statusLabel: String
    var startedAt: Double
    var steps: [SessionStepInfo]
}

struct FormFieldOption: Equatable, Identifiable {
    var value: String
    var label: String
    var detail: String
    var id: String { value }
}

struct FormFieldItem: Equatable, Identifiable {
    var key: String
    var type: String
    var title: String
    var detail: String
    var required: Bool
    var placeholder: String
    var custom: Bool
    var url: String
    var options: [FormFieldOption]
    var id: String { key }
}

struct PendingWaitItem: Equatable, Identifiable {
    var id: String
    var kind: String // permission | question
    var sessionId: String
    var requestId: String = ""
    var formId: String = ""
    var sessionTitle: String
    var skinId: String
    var at: Double
    var actionLabel: String = ""
    var resources: [String] = []
    var message: String = ""
    var title: String = ""
    var fields: [FormFieldItem] = []
}

struct CompletionNoticeItem: Equatable, Identifiable {
    var id: String
    var kind: String // success | error
    var sessionTitle: String
    var skinId: String
    var at: Double
    var durationMs: Double
    var steps: Int
    var detail: String
}

enum Mood: String {
    case working, thinking, result, waiting, success, error, idle, offline, connecting
}

struct RuntimeState {
    var mood: Mood
    var count: Int
    var title: String
    var model: String
    var tool: String?
    var toolKey: String?
    var tasks: [ActiveTaskInfo]
    var activeModels: [ActiveModelInfo]
    var skinId: String
    var skinMode: String
    var scale: Double
    var bubbleOpacity: Double
    var glowIntensity: Double = 0.65
    var glowRadius: Double = 8.0
    var glowEnabled: Bool = true
    var lowFrameRate: Bool = false
    var simpleShadow: Bool = false
    var since: Double
    var error: String?
    var now: Double
    var waitLabel: String = ""
    var waitDetail: String = ""
    var sessions: [SessionInfoItem] = []
    var waitingItems: [PendingWaitItem] = []
    var progressSessions: [ActiveSessionProgress] = []
    var notice: CompletionNoticeItem? = nil
    /// 当前要显示的台词（nil = 没台词，头顶气泡完全隐藏）
    var speech: SpeechLine? = nil
}

struct SettingsSnapshot: Equatable {
    var connectionMode: String = "local"
    var customUrl: String = ""
    var customPassword: String = ""
    var tokenHubUrl: String = ""
    var localAvailable: Bool = false
    var localUrl: String = ""
    var skinMode: String = "auto"
    var skinId: String = "deepseek"
    var effectiveSkinId: String = "deepseek"
    var scale: Double = 1.0
    var bubbleOpacity: Double = 1.0
    var glowIntensity: Double = 0.65
    var glowRadius: Double = 8.0
    var glowEnabled: Bool = true
    var lowFrameRate: Bool = false
    var simpleShadow: Bool = false
    var idleSleepMinutes: Int = 5
    var sayEnabled: Bool = false
    var sayBaseUrl: String = defaultSayBaseUrl
    var sayModel: String = defaultSayModel
    var sayApiKey: String = ""
    var sayCadence: String = "normal"
    var sayPriceInput: Double = defaultSayPriceInput
    var sayPriceOutput: Double = defaultSayPriceOutput
    var sayPriceCache: Double = defaultSayPriceCache
    var talkUsage: TalkUsageSummary = TalkUsageSummary()
    var skins: [SkinOption] = []
    var activeModels: [ActiveModelInfo] = []
    var mood: Mood = .connecting
    var model: String = ""
    var tool: String? = nil
    var petVisible: Bool = true
    var alwaysOnTop: Bool = true
    var loginAtStartup: Bool = false
}

/// 设置窗口专用的发布源：只跟随设置快照变化，避免桌宠每秒状态刷新拖累设置页重绘
final class SettingsStore: ObservableObject {
    @Published var snapshot = SettingsSnapshot()
}

/// 信息面板里的动作分类名称（与气泡、Electron 面板保持一致）
func toolCategoryLabel(_ toolKey: String?) -> String {
    switch (toolKey ?? "").lowercased() {
    case "shell", "bash", "terminal", "command", "pty", "shell_command": return "跑命令"
    case "execute": return "跑代码"
    case "edit", "write", "apply_patch", "patch", "multiedit", "replace", "edit_file", "write_file": return "改文件"
    case "grep", "glob", "list", "ls", "find": return "搜代码"
    case "webfetch", "websearch", "web_search", "fetch", "search": return "查资料"
    case "browser", "browse": return "开浏览器"
    case "read", "read_file", "view", "cat", "open": return "读文件"
    case "task", "subagent": return "派任务"
    case "skill": return "用技能"
    case "todowrite", "todo", "todo_write", "plan": return "记待办"
    case "question", "ask", "ask_user": return "问问题"
    default:
        let raw = (toolKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty || raw.lowercased() == "tool" ? "干活" : "外部工具"
    }
}
