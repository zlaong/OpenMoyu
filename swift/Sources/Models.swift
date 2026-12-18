import Foundation

func nowSec() -> Double { Date().timeIntervalSinceReferenceDate }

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

    enum CodingKeys: String, CodingKey {
        case connectionMode, opencodeUrl, opencodePassword, tokenHubUrl, petVisible, alwaysOnTop, pos, skinMode, skinId, scale, bubbleOpacity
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
    let result: String?
    let waiting: String?
    let success: String?
    let error: String?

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
    let clips: SkinClips
    let clicks: [String]
    let random: [String]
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
    var since: Double
    var error: String?
    var now: Double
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
    var skins: [SkinOption] = []
    var activeModels: [ActiveModelInfo] = []
    var mood: Mood = .connecting
    var model: String = ""
    var tool: String? = nil
}
