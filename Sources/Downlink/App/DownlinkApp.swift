import AppKit
import DownlinkCore
import SwiftUI

@main
struct DownlinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
        }
        .defaultSize(width: 940, height: 760)
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu("下载") {
                Button("解析链接") {
                    model.resolve()
                }
                .keyboardShortcut(.return, modifiers: [.command])

                Button("从剪贴板解析") {
                    model.pasteAndResolve()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Divider()

                Button("显示下载目录") {
                    model.openDownloadDirectory()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("重新检测工具链") {
                    model.refreshTools()
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DownloadNotifier.shared.configure()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            DeepLinkCenter.shared.receive(url)
        }
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag {
            sender.windows.first(where: { $0.canBecomeMain })?
                .makeKeyAndOrderFront(nil)
        }
        sender.activate(ignoringOtherApps: true)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        YtDlpService.shared.cancelAll()
        NSApp.dockTile.badgeLabel = nil
    }
}
