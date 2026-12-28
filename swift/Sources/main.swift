import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 平时只驻留菜单栏和桌面宠物；打开主窗口时才临时出现在 Dock
        NSApp.setActivationPolicy(.accessory)
        let ev = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin: Bool = {
            guard let ev = ev, ev.eventID == AEEventID(kAEOpenApplication) else { return false }
            // SMAppService 登录自启：标记放在 propData 的枚举值里
            if let prop = ev.paramDescriptor(forKeyword: keyAEPropData),
               prop.enumCodeValue == keyAELaunchedAsLogInItem {
                return true
            }
            return ev.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
        }()
        // 登录自启时桌宠也先退场，等 OpenCode 有活跃消息再被唤醒
        PetController.shared.start(launchedAtLogin: launchedAtLogin)
        // 用户手动从 Dock / 应用程序启动时展示主窗口；登录自启动或带 --no-settings 参数时不弹窗
        let skipSettings = CommandLine.arguments.contains("--no-settings")
        if !launchedAtLogin && !skipSettings {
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

func installMainMenu() {
    let mainMenu = NSMenu()

    let appItem = NSMenuItem()
    mainMenu.addItem(appItem)
    let appMenu = NSMenu(title: "OpenMoyu")
    appMenu.addItem(withTitle: "隐藏 OpenMoyu", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    appMenu.addItem(withTitle: "退出 OpenMoyu", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu

    let editItem = NSMenuItem()
    mainMenu.addItem(editItem)
    let editMenu = NSMenu(title: "编辑")
    editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
    let redo = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "z")
    redo.keyEquivalentModifierMask = [.command, .shift]
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(withTitle: "删除", action: #selector(NSText.delete(_:)), keyEquivalent: "")
    editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = editMenu

    nsApp.mainMenu = mainMenu
}

let nsApp = NSApplication.shared
let appDelegate = MainActor.assumeIsolated { AppDelegate() }
nsApp.delegate = appDelegate
installMainMenu()
nsApp.run()
