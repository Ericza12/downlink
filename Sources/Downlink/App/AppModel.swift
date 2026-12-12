import AppKit
import Combine
import DownlinkCore
import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var urlString = ""
    @Published private(set) var mediaInfo: MediaInfo?
    @Published var selectedQuality: DownloadQuality = .best
    @Published private(set) var isResolving = false
    @Published private(set) var resolveStage: String?
    @Published private(set) var jobs: [DownloadJob]
    @Published var alert: AppAlert?
    @Published private(set) var toolStatus = ToolStatus(ytDlp: nil, ffmpeg: nil)
    @Published var downloadDirectory: URL {
        didSet {
            defaults.set(downloadDirectory.path, forKey: Keys.downloadDirectory)
        }
    }
    @Published var defaultQuality: DownloadQuality {
        didSet {
            defaults.set(defaultQuality.rawValue, forKey: Keys.defaultQuality)
        }
    }
    @Published var maxConcurrent: Int {
        didSet {
            let clamped = min(max(maxConcurrent, 1), 4)
            if clamped != maxConcurrent {
                maxConcurrent = clamped
                return
            }
            defaults.set(maxConcurrent, forKey: Keys.maxConcurrent)
            pump()
        }
    }
    @Published var allowBrowserAutoDownload: Bool {
        didSet {
            defaults.set(allowBrowserAutoDownload, forKey: Keys.allowBrowserAutoDownload)
        }
    }
    @Published var preferBuiltinLogin: Bool {
        didSet {
            defaults.set(preferBuiltinLogin, forKey: Keys.preferBuiltinLogin)
            mediaInfoCache = MediaInfoCache()
        }
    }
    @Published var cookieSource: CookieSource {
        didSet {
            defaults.set(cookieSource.rawValue, forKey: Keys.cookieSource)
            mediaInfoCache = MediaInfoCache()
        }
    }
    @Published var downloadSubtitles: Bool {
        didSet {
            defaults.set(downloadSubtitles, forKey: Keys.downloadSubtitles)
        }
    }
    @Published var subtitleLanguages: String {
        didSet {
            defaults.set(subtitleLanguages, forKey: Keys.subtitleLanguages)
        }
    }

    private let defaults = UserDefaults.standard
    private let service = YtDlpService.shared
    private let store = JobStore()
    let loginSession = LoginSessionStore.shared
    private var mediaInfoCache = MediaInfoCache()
    private var handles: [UUID: DownloadHandle] = [:]
    private var resumeAfterStop: Set<UUID> = []
    private var deepLinkObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var loginCookieObserver: NSObjectProtocol?
    private var pendingDeepLinks = DeepLinkRequestQueue()
    private var loginWindowController: LoginBrowserWindowController?
    private var settingsWindowController: NSWindowController?
    private var browserResolver: BrowserMediaResolver?

    private enum Keys {
        static let downloadDirectory = "downloadDirectory"
        static let defaultQuality = "defaultQuality"
        static let maxConcurrent = "maxConcurrent"
        static let allowBrowserAutoDownload = "allowBrowserAutoDownload"
        static let preferBuiltinLogin = "preferBuiltinLogin"
        static let cookieSource = "cookieSource"
        static let downloadSubtitles = "downloadSubtitles"
        static let subtitleLanguages = "subtitleLanguages"
        static let didMigrateLegacyDefaults = "didMigrateLegacyDefaults"
    }

    init() {
        Self.migrateLegacyDefaultsIfNeeded()
        let defaults = UserDefaults.standard

        if let savedPath = defaults.string(forKey: Keys.downloadDirectory),
           !savedPath.isEmpty {
            downloadDirectory = URL(fileURLWithPath: savedPath)
        } else {
            downloadDirectory = FileManager.default.urls(
                for: .downloadsDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Downloads", isDirectory: true)
        }

        defaultQuality = DownloadQuality(
            rawValue: defaults.string(forKey: Keys.defaultQuality) ?? ""
        ) ?? .best

        let savedLimit = defaults.integer(forKey: Keys.maxConcurrent)
        maxConcurrent = savedLimit > 0 ? min(max(savedLimit, 1), 4) : 2
        allowBrowserAutoDownload = defaults.object(
            forKey: Keys.allowBrowserAutoDownload
        ) == nil ? true : defaults.bool(forKey: Keys.allowBrowserAutoDownload)
        preferBuiltinLogin = defaults.object(
            forKey: Keys.preferBuiltinLogin
        ) == nil ? true : defaults.bool(forKey: Keys.preferBuiltinLogin)
        cookieSource = CookieSource(
            rawValue: defaults.string(forKey: Keys.cookieSource) ?? ""
        ) ?? .none
        downloadSubtitles = defaults.object(
            forKey: Keys.downloadSubtitles
        ) == nil ? false : defaults.bool(forKey: Keys.downloadSubtitles)
        subtitleLanguages = defaults.string(
            forKey: Keys.subtitleLanguages
        ) ?? "zh.*,en"

        let loadedJobs = store.load().map { job -> DownloadJob in
            var job = job
            if job.state == .downloading {
                job.state = .paused
                job.error = "应用上次退出时中断，可继续下载。"
            }
            return job
        }
        jobs = loadedJobs
        selectedQuality = defaultQuality
        if let recoveryWarning = store.recoveryWarning {
            alert = AppAlert(
                title: "下载历史已恢复",
                message: recoveryWarning
            )
        }

        deepLinkObserver = NotificationCenter.default.addObserver(
            forName: DeepLinkCenter.didReceive,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let url = notification.object as? URL else { return }
            Task { @MainActor in
                self?.handleDeepLink(url)
            }
        }
        DeepLinkCenter.shared.markObserverReady()
        for url in DeepLinkCenter.shared.consumePending() {
            handleDeepLink(url)
        }

        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshTools()
            }
        }
        loginCookieObserver = NotificationCenter.default.addObserver(
            forName: LoginSessionStore.didChangeCookies,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.mediaInfoCache = MediaInfoCache()
            }
        }
        refreshTools()
    }

    private static func migrateLegacyDefaultsIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Keys.didMigrateLegacyDefaults) else {
            return
        }

        if let legacyDefaults = UserDefaults(suiteName: "com.example.downlink") {
            let keys = [
                Keys.downloadDirectory,
                Keys.defaultQuality,
                Keys.maxConcurrent,
                Keys.allowBrowserAutoDownload,
                Keys.preferBuiltinLogin,
                Keys.cookieSource,
                Keys.downloadSubtitles,
                Keys.subtitleLanguages
            ]
            for key in keys where defaults.object(forKey: key) == nil {
                if let value = legacyDefaults.object(forKey: key) {
                    defaults.set(value, forKey: key)
                }
            }
        }

        defaults.set(true, forKey: Keys.didMigrateLegacyDefaults)
    }

    deinit {
        if let deepLinkObserver {
            NotificationCenter.default.removeObserver(deepLinkObserver)
        }
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        if let loginCookieObserver {
            NotificationCenter.default.removeObserver(loginCookieObserver)
        }
    }

    var toolPaths: ToolPaths? {
        guard let ytDlp = toolStatus.ytDlp else { return nil }
        return ToolPaths(ytDlp: ytDlp, ffmpeg: toolStatus.ffmpeg)
    }

    var hasYtDlp: Bool {
        toolStatus.hasYtDlp
    }

    var hasFFmpeg: Bool {
        toolStatus.hasFFmpeg
    }

    var toolchainReady: Bool {
        toolStatus.isReady
    }

    var activeJobCount: Int {
        jobs.filter { $0.state == .downloading }.count
    }

    func resolve() {
        resolve(autoDownload: false, quality: nil)
    }

    func refreshTools() {
        toolStatus = service.status()
        if toolchainReady {
            pump()
        }
    }

    func openLoginBrowser() {
        let target = URLTextExtractor.extract(from: urlString)
            ?? URL(string: "https://www.baidu.com/")!

        if let loginWindowController {
            loginWindowController.load(target)
            loginWindowController.show()
            return
        }

        let controller = LoginBrowserWindowController(
            startURL: target,
            session: loginSession
        )
        loginWindowController = controller
        controller.show()
    }

    func openSettings() {
        if let settingsWindowController {
            settingsWindowController.showWindow(nil)
            settingsWindowController.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = SettingsView().environmentObject(self)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "设置"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 660, height: 720))
        window.isReleasedWhenClosed = false
        window.center()

        let controller = NSWindowController(window: window)
        settingsWindowController = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "downlink" else { return }

        presentMainWindow()

        let request: DeepLinkRequest
        do {
            request = try DeepLinkRequest(url: url)
        } catch {
            alert = AppAlert(
                title: "Deep Link 无效",
                message: error.localizedDescription
            )
            return
        }

        guard hasYtDlp else {
            alert = AppAlert(
                title: "缺少 yt-dlp",
                message: "请先在“环境”中安装 yt-dlp，再处理浏览器发送的链接。"
            )
            return
        }

        guard pendingDeepLinks.appendIfRoom(request) else {
            alert = AppAlert(
                title: "请求过多",
                message: "来自浏览器的待处理链接过多，请稍后再试。"
            )
            return
        }

        processNextDeepLinkIfNeeded()
    }

    private func resolve(autoDownload: Bool, quality: DownloadQuality?) {
        guard !isResolving else { return }
        guard hasYtDlp else {
            alert = AppAlert(
                title: "缺少 yt-dlp",
                message: "请先在“环境”中安装 yt-dlp，再解析链接。"
            )
            return
        }
        guard let url = URLTextExtractor.extract(from: urlString) else {
            alert = AppAlert(
                title: "链接无效",
                message: "请粘贴视频链接，或包含链接的分享文案。"
            )
            return
        }
        urlString = url.absoluteString

        let preferredQuality = quality ?? defaultQuality
        if let cachedInfo = mediaInfoCache.value(for: url) {
            mediaInfo = cachedInfo
            selectedQuality = preferredQuality
            if autoDownload {
                enqueueDownload()
            }
            return
        }

        isResolving = true
        resolveStage = nil
        mediaInfo = nil

        Task {
            var usedBrowserFallback = false
            do {
                let cookieFile = await effectiveCookieFile()
                let info: MediaInfo
                do {
                    info = try await service.resolve(
                        url,
                        cookieFile: cookieFile,
                        cookieSource: cookieSource
                    )
                } catch let ytDlpError {
                    guard Self.shouldTryBrowserFallback(ytDlpError) else {
                        throw ytDlpError
                    }

                    usedBrowserFallback = true
                    resolveStage = "站点要求登录或验证，正在用内置浏览器重试…"
                    let resolver = BrowserMediaResolver()
                    browserResolver = resolver
                    defer { browserResolver = nil }
                    let browserResult = try await resolver.resolve(url)
                    _ = try? await loginSession.exportCookies()
                    info = BrowserMediaResolver.makeMediaInfo(
                        from: browserResult,
                        originalURL: url
                    )
                }

                mediaInfoCache.store(info, for: url)
                mediaInfo = info
                selectedQuality = preferredQuality
                if autoDownload {
                    enqueueDownload()
                }
            } catch {
                alert = AppAlert(
                    title: "解析失败",
                    message: error.localizedDescription,
                    showsLoginAction: Self.shouldOfferLogin(
                        for: error,
                        usedBrowserFallback: usedBrowserFallback
                    )
                )
            }
            isResolving = false
            resolveStage = nil
            processNextDeepLinkIfNeeded()
        }
    }

    func pasteAndResolve() {
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            alert = AppAlert(title: "剪贴板为空", message: "剪贴板里没有可用的视频链接。")
            return
        }

        urlString = text
        resolve()
    }

    func enqueueDownload() {
        guard let info = mediaInfo else { return }
        guard hasFFmpeg else {
            alert = AppAlert(
                title: "缺少 ffmpeg",
                message: "MP4 合并和 MP3/M4A 提取需要 ffmpeg。请先在“环境”中安装。"
            )
            return
        }

        DownloadNotifier.shared.requestAuthorization()
        let job = DownloadJob(
            url: info.webpageURL,
            directMedia: info.directMedia,
            title: info.title,
            quality: selectedQuality,
            outputDirectory: downloadDirectory
        )
        jobs.append(job)
        saveJobs()
        pump()
    }

    func pause(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              jobs[index].state == .downloading else {
            return
        }

        handles[id]?.cancel()
        jobs[index].state = .paused
        jobs[index].speed = nil
        jobs[index].eta = nil
        saveJobs()
        pump()
    }

    func cancel(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }

        handles[id]?.cancel()
        jobs[index].state = .cancelled
        jobs[index].speed = nil
        jobs[index].eta = nil
        saveJobs()
        pump()
    }

    func resume(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              jobs[index].state.canResume else {
            return
        }

        if handles[id] != nil {
            resumeAfterStop.insert(id)
            return
        }

        jobs[index].state = .queued
        jobs[index].progress = 0
        jobs[index].speed = nil
        jobs[index].eta = nil
        jobs[index].error = nil
        saveJobs()
        pump()
    }

    func remove(_ id: UUID) {
        handles[id]?.cancel()
        handles[id] = nil
        resumeAfterStop.remove(id)
        jobs.removeAll { $0.id == id }
        saveJobs()
        pump()
    }

    func clearCompleted() {
        jobs.removeAll { $0.state == .completed }
        saveJobs()
    }

    func reveal(_ id: UUID) {
        guard let job = jobs.first(where: { $0.id == id }) else { return }

        if let fileURL = job.fileURL,
           FileManager.default.fileExists(atPath: fileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        } else {
            NSWorkspace.shared.open(job.outputDirectory)
        }
    }

    func chooseDownloadDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "选择"
        panel.directoryURL = downloadDirectory

        if panel.runModal() == .OK, let url = panel.url {
            downloadDirectory = url
        }
    }

    func openDownloadDirectory() {
        NSWorkspace.shared.open(downloadDirectory)
    }

    func copyDiagnostics() {
        Task {
            let report = await makeDiagnosticReport()
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(report, forType: .string)
            alert = AppAlert(
                title: "诊断信息已复制",
                message: "把剪贴板内容粘贴到反馈里即可。"
            )
        }
    }

    private func pump() {
        while activeJobCount < maxConcurrent,
              let next = jobs.first(where: { $0.state == .queued }) {
            start(next.id)
        }
    }

    private func start(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              jobs[index].state == .queued else {
            return
        }

        let job = jobs[index]
        jobs[index].state = .downloading
        jobs[index].progress = 0
        jobs[index].error = nil
        saveJobs()

        Task { @MainActor [weak self] in
            guard let self else { return }
            let cookieFile = await self.effectiveCookieFile()

            guard let index = self.jobs.firstIndex(where: { $0.id == id }),
                  self.jobs[index].state == .downloading else {
                return
            }

            do {
                let handle = try self.service.download(
                    DownloadRequest(
                        url: job.url,
                        quality: job.quality,
                        outputDirectory: job.outputDirectory,
                        cookieFile: cookieFile,
                        cookieSource: self.cookieSource,
                        downloadSubtitles: self.downloadSubtitles && self.hasFFmpeg,
                        subtitleLanguages: self.subtitleLanguages,
                        directMedia: job.directMedia,
                        outputTitle: job.title
                    ),
                    progress: { [weak self] update in
                        Task { @MainActor in
                            self?.updateProgress(id: id, update: update)
                        }
                    },
                    completion: { [weak self] result in
                        Task { @MainActor in
                            self?.finish(id: id, result: result)
                        }
                    }
                )
                self.handles[id] = handle
            } catch {
                if let index = self.jobs.firstIndex(where: { $0.id == id }) {
                    self.jobs[index].state = .failed
                    self.jobs[index].error = error.localizedDescription
                }
                self.saveJobs()
                self.pump()
            }
        }
    }

    private func updateProgress(id: UUID, update: DownloadProgress) {
        guard let index = jobs.firstIndex(where: { $0.id == id }),
              jobs[index].state == .downloading else {
            return
        }

        jobs[index].progress = update.fraction
        jobs[index].speed = update.speed
        jobs[index].eta = update.eta
    }

    private func finish(id: UUID, result: Result<URL, Error>) {
        handles[id] = nil
        let shouldResume = resumeAfterStop.remove(id) != nil
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }

        if jobs[index].state == .paused || jobs[index].state == .cancelled {
            if shouldResume {
                jobs[index].state = .queued
                jobs[index].progress = 0
                jobs[index].error = nil
            }
            saveJobs()
            pump()
            return
        }

        switch result {
        case .success(let fileURL):
            jobs[index].state = .completed
            jobs[index].progress = 1
            jobs[index].fileURL = fileURL
            jobs[index].speed = nil
            jobs[index].eta = nil
            jobs[index].error = nil
            DownloadNotifier.shared.notifyCompleted(title: jobs[index].title)
        case .failure(let error):
            jobs[index].state = .failed
            jobs[index].speed = nil
            jobs[index].eta = nil
            jobs[index].error = error.localizedDescription
            DownloadNotifier.shared.notifyFailed(
                title: jobs[index].title,
                error: error.localizedDescription
            )
        }

        saveJobs()
        pump()
    }

    private func saveJobs() {
        store.save(jobs)
    }

    private func makeDiagnosticReport() async -> String {
        var lines = [
            "Downlink \(AppInfo.displayVersion)",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
        ]

#if arch(arm64)
        lines.append("Architecture: arm64")
#elseif arch(x86_64)
        lines.append("Architecture: x86_64")
#else
        lines.append("Architecture: unknown")
#endif

        lines.append("Download directory: \(downloadDirectory.path)")
        lines.append("Cookie source: \(cookieSource.rawValue)")
        lines.append("Built-in login preferred: \(preferBuiltinLogin ? "yes" : "no")")
        lines.append("Built-in login cookies: \(loginSession.cookieCount)")
        lines.append("Subtitles: \(downloadSubtitles ? "on" : "off")")

        if let ytDlp = toolStatus.ytDlp {
            lines.append("yt-dlp: \(ytDlp.path)")
            if let version = await service.version(of: ytDlp) {
                lines.append("yt-dlp version: \(version)")
            }
        } else {
            lines.append("yt-dlp: missing")
        }

        if let ffmpeg = toolStatus.ffmpeg {
            lines.append("ffmpeg: \(ffmpeg.path)")
            if let version = await service.version(of: ffmpeg) {
                lines.append("ffmpeg version: \(version)")
            }
        } else {
            lines.append("ffmpeg: missing")
        }

        let completed = jobs.filter { $0.state == .completed }.count
        let failed = jobs.filter { $0.state == .failed }.count
        lines.append("Jobs: \(jobs.count) total, \(completed) completed, \(failed) failed")
        return lines.joined(separator: "\n")
    }

    private func processNextDeepLinkIfNeeded() {
        drainDeepLinks(&pendingDeepLinks, isResolving: { self.isResolving }) { request in
            urlString = request.targetURL.absoluteString
            resolve(
                autoDownload: request.shouldAutoDownload && allowBrowserAutoDownload,
                quality: request.quality
            )
        }
    }

    private func effectiveCookieFile() async -> URL? {
        guard preferBuiltinLogin else { return nil }
        return try? await loginSession.exportCookies()
    }

    private static func looksLikeLoginRequired(_ error: Error) -> Bool {
        let message = error.localizedDescription.lowercased()
        return message.contains("login")
            || message.contains("log in")
            || message.contains("cookie")
            || message.contains("sign in")
            || message.contains("登录")
            || message.contains("fresh cookies")
    }

    private static func shouldTryBrowserFallback(_ error: Error) -> Bool {
        let message = error.localizedDescription.lowercased()
        return looksLikeLoginRequired(error)
            || message.contains("403")
            || message.contains("forbidden")
            || message.contains("not a bot")
            || message.contains("verification")
            || message.contains("private")
            || message.contains("authentication")
            || message.contains("requires")
    }

    private static func shouldOfferLogin(
        for error: Error,
        usedBrowserFallback: Bool
    ) -> Bool {
        if let browserError = error as? BrowserMediaResolverError {
            switch browserError {
            case .pageUnavailable:
                return false
            case .alreadyRunning, .noMedia, .timedOut, .navigationFailed:
                return true
            }
        }
        return looksLikeLoginRequired(error) || usedBrowserFallback
    }

    private func presentMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

}
