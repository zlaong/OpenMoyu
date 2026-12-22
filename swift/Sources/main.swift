import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 平时只驻留菜单栏和桌面宠物；打开主窗口时才临时出现在 Dock
        NSApp.setActivationPolicy(.accessory)
        PetController.shared.start()
        let ev = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin: Bool = {
            guard let ev = ev else { return false }
            return ev.eventID == AEEventID(kAEOpenApplication)
                && ev.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
        }()
        // 用户手动从 Dock / 应用程序启动时展示主窗口；登录自启动时不弹窗
        if !launchedAtLogin {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if PetController.shared.settingsWindow == nil {
                    PetController.shared.openSettingsWindow()
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        PetController.shared.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { PetController.shared.openSettingsWindow() }
        return true
    }
}

let nsApp = NSApplication.shared
let appDelegate = MainActor.assumeIsolated { AppDelegate() }
nsApp.delegate = appDelegate
nsApp.run()
