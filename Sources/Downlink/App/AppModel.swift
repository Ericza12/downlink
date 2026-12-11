import AppKit
import Combine
import DownlinkCore
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var urlString = ""
    @Published private(set) var mediaInfo: MediaInfo?
    @Published var selectedQuality: DownloadQuality = .best
    @Published private(set) var isResolving = false
    @Published private(set) var jobs: [DownloadJob]
    @Published var alert: AppAlert?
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

    private let defaults = UserDefaults.standard
    private let service = YtDlpService.shared
    private let store = JobStore()
    private var mediaInfoCache = MediaInfoCache()
    private var handles: [UUID: DownloadHandle] = [:]
    private var resumeAfterStop: Set<UUID> = []
    private var deepLinkObserver: NSObjectProtocol?
    private var pendingDeepLinks = DeepLinkRequestQueue()

    private enum Keys {
        static let downloadDirectory = "downloadDirectory"
        static let defaultQuality = "defaultQuality"
        static let maxConcurrent = "maxConcurrent"
    }

    init() {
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
    }

    deinit {
        if let deepLinkObserver {
            NotificationCenter.default.removeObserver(deepLinkObserver)
        }
    }

    var toolPaths: ToolPaths? {
        try? service.tools()
    }

    var activeJobCount: Int {
        jobs.filter { $0.state == .downloading }.count
    }

    func resolve() {
        resolve(autoDownload: false, quality: nil)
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
        guard let url = normalizedURL(urlString) else {
            alert = AppAlert(
                title: "链接无效",
                message: "请粘贴完整的 http 或 https 视频链接。"
            )
            return
        }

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
        mediaInfo = nil

        Task {
            do {
                let info = try await service.resolve(url)
                mediaInfoCache.store(info, for: url)
                mediaInfo = info
                selectedQuality = preferredQuality
                if autoDownload {
                    enqueueDownload()
                }
            } catch {
                alert = AppAlert(
                    title: "解析失败",
                    message: error.localizedDescription
                )
            }
            isResolving = false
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

        let job = DownloadJob(
            url: info.webpageURL,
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

        do {
            let handle = try service.download(
                DownloadRequest(
                    url: job.url,
                    quality: job.quality,
                    outputDirectory: job.outputDirectory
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
            handles[id] = handle
        } catch {
            if let index = jobs.firstIndex(where: { $0.id == id }) {
                jobs[index].state = .failed
                jobs[index].error = error.localizedDescription
            }
            saveJobs()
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
        case .failure(let error):
            jobs[index].state = .failed
            jobs[index].speed = nil
            jobs[index].eta = nil
            jobs[index].error = error.localizedDescription
        }

        saveJobs()
        pump()
    }

    private func saveJobs() {
        store.save(jobs)
    }

    private func processNextDeepLinkIfNeeded() {
        drainDeepLinks(&pendingDeepLinks, isResolving: { self.isResolving }) { request in
            urlString = request.targetURL.absoluteString
            resolve(autoDownload: request.shouldAutoDownload, quality: request.quality)
        }
    }

    private func presentMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain }) else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
    }

    private func normalizedURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              let host = components.host,
              !host.isEmpty,
              ["http", "https"].contains(scheme),
              let url = components.url else {
            return nil
        }
        return url
    }
}
