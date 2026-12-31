#if PREVIEW
import Foundation
import AppKit

/// 仅开发预览构建（-D PREVIEW）启用的所见即所得辅助：
/// 注入演示数据、打开指定页面、渲染成 PNG 后退出，供 tools/preview-workbench.sh 快速迭代。
@MainActor
enum PreviewSupport {
    static var env: [String: String] { ProcessInfo.processInfo.environment }
    static var scenario: String { env["OPENMOYU_PREVIEW_DEMO"] ?? "" }
    static var isDemo: Bool { !scenario.isEmpty }
    static var page: WorkbenchPage? { env["OPENMOYU_PREVIEW_PAGE"].flatMap { WorkbenchPage(rawValue: $0) } }
    static var shotPath: String? { env["OPENMOYU_PREVIEW_SHOT"] }
    static var panelKind: String? { env["OPENMOYU_PREVIEW_PANEL"] }

    static func journal() -> JournalData? {
        guard isDemo, scenario != "empty" else { return nil }
        let now = nowSec()
        func at(_ minutesAgo: Double) -> Double { now - minutesAgo * 60 }
        let s1 = JournalSession(
            id: "s1", title: "修复设置页密码框遮罩", model: "DeepSeek", skinId: "deepseek",
            status: "running", startedAt: at(13), endedAt: 0, durationMs: 0,
            conclusion: "还在进行中，当前改完两处样式，正在跑构建验证；下一步需要你确认是否允许编辑测试文件。",
            conclusionSub: "最新播报（\(clock(at(2)))）：改完两处样式了，正在跑构建验证，还差最后一步。",
            nodes: [
                JournalNode(id: "n1", at: at(13), title: "阶段总结", text: "定位到是 SecureField 外层遮罩盖住了占位符", flagged: false),
                JournalNode(id: "n2", at: at(9), title: "阶段总结", text: "计划只调遮罩层级和内边距，[[不动校验逻辑]]", flagged: false),
                JournalNode(id: "n3", at: at(4), title: "阶段总结", text: "两处文件改完，[[开始跑构建验证]]", flagged: false)
            ],
            steps: [
                JournalStep(id: "s1:1", label: "读文件", detail: "swift/Sources/SettingsView.swift", failed: false),
                JournalStep(id: "s1:2", label: "改文件", detail: "swift/Sources/PasswordField.swift", failed: false),
                JournalStep(id: "s1:3", label: "跑命令", detail: "swift build", failed: false)
            ],
            flagged: false
        )
        let s2 = JournalSession(
            id: "s2", title: "梳理支付模块依赖并给出拆分方案", model: "Claude", skinId: "claude",
            status: "running", startedAt: at(8), endedAt: 0, durationMs: 0,
            conclusion: "还在进行中，正在先画依赖图再给拆分方案，预计分两批迁移。",
            conclusionSub: "最新播报（\(clock(at(5)))）：支付模块比预想乱，先画依赖图再拆，不然容易改出新问题。",
            nodes: [
                JournalNode(id: "n4", at: at(8), title: "阶段总结", text: "扫描 payment 目录，发现 14 个模块互相引用", flagged: false),
                JournalNode(id: "n5", at: at(5), title: "阶段总结", text: "决定[[先画依赖图再拆]]，这轮不动代码", flagged: false)
            ],
            steps: [
                JournalStep(id: "s2:1", label: "搜代码", detail: "src/payment/** 引用关系", failed: false),
                JournalStep(id: "s2:2", label: "读文件", detail: "src/payment/index.ts", failed: false)
            ],
            flagged: false
        )
        let s3 = JournalSession(
            id: "s3", title: "排查夜间构建失败原因", model: "GPT", skinId: "gpt",
            status: "done", startedAt: at(45), endedAt: at(35), durationMs: 506000,
            conclusion: "夜间构建失败是缓存目录权限被改坏，已恢复并重新构建通过，没有动任何业务代码。",
            conclusionSub: "完成播报（\(clock(at(35)))）：夜间构建找到了，是缓存目录权限被改坏，已经修好咯！",
            nodes: [
                JournalNode(id: "n6", at: at(45), title: "阶段总结", text: "报错卡在依赖缓存写入阶段，[[权限被拒绝]]", flagged: false),
                JournalNode(id: "n7", at: at(38), title: "阶段总结", text: "恢复缓存目录权限后重跑构建，[[14 步全部通过]]", flagged: false),
                JournalNode(id: "n8", at: at(35), title: "完成", text: "夜间构建找到了，是缓存目录权限被改坏，[[已经修好咯]]！", flagged: false)
            ],
            steps: [
                JournalStep(id: "s3:1", label: "读文件", detail: "logs/nightly-build.log", failed: false),
                JournalStep(id: "s3:2", label: "跑命令", detail: "chmod -R u+rwX .cache/deps", failed: false),
                JournalStep(id: "s3:3", label: "跑命令", detail: "npm run build:nightly", failed: false)
            ],
            flagged: false
        )
        let s4 = JournalSession(
            id: "s4", title: "给 README 补充本机分发说明", model: "DeepSeek", skinId: "deepseek",
            status: "done", startedAt: at(60), endedAt: at(58), durationMs: 192000,
            conclusion: "在 README 新增「本机打包」与「安装」两节，并同步更新了目录结构说明。",
            conclusionSub: "完成播报（\(clock(at(58)))）：文档补好啦，新增两节本机分发说明，目录结构也同步更新了。",
            nodes: [
                JournalNode(id: "n9", at: at(58), title: "完成", text: "文档补好啦，[[目录结构也同步更新了]]", flagged: false)
            ],
            steps: [JournalStep(id: "s4:1", label: "改文件", detail: "README.md", failed: false)],
            flagged: false
        )
        let s5 = JournalSession(
            id: "s5", title: "整理素材许可署名表", model: "Gemini", skinId: "gemini",
            status: "error", startedAt: at(70), endedAt: at(69), durationMs: 65000,
            conclusion: "读取 THIRD_PARTY_NOTICES.md 时权限被拒绝，任务中断，没有产生任何改动。",
            conclusionSub: "出错播报（\(clock(at(69)))）：许可文件读不进来，被权限卡住了。",
            nodes: [
                JournalNode(id: "n10", at: at(69), title: "遇到问题", text: "读取 THIRD_PARTY_NOTICES.md [[被权限拒绝]]", flagged: false)
            ],
            steps: [JournalStep(id: "s5:1", label: "读文件", detail: "THIRD_PARTY_NOTICES.md", failed: true)],
            flagged: false
        )
        let reports: [JournalReport] = [
            JournalReport(id: "r1", at: at(2), text: "改完两处样式了，[[正在跑构建验证]]，还差最后一步。", emotion: "proud", kind: "summary", state: "干活中", sessionId: "s1", sessionTitle: "修复设置页密码框遮罩", skinId: "deepseek"),
            JournalReport(id: "r2", at: at(5), text: "支付模块比预想乱，[[先画依赖图再拆]]，不然容易改出新问题。", emotion: "worry", kind: "summary", state: "干活中", sessionId: "s2", sessionTitle: "梳理支付模块依赖并给出拆分方案", skinId: "claude"),
            JournalReport(id: "r3", at: at(6), text: "有个改动等你点头，[[确认后我就继续]]。", emotion: "worry", kind: "wait", state: "等你确认", sessionId: "s1", sessionTitle: "修复设置页密码框遮罩", skinId: "deepseek"),
            JournalReport(id: "r4", at: at(35), text: "夜间构建找到了，是缓存目录权限被改坏，[[已经修好咯]]！", emotion: "proud", kind: "done", state: "完成", sessionId: "s3", sessionTitle: "排查夜间构建失败原因", skinId: "gpt"),
            JournalReport(id: "r5", at: at(40), text: "对比了一下环境，只有夜间任务的[[缓存目录权限]]不对。", emotion: "normal", kind: "summary", state: "干活中", sessionId: "s3", sessionTitle: "排查夜间构建失败原因", skinId: "gpt"),
            JournalReport(id: "r6", at: at(58), text: "文档补好啦，新增两节本机分发说明，[[目录结构也同步更新了]]。", emotion: "normal", kind: "done", state: "完成", sessionId: "s4", sessionTitle: "给 README 补充本机分发说明", skinId: "deepseek"),
            JournalReport(id: "r7", at: at(69), text: "许可文件读不进来，[[被权限卡住了]]，需要你看看这个文件。", emotion: "worry", kind: "error", state: "出错", sessionId: "s5", sessionTitle: "整理素材许可署名表", skinId: "gemini"),
            JournalReport(id: "r8", at: at(85), text: "今天第三次改同一处样式了，这次[[先确认再动手]]吧。", emotion: "complain", kind: "summary", state: "空闲", sessionId: "", sessionTitle: "闲聊", skinId: "deepseek")
        ]
        return JournalData(reports: reports, sessions: [s1, s2, s3, s4, s5])
    }

    static func runtimeState(now: Double) -> RuntimeState? {
        guard isDemo, scenario != "empty" else { return nil }
        let wait = PendingWaitItem(
            id: "p:1", kind: "permission", sessionId: "s1", requestId: "r1",
            sessionTitle: "修复设置页密码框遮罩", skinId: "deepseek", at: now - 12,
            actionLabel: "编辑文件", resources: ["swift/Sources/SettingsView.swift"], message: ""
        )
        let steps1 = [
            SessionStepInfo(id: "1", state: "done", name: "edit", label: "改文件", detail: "", mono: true, colorHex: "#5fbf9c"),
            SessionStepInfo(id: "2", state: "done", name: "edit", label: "改文件", detail: "", mono: true, colorHex: "#5fbf9c"),
            SessionStepInfo(id: "3", state: "active", name: "shell", label: "跑命令", detail: "", mono: true, colorHex: "#5fbf9c")
        ]
        let steps2 = [
            SessionStepInfo(id: "4", state: "done", name: "grep", label: "搜代码", detail: "", mono: true, colorHex: "#5fbf9c"),
            SessionStepInfo(id: "5", state: "active", name: "read", label: "读文件", detail: "", mono: true, colorHex: "#5fbf9c")
        ]
        let p1 = ActiveSessionProgress(id: "s1", title: "修复设置页密码框遮罩", model: "DeepSeek", agent: "build", skinId: "deepseek", status: "waiting", statusLabel: "等你确认", startedAt: now - 728, steps: steps1)
        let p2 = ActiveSessionProgress(id: "s2", title: "梳理支付模块依赖并给出拆分方案", model: "Claude", agent: "plan", skinId: "claude", status: "working", statusLabel: "干活中", startedAt: now - 401, steps: steps2)
        let models = [
            ActiveModelInfo(skinId: "deepseek", label: "大肥鱼", modelLabel: "DeepSeek", model: "DeepSeek", count: 1),
            ActiveModelInfo(skinId: "claude", label: "花花娘", modelLabel: "Claude", model: "Claude", count: 1)
        ]
        return RuntimeState(
            mood: .waiting, count: 2, title: "修复设置页密码框遮罩", model: "DeepSeek", tool: nil, toolKey: nil,
            tasks: [], activeModels: models, skinId: "deepseek", skinMode: "fixed", scale: 1, bubbleOpacity: 1,
            since: now - 12, error: nil, now: now, waitLabel: "等你确认", waitDetail: "编辑文件",
            sessions: [], waitingItems: [wait], progressSessions: [p1, p2], notice: nil, speech: nil
        )
    }

    private static func clock(_ at: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSinceReferenceDate: at))
    }

    static func attach(app: PetController) {
        let kind = panelKind
        let shot = shotPath
        guard kind != nil || shot != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak app] in
            guard let app else { return }
            switch kind {
            case "menubar":
                app.showMenuPanel()
            case "petmenu":
                app.showPetMenu(kind: "main", near: NSPoint(x: 500, y: 500))
            case "roles":
                app.showPetMenu(kind: "roles", near: NSPoint(x: 500, y: 500))
            default:
                break
            }
            if let shot, kind == nil, let web = app.workbenchWeb {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
                    web.snapshotPNG(to: shot) {
                        NSApp.terminate(nil)
                    }
                }
            } else if let shot, let view = self.shotView(app: app, kind: kind) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    let rect = view.bounds
                    if let rep = view.bitmapImageRepForCachingDisplay(in: rect) {
                        view.cacheDisplay(in: rect, to: rep)
                        if let data = rep.representation(using: .png, properties: [:]) {
                            try? data.write(to: URL(fileURLWithPath: shot))
                        }
                    }
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private static func shotView(app: PetController, kind: String?) -> NSView? {
        if kind == "menubar" { return app.menuPanel?.contentView }
        if kind == "petmenu" || kind == "roles" { return app.petMenuPanel?.contentView }
        return app.settingsWindow?.contentView
    }
}
#endif
