import Cocoa

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        PetController.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        PetController.shared.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

let nsApp = NSApplication.shared
let appDelegate = MainActor.assumeIsolated { AppDelegate() }
nsApp.delegate = appDelegate
nsApp.run()
