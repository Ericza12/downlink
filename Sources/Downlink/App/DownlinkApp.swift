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
            CommandGroup(replacing: .newItem) {}

            CommandGroup(replacing: .appSettings) {
                Button("设置…") {
                    model.openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }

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

                Button("网站登录") {
                    model.openLoginBrowser()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button("显示下载目录") {
                    model.openDownloadDirectory()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("重新检测工具链") {
                    model.refreshTools()
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DownloadNotifier.shared.configure()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            Self.collapseExtraMainWindows()
        }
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Self.collapseExtraMainWindows()
        }
        return true
    }

    func applicationShouldSaveApplicationState(
        _ application: NSApplication
    ) -> Bool {
        false
    }

    func applicationShouldRestoreApplicationState(
        _ application: NSApplication
    ) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        YtDlpService.shared.cancelAll()
        NSApp.dockTile.badgeLabel = nil
    }

    private static func collapseExtraMainWindows() {
        let mainWindows = NSApp.windows.filter {
            $0.isVisible && $0.canBecomeMain && $0.title == "Downlink"
        }
        guard let keep = mainWindows.first else { return }

        for window in mainWindows.dropFirst() {
            window.isRestorable = false
            window.close()
        }

        keep.isRestorable = false
        if keep.isMiniaturized {
            keep.deminiaturize(nil)
        }
        keep.makeKeyAndOrderFront(nil)
    }
}
