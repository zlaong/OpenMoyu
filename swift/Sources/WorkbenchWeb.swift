import Cocoa
import WebKit

private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

private final class WindowDragHandleView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
    override func mouseUp(with event: NSEvent) {
        if event.clickCount == 2 { window?.performZoom(nil) }
    }
}

final class WorkbenchWebViewController: NSViewController {
    let webView: WKWebView
    private let container = NSView()
    private let dragHandle = WindowDragHandleView()

    init(webView: WKWebView) {
        self.webView = webView
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        container.wantsLayer = true
        container.addSubview(webView)
        container.addSubview(dragHandle)
        view = container
    }
    override func viewDidLayout() {
        super.viewDidLayout()
        let b = container.bounds
        webView.frame = b
        // 顶部 30pt 作为窗口拖动条（红绿灯按钮在窗口层级更高，不受影响）
        dragHandle.frame = NSRect(x: 0, y: max(0, b.height - 30), width: b.width, height: min(30, b.height))
    }
}

/// 小监工工作台：用系统 WKWebView 加载正式版 HTML 设计稿，数据由 Swift 推送、动作走白名单桥接。
/// 只在工作台窗口存在期间存活；关闭窗口时 tearDown 释放 WebView 与脚本处理器。
@MainActor
final class WorkbenchWebController: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    weak var app: PetController?
    let webView: WKWebView
    private let messageProxy: WeakMessageHandler
    private var ready = false
    private var pendingPush: DispatchWorkItem?
    private var ackedKey = ""
    private var lastPushAt: Double = 0
    private var sending = false
    private var pendingForce = false
    private var pushFailures = 0
    private var stateSeq = 0
    private var recoveryAttempts = 0
    private var occlusionObserver: NSObjectProtocol?

    init(app: PetController) {
        self.app = app
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let ucc = WKUserContentController()
        config.userContentController = ucc
        let proxy = WeakMessageHandler()
        self.messageProxy = proxy
        self.webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1260, height: 880), configuration: config)
        super.init()
        proxy.target = self
        ucc.add(proxy, name: "om")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.autoresizingMask = [.width, .height]
        webView.underPageBackgroundColor = NSColor(calibratedRed: 0.992, green: 0.973, blue: 0.925, alpha: 1)
        loadPage()
    }

    private func loadPage() {
        guard let base = Bundle.main.resourceURL else { return }
        let html = base.appendingPathComponent("web/workbench.html")
        guard FileManager.default.fileExists(atPath: html.path) else { return }
        webView.loadFileURL(html, allowingReadAccessTo: base)
    }

    func attachWindow(_ window: NSWindow) {
        occlusionObserver = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.pushIfVisible(force: false) }
        }
    }

    func tearDown() {
        pendingPush?.cancel()
        pendingPush = nil
        if let o = occlusionObserver {
            NotificationCenter.default.removeObserver(o)
            occlusionObserver = nil
        }
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "om")
        webView.stopLoading()
        ready = false
        sending = false
        pendingForce = false
        pushFailures = 0
        ackedKey = ""
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        ackedKey = ""
        sending = false
        pendingForce = false
        pushFailures = 0
        recoveryAttempts = 0
        pushState(force: true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        scheduleRecovery()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        scheduleRecovery()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        scheduleRecovery()
    }

    private func scheduleRecovery() {
        ready = false
        sending = false
        pendingForce = false
        pushFailures = 0
        pendingPush?.cancel()
        pendingPush = nil
        ackedKey = ""
        guard recoveryAttempts < 3 else { return }
        recoveryAttempts += 1
        let attempt = recoveryAttempts
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 * Double(attempt)) { [weak self] in
            self?.loadPage()
        }
    }

    private var isVisible: Bool {
        guard let w = webView.window else { return false }
        return w.isVisible && w.occlusionState.contains(.visible)
    }

    func schedulePush() {
        guard ready, let app else { return }
        guard app.testingWorkbenchPushBypass || isVisible else { return }
        if sending { return }
        let key = app.workbenchPayloadKey()
        if key == ackedKey { return }
        pendingPush?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.pushState(force: false) }
        }
        pendingPush = item
        let delay = max(0.35, 0.9 - (nowSec() - lastPushAt))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func pushIfVisible(force: Bool) {
        if isVisible { pushState(force: force || ackedKey.isEmpty) }
    }

    func pushState(force: Bool = false) {
        guard ready, let app else { return }
        guard force || isVisible else { return }
        if sending {
            pendingPush?.cancel()
            if force { pendingForce = true }
            return
        }
        let key = app.workbenchPayloadKey()
        if !force && key == ackedKey { return }
        guard let json = app.workbenchPayloadJSON() else { return }
        sending = true
        lastPushAt = nowSec()
        stateSeq += 1
        let seq = stateSeq
        let script = "window.__omApply ? window.__omApply(\(json), \(seq)) : false;"
        webView.evaluateJavaScript(script) { [weak self] result, error in
            guard let self else { return }
            let ok: Bool
            if let error {
                ok = false
                _ = error
            } else if let n = result as? NSNumber {
                ok = n.boolValue
            } else if let b = result as? Bool {
                ok = b
            } else {
                ok = false
            }
            self.sending = false
            if ok && seq == self.stateSeq {
                self.pushFailures = 0
                self.ackedKey = key
                self.pendingPush?.cancel()
                if self.pendingForce {
                    self.pendingForce = false
                    self.pushState(force: true)
                } else {
                    let latest = self.app?.workbenchPayloadKey() ?? ""
                    if latest != self.ackedKey { self.schedulePush() }
                }
            } else if !ok {
                // 没拿到页面确认：保留旧 ackedKey，稍后用最新状态重试
                self.pushFailures += 1
                self.pendingPush?.cancel()
                let item = DispatchWorkItem { [weak self] in
                    Task { @MainActor in self?.pushState(force: true) }
                }
                self.pendingPush = item
                let delay = min(3.0, 0.6 * Double(self.pushFailures))
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
            }
        }
    }

    func navigate(to page: String, sessionId: String?) {
        guard ready else { return }
        let sid = (sessionId ?? "").replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        let js = "window.__omNavigate && window.__omNavigate('\(page)', '\(sid)');"
        webView.evaluateJavaScript(js) { _, _ in }
    }

    func snapshotPNG(to path: String, completion: @escaping () -> Void) {
        let config = WKSnapshotConfiguration()
        if webView.bounds.width > 0 {
            config.snapshotWidth = NSNumber(value: Double(webView.bounds.width))
        }
        webView.takeSnapshot(with: config) { image, _ in
            if let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let data = rep.representation(using: .png, properties: [:]) {
                try? data.write(to: URL(fileURLWithPath: path))
            }
            completion()
        }
    }

    // MARK: - JS → Swift 白名单动作

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "om", let body = message.body as? [String: Any],
              let action = body["action"] as? String, let app else { return }
        switch action {
        case "showMenuPanel":
            app.showMenuPanel()
        case "showPetMenu":
            app.showPetMenuFromWorkbench()
        case "openOpenCode":
            app.openOpenCode()
        case "copyReview":
            if let sid = body["session"] as? String, let text = app.reviewText(sessionId: sid) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        case "toggleFlag":
            if let sid = body["sessionId"] as? String, let nid = body["nodeId"] as? String, !nid.isEmpty {
                app.toggleJournalNodeFlag(sessionId: sid, nodeId: nid)
            }
        case "setSayCadence":
            if let v = body["value"] as? String { app.setSayCadence(v) }
        case "setSayTone":
            if let v = body["value"] as? String { app.setSayTone(v) }
        case "setSayEvent":
            if let key = body["key"] as? String, let enabled = body["enabled"] as? Bool { app.setSayEvent(key, enabled) }
        case "selectSkin":
            if let skin = body["skin"] as? String { app.selectSkin(skin) }
        case "pageChanged":
            if let p = body["page"] as? String, let wp = WorkbenchPage(rawValue: p) { app.workbench.page = wp }
            return
        case "sessionSelected":
            if let sid = body["session"] as? String { app.workbench.selectedSessionId = sid.isEmpty ? nil : sid }
            return
        case "setSetting":
            if let key = body["key"] as? String { handleSetting(key, body["value"]) }
        case "callSetting":
            if let key = body["key"] as? String { handleSettingCall(key) }
        default:
            break
        }
        self.pushState(force: true)
    }

    private func handleSetting(_ key: String, _ value: Any?) {
        guard let app else { return }
        switch key {
        case "alwaysOnTop": if let b = value as? Bool { app.setAlwaysOnTop(b) }
        case "login": if let b = value as? Bool { app.setLoginAtStartup(b) }
        case "petVisible": if let b = value as? Bool { app.setPetVisible(b) }
        case "sayEnabled": if let b = value as? Bool { app.setSayEnabled(b) }
        case "sayBaseUrl": if let s = value as? String { app.applySayConfig(baseUrl: s, model: app.config.sayModel, apiKey: app.config.sayApiKey) }
        case "sayModel": if let s = value as? String { app.applySayConfig(baseUrl: app.config.sayBaseUrl, model: s, apiKey: app.config.sayApiKey) }
        case "sayApiKey": if let s = value as? String { app.applySayConfig(baseUrl: app.config.sayBaseUrl, model: app.config.sayModel, apiKey: s) }
        case "lowFrameRate": if let b = value as? Bool { app.setLowFrameRate(b) }
        case "simpleShadow": if let b = value as? Bool { app.setSimpleShadow(b) }
        case "glowEnabled": if let b = value as? Bool { app.setGlowEnabled(b) }
        case "glowIntensity": if let d = value as? Double { app.setGlowIntensity(d) }
        case "glowRadius": if let d = value as? Double { app.setGlowRadius(d) }
        case "sayPriceInput": if let d = value as? Double { app.setSayPrices(input: d, output: app.config.sayPriceOutput, cache: app.config.sayPriceCache) }
        case "sayPriceOutput": if let d = value as? Double { app.setSayPrices(input: app.config.sayPriceInput, output: d, cache: app.config.sayPriceCache) }
        case "sayPriceCache": if let d = value as? Double { app.setSayPrices(input: app.config.sayPriceInput, output: app.config.sayPriceOutput, cache: d) }
        case "tokenHubUrl": if let s = value as? String { app.setTokenHubURL(s) }
        case "idleSleep": if let n = value as? Int { app.setIdleSleepMinutes(n) }
        case "scale": if let d = value as? Double { app.setScale(d) }
        case "bubbleOpacity": if let d = value as? Double { app.setBubbleOpacity(d) }
        case "skinMode": if let s = value as? String { app.setSkinMode(s) }
        case "connectionMode": if let s = value as? String { app.setConnectionMode(s) }
        case "connection":
            if let dict = value as? [String: Any] {
                let mode = dict["mode"] as? String ?? app.config.connectionMode
                app.setConnectionMode(mode)
                if mode == "custom" {
                    let rawPwd = dict["password"] as? String ?? ""
                    let pwd = rawPwd.isEmpty ? app.config.opencodePassword : rawPwd
                    app.applyCustomConnection(url: dict["url"] as? String ?? "", password: pwd)
                }
            }
        default: break
        }
    }

    private func handleSettingCall(_ key: String) {
        guard let app else { return }
        switch key {
        case "refresh": app.refreshNowAction()
        case "resetPosition": app.resetPosition()
        case "hidePet": app.setPetVisible(false)
        case "testConnection":
            Task { @MainActor in
                let msg = await app.testConnection(mode: app.config.connectionMode, url: app.config.opencodeUrl, password: app.config.opencodePassword)
                self.toast(msg)
                self.pushState(force: true)
            }
        case "testSay":
            Task { @MainActor in
                let msg = await app.testSay(baseUrl: app.config.sayBaseUrl, model: app.config.sayModel, apiKey: app.config.sayApiKey)
                self.toast(msg)
            }
        case "openTokenHub": app.openTokenHubAction()
        case "togglePet": app.setPetVisible(!app.config.petVisible)
        case "quit": NSApp.terminate(nil)
        case "openOpenCode": app.openOpenCode()
        case "clearJournal": app.clearJournalForWorkbench()
        default: break
        }
    }

    private func toast(_ text: String) {
        let escaped = (text as NSString).replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: " ")
        webView.evaluateJavaScript("window.__omToast && window.__omToast('\(escaped)');") { _, _ in }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }
}
