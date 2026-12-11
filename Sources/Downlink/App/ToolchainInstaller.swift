import AppKit

enum ToolchainInstaller {
    static var hasHomebrew: Bool {
        brewPath != nil
    }

    static var brewPath: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func installCommand(hasYtDlp: Bool, hasFFmpeg: Bool) -> String {
        var packages: [String] = []
        if !hasYtDlp {
            packages.append("yt-dlp")
        }
        if !hasFFmpeg {
            packages.append("ffmpeg")
        }
        if packages.isEmpty {
            packages = ["yt-dlp", "ffmpeg"]
        }
        return "brew install \(packages.joined(separator: " "))"
    }

    static func copyInstallCommand(hasYtDlp: Bool, hasFFmpeg: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(
            installCommand(hasYtDlp: hasYtDlp, hasFFmpeg: hasFFmpeg),
            forType: .string
        )
    }

    static func openTerminal() {
        let candidates = [
            "/System/Applications/Utilities/Terminal.app",
            "/Applications/Utilities/Terminal.app"
        ]

        guard let path = candidates.first(where: {
            FileManager.default.fileExists(atPath: $0)
        }) else {
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(
            at: URL(fileURLWithPath: path),
            configuration: configuration
        )
    }

    static func openHomebrew() {
        if let url = URL(string: "https://brew.sh") {
            NSWorkspace.shared.open(url)
        }
    }
}
