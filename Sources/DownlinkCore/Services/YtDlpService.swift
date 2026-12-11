import Foundation

public final class DownloadHandle: @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var cancelled = false

    init(process: Process) {
        self.process = process
    }

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()

        if process.isRunning {
            process.terminate()
        }
    }
}

public final class YtDlpService: @unchecked Sendable {
    public static let shared = YtDlpService()

    private let fileManager = FileManager.default
    private let activeHandlesLock = NSLock()
    private var activeHandles: [UUID: DownloadHandle] = [:]

    private init() {}

    public func status() -> ToolStatus {
        return ToolStatus(
            ytDlp: Self.findExecutable(named: "yt-dlp"),
            ffmpeg: Self.findExecutable(named: "ffmpeg")
        )
    }

    public func installedTools() -> ToolPaths? {
        let status = status()
        guard let ytDlp = status.ytDlp else { return nil }
        return ToolPaths(ytDlp: ytDlp, ffmpeg: status.ffmpeg)
    }

    public func tools() throws -> ToolPaths {
        guard let tools = installedTools() else {
            throw DownloadError.toolMissing("yt-dlp")
        }
        return tools
    }

    public func resolve(
        _ url: URL,
        cookieFile: URL? = nil,
        cookieSource: CookieSource = .none
    ) async throws -> MediaInfo {
        let toolPaths = try tools()
        var arguments = [
            "--ignore-config",
            "--no-warnings",
            "--no-color",
            "--no-playlist",
            "--skip-download",
            "--dump-single-json",
            "--socket-timeout", "20"
        ]
        Self.appendCookieArguments(
            &arguments,
            cookieFile: cookieFile,
            cookieSource: cookieSource
        )
        arguments.append(url.absoluteString)

        let result = try await ProcessRunner.run(
            executable: toolPaths.ytDlp,
            arguments: arguments,
            timeout: 45
        )

        guard result.status == 0 else {
            throw DownloadError.processFailed(Self.errorText(from: result.stderr))
        }

        return try MediaInfoParser.parse(result.stdout, originalURL: url)
    }

    @discardableResult
    public func download(
        _ request: DownloadRequest,
        progress: @escaping (DownloadProgress) -> Void,
        completion: @escaping (Result<URL, Error>) -> Void
    ) throws -> DownloadHandle {
        let toolPaths = try tools()
        try fileManager.createDirectory(
            at: request.outputDirectory,
            withIntermediateDirectories: true
        )

        if let directMedia = request.directMedia,
           let audioURL = directMedia.audioURL,
           audioURL != directMedia.url {
            return try downloadDirectStreams(
                request,
                directMedia: directMedia,
                audioURL: audioURL,
                progress: progress,
                completion: completion
            )
        }

        let markerURL = fileManager.temporaryDirectory
            .appendingPathComponent("downlink-\(UUID().uuidString).path")
        fileManager.createFile(atPath: markerURL.path, contents: nil)

        let sanitizedTitle = Self.sanitizedOutputTitle(request.outputTitle)
        let outputTemplate: String
        if let sanitizedTitle {
            outputTemplate = request.quality.isAudioOnly
                ? "\(sanitizedTitle) [audio].%(ext)s"
                : "\(sanitizedTitle).%(ext)s"
        } else {
            outputTemplate = request.quality.isAudioOnly
                ? "%(title).180B [%(id)s] [audio].%(ext)s"
                : "%(title).180B [%(id)s].%(ext)s"
        }

        var arguments = [
            "--ignore-config",
            "--no-color",
            "--newline",
            "--no-playlist",
            "--continue",
            "--socket-timeout", "20",
            "-P", request.outputDirectory.path,
            "-o", outputTemplate,
            "--print-to-file", "after_move:filepath", markerURL.path,
            "--progress-template",
            "DLPROGRESS|%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s",
            "-f", request.quality.formatSelector
        ]

        Self.appendCookieArguments(
            &arguments,
            cookieFile: request.cookieFile,
            cookieSource: request.cookieSource
        )

        if request.downloadSubtitles, toolPaths.ffmpeg != nil {
            let languages = request.subtitleLanguages
                .trimmingCharacters(in: .whitespacesAndNewlines)
            arguments.append(contentsOf: [
                "--write-subs",
                "--write-auto-subs",
                "--sub-langs", languages.isEmpty ? "zh.*,en" : languages,
                "--convert-subs", "srt"
            ])
        }

        if let ffmpeg = toolPaths.ffmpeg {
            arguments.append(contentsOf: ["--ffmpeg-location", ffmpeg.path])
        }

        if let directMedia = request.directMedia {
            if let referer = directMedia.referer {
                arguments.append(contentsOf: ["--referer", referer.absoluteString])
            }
            if let userAgent = directMedia.userAgent, !userAgent.isEmpty {
                arguments.append(contentsOf: ["--user-agent", userAgent])
            }
        }

        if request.quality.isAudioOnly {
            let audioFormat = request.quality == .audioM4A ? "m4a" : "mp3"
            arguments.append(contentsOf: [
                "--extract-audio",
                "--audio-format", audioFormat,
                "--audio-quality", "0"
            ])
        } else {
            arguments.append(contentsOf: ["--merge-output-format", "mp4"])
        }

        arguments.append((request.directMedia?.url ?? request.url).absoluteString)

        let process = Process()
        process.executableURL = toolPaths.ytDlp
        process.arguments = arguments
        process.currentDirectoryURL = request.outputDirectory
        process.standardInput = FileHandle.nullDevice

        var environment = ProcessInfo.processInfo.environment
        let rawSearchDirectories: [String?] = [
            toolPaths.ytDlp.deletingLastPathComponent().path,
            toolPaths.ffmpeg?.deletingLastPathComponent().path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/opt/local/bin",
            "/usr/bin",
            "/bin"
        ]
        let searchDirectories = rawSearchDirectories.compactMap { $0 }
        let existingPath = environment["PATH"] ?? ""
        environment["PATH"] = (searchDirectories + existingPath.split(separator: ":").map(String.init))
            .filter { !$0.isEmpty }
            .joined(separator: ":")
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let handle = DownloadHandle(process: process)
        let handleID = UUID()
        register(handle, id: handleID)
        let ioQueue = DispatchQueue(label: "com.downlink.yt-dlp.\(UUID().uuidString)")
        let readGroup = DispatchGroup()
        var stdoutBuffer = Data()
        var stderrBuffer = Data()
        var stderrTail: [String] = []

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let readable = stdoutPipe.fileHandleForReading
            while true {
                let data = readable.availableData
                if data.isEmpty { break }

                ioQueue.sync {
                    stdoutBuffer.append(data)
                    Self.consumeLines(from: &stdoutBuffer) { line in
                        guard let update = Self.parseProgress(line) else { return }
                        progress(update)
                    }
                }
            }
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let readable = stderrPipe.fileHandleForReading
            while true {
                let data = readable.availableData
                if data.isEmpty { break }

                ioQueue.sync {
                    stderrBuffer.append(data)
                    Self.consumeLines(from: &stderrBuffer) { line in
                        stderrTail.append(line)
                        if stderrTail.count > 40 {
                            stderrTail.removeFirst(stderrTail.count - 40)
                        }
                    }
                }
            }
            readGroup.leave()
        }

        process.terminationHandler = { terminatedProcess in
            self.unregister(id: handleID)
            readGroup.wait()

            let errorText: String = ioQueue.sync {
                if !stdoutBuffer.isEmpty {
                    let remaining = String(decoding: stdoutBuffer, as: UTF8.self)
                    if let update = Self.parseProgress(remaining) {
                        progress(update)
                    }
                    stdoutBuffer.removeAll()
                }

                if !stderrBuffer.isEmpty {
                    Self.consumeLines(from: &stderrBuffer) { line in
                        stderrTail.append(line)
                    }
                    let leftover = String(decoding: stderrBuffer, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !leftover.isEmpty {
                        stderrTail.append(leftover)
                    }
                    stderrBuffer.removeAll()
                }

                if stderrTail.count > 40 {
                    stderrTail.removeFirst(stderrTail.count - 40)
                }

                return stderrTail
                    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    .suffix(20)
                    .joined(separator: "\n")
            }

            let markerText = (try? String(contentsOf: markerURL, encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            try? self.fileManager.removeItem(at: markerURL)

            DispatchQueue.main.async {
                if handle.isCancelled {
                    completion(.failure(DownloadError.cancelled))
                    return
                }

                if terminatedProcess.terminationStatus == 0 {
                    guard !markerText.isEmpty else {
                        completion(.failure(DownloadError.outputPathMissing))
                        return
                    }
                    completion(.success(URL(fileURLWithPath: markerText)))
                    return
                }

                completion(
                    .failure(
                        DownloadError.processFailed(
                            errorText.isEmpty
                                ? "yt-dlp 退出码 \(terminatedProcess.terminationStatus)"
                                : errorText
                        )
                    )
                )
            }
        }

        do {
            try process.run()
        } catch {
            unregister(id: handleID)
            stdoutPipe.fileHandleForWriting.closeFile()
            stderrPipe.fileHandleForWriting.closeFile()
            try? fileManager.removeItem(at: markerURL)
            throw DownloadError.processFailed(
                "无法启动 yt-dlp：\(error.localizedDescription)"
            )
        }

        return handle
    }

    private func downloadDirectStreams(
        _ request: DownloadRequest,
        directMedia: DirectMediaSource,
        audioURL: URL,
        progress: @escaping (DownloadProgress) -> Void,
        completion: @escaping (Result<URL, Error>) -> Void
    ) throws -> DownloadHandle {
        let toolPaths = try tools()
        guard let ffmpeg = toolPaths.ffmpeg else {
            throw DownloadError.toolMissing("ffmpeg")
        }

        let baseTitle = Self.sanitizedOutputTitle(request.outputTitle)
            ?? "Downlink-\(UUID().uuidString.prefix(8))"
        let title = request.quality.isAudioOnly
            ? "\(baseTitle) [audio]"
            : baseTitle
        let fileExtension: String
        switch request.quality {
        case .audioM4A:
            fileExtension = "m4a"
        case .audioMP3:
            fileExtension = "mp3"
        default:
            fileExtension = "mp4"
        }
        let outputURL = request.outputDirectory
            .appendingPathComponent("\(title).\(fileExtension)")
        let headers = Self.httpHeaders(for: directMedia)
        var arguments: [String] = []

        if request.quality.isAudioOnly {
            Self.appendHTTPInput(&arguments, url: audioURL, headers: headers)
            arguments.append("-vn")
            if request.quality == .audioM4A {
                arguments.append(contentsOf: ["-c:a", "aac", "-b:a", "192k"])
            } else {
                arguments.append(contentsOf: ["-c:a", "libmp3lame", "-q:a", "0"])
            }
        } else {
            Self.appendHTTPInput(&arguments, url: directMedia.url, headers: headers)
            Self.appendHTTPInput(&arguments, url: audioURL, headers: headers)
            arguments.append(contentsOf: [
                "-map", "0:v:0",
                "-map", "1:a:0",
                "-c", "copy",
                "-movflags", "+faststart"
            ])
        }

        return try runFFmpeg(
            executable: ffmpeg,
            inputArguments: arguments,
            outputURL: outputURL,
            duration: directMedia.duration,
            progress: progress,
            completion: completion
        )
    }

    private func runFFmpeg(
        executable: URL,
        inputArguments: [String],
        outputURL: URL,
        duration: Double?,
        progress: @escaping (DownloadProgress) -> Void,
        completion: @escaping (Result<URL, Error>) -> Void
    ) throws -> DownloadHandle {
        let process = Process()
        process.executableURL = executable
        process.arguments = [
            "-y",
            "-hide_banner",
            "-nostdin",
            "-loglevel", "error",
            "-progress", "pipe:1",
            "-nostats"
        ] + inputArguments + [outputURL.path]
        process.currentDirectoryURL = outputURL.deletingLastPathComponent()
        process.standardInput = FileHandle.nullDevice
        process.environment = ProcessInfo.processInfo.environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let handle = DownloadHandle(process: process)
        let handleID = UUID()
        register(handle, id: handleID)
        let ioQueue = DispatchQueue(label: "com.downlink.ffmpeg.\(UUID().uuidString)")
        let readGroup = DispatchGroup()
        var stdoutBuffer = Data()
        var stderrBuffer = Data()
        var stderrTail: [String] = []

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let readable = stdoutPipe.fileHandleForReading
            while true {
                let data = readable.availableData
                if data.isEmpty { break }

                ioQueue.sync {
                    stdoutBuffer.append(data)
                    Self.consumeLines(from: &stdoutBuffer) { line in
                        guard let update = Self.parseFFmpegProgress(
                            line,
                            duration: duration
                        ) else {
                            return
                        }
                        progress(update)
                    }
                }
            }
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let readable = stderrPipe.fileHandleForReading
            while true {
                let data = readable.availableData
                if data.isEmpty { break }

                ioQueue.sync {
                    stderrBuffer.append(data)
                    Self.consumeLines(from: &stderrBuffer) { line in
                        stderrTail.append(line)
                        if stderrTail.count > 40 {
                            stderrTail.removeFirst(stderrTail.count - 40)
                        }
                    }
                }
            }
            readGroup.leave()
        }

        process.terminationHandler = { terminatedProcess in
            self.unregister(id: handleID)
            readGroup.wait()

            let errorText: String = ioQueue.sync {
                if !stdoutBuffer.isEmpty {
                    Self.consumeLines(from: &stdoutBuffer) { line in
                        if let update = Self.parseFFmpegProgress(
                            line,
                            duration: duration
                        ) {
                            progress(update)
                        }
                    }
                    stdoutBuffer.removeAll()
                }

                if !stderrBuffer.isEmpty {
                    let leftover = String(decoding: stderrBuffer, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !leftover.isEmpty {
                        stderrTail.append(leftover)
                    }
                    stderrBuffer.removeAll()
                }

                if stderrTail.count > 40 {
                    stderrTail.removeFirst(stderrTail.count - 40)
                }

                return stderrTail
                    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    .suffix(20)
                    .joined(separator: "\n")
            }

            DispatchQueue.main.async {
                if handle.isCancelled {
                    completion(.failure(DownloadError.cancelled))
                    return
                }

                if terminatedProcess.terminationStatus == 0 {
                    let attributes = try? self.fileManager.attributesOfItem(
                        atPath: outputURL.path
                    )
                    let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                    guard size > 0 else {
                        completion(.failure(DownloadError.outputPathMissing))
                        return
                    }
                    completion(.success(outputURL))
                    return
                }

                completion(
                    .failure(
                        DownloadError.processFailed(
                            errorText.isEmpty
                                ? "ffmpeg 退出码 \(terminatedProcess.terminationStatus)"
                                : errorText
                        )
                    )
                )
            }
        }

        do {
            try process.run()
        } catch {
            unregister(id: handleID)
            stdoutPipe.fileHandleForWriting.closeFile()
            stderrPipe.fileHandleForWriting.closeFile()
            throw DownloadError.processFailed(
                "无法启动 ffmpeg：\(error.localizedDescription)"
            )
        }

        return handle
    }

    public func cancelAll() {
        activeHandlesLock.lock()
        let handles = Array(activeHandles.values)
        activeHandles.removeAll()
        activeHandlesLock.unlock()
        handles.forEach { $0.cancel() }
    }

    public func version(of executable: URL) async -> String? {
        let arguments = executable.lastPathComponent == "ffmpeg" ? ["-version"] : ["--version"]
        guard let result = try? await ProcessRunner.run(
            executable: executable,
            arguments: arguments,
            timeout: 10
        ), result.status == 0 else {
            return nil
        }

        let output = String(decoding: result.stdout, as: UTF8.self)
        return output
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init)
    }

    private func register(_ handle: DownloadHandle, id: UUID) {
        activeHandlesLock.lock()
        activeHandles[id] = handle
        activeHandlesLock.unlock()
    }

    private func unregister(id: UUID) {
        activeHandlesLock.lock()
        activeHandles[id] = nil
        activeHandlesLock.unlock()
    }

    private static func httpHeaders(for source: DirectMediaSource) -> String {
        var lines: [String] = []
        if let referer = source.referer {
            lines.append("Referer: \(referer.absoluteString)")
        }
        if let userAgent = source.userAgent, !userAgent.isEmpty {
            lines.append("User-Agent: \(userAgent)")
        }
        return lines.map { $0 + "\r\n" }.joined()
    }

    private static func appendHTTPInput(
        _ arguments: inout [String],
        url: URL,
        headers: String
    ) {
        if !headers.isEmpty {
            arguments.append(contentsOf: ["-headers", headers])
        }
        arguments.append(contentsOf: ["-i", url.absoluteString])
    }

    private static func parseFFmpegProgress(
        _ line: String,
        duration: Double?
    ) -> DownloadProgress? {
        if line == "progress=end" {
            return DownloadProgress(
                fraction: 1,
                downloadedBytes: nil,
                totalBytes: nil,
                speed: nil,
                eta: nil
            )
        }

        let prefixes = ["out_time_us=", "out_time_ms="]
        guard let prefix = prefixes.first(where: { line.hasPrefix($0) }),
              let microseconds = Double(String(line.dropFirst(prefix.count))),
              microseconds.isFinite else {
            return nil
        }

        let fraction: Double
        if let duration, duration.isFinite, duration > 0 {
            fraction = microseconds / 1_000_000 / duration
        } else {
            fraction = 0
        }
        return DownloadProgress(
            fraction: fraction,
            downloadedBytes: nil,
            totalBytes: nil,
            speed: nil,
            eta: nil
        )
    }

    private static func appendCookieArguments(
        _ arguments: inout [String],
        cookieFile: URL?,
        cookieSource: CookieSource
    ) {
        if let cookieFile,
           FileManager.default.isReadableFile(atPath: cookieFile.path) {
            arguments.append(contentsOf: ["--cookies", cookieFile.path])
            return
        }
        guard cookieSource != .none else { return }
        arguments.append(contentsOf: ["--cookies-from-browser", cookieSource.rawValue])
    }

    private static func sanitizedOutputTitle(_ title: String?) -> String? {
        guard let title else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let replaced = trimmed
            .replacingOccurrences(of: "/", with: "／")
            .replacingOccurrences(of: ":", with: "：")
            .replacingOccurrences(of: "\\", with: "＼")
            .replacingOccurrences(of: "%", with: "％")
            .replacingOccurrences(of: "\0", with: "")
        return String(replaced.prefix(160))
    }

    private static func findExecutable(named name: String) -> URL? {
        let environment = ProcessInfo.processInfo.environment
        let environmentKey = name == "yt-dlp" ? "YTDLP_PATH" : "FFMPEG_PATH"
        if let customPath = environment[environmentKey], !customPath.isEmpty,
           FileManager.default.isExecutableFile(atPath: customPath) {
            return URL(fileURLWithPath: customPath)
        }

        if let resourceURL = Bundle.main.resourceURL?
            .appendingPathComponent(name),
           FileManager.default.isExecutableFile(atPath: resourceURL.path) {
            return resourceURL
        }

        var candidates = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/opt/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]

        if let path = environment["PATH"] {
            candidates.append(contentsOf: path.split(separator: ":").map {
                URL(fileURLWithPath: String($0)).appendingPathComponent(name).path
            })
        }

        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }

    private static func consumeLines(from buffer: inout Data, _ body: (String) -> Void) {
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)

            let line = String(decoding: lineData, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty {
                body(line)
            }
        }
    }

    private static func parseProgress(_ line: String) -> DownloadProgress? {
        let prefix = "DLPROGRESS|"
        guard line.hasPrefix(prefix) else { return nil }

        let payload = line.dropFirst(prefix.count)
        let fields = payload
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard fields.count >= 5 else { return nil }

        let downloaded = Int64(fields[0].replacingOccurrences(of: "NA", with: ""))
        let total = Int64(fields[1].replacingOccurrences(of: "NA", with: ""))
            ?? Int64(fields[2].replacingOccurrences(of: "NA", with: ""))

        var fraction: Double = 0
        if let downloaded, let total, total > 0 {
            fraction = Double(downloaded) / Double(total)
        } else if fields[3].hasSuffix("%"),
                  let percent = Double(fields[3].dropLast()) {
            fraction = percent / 100
        }

        let speedText = fields[4]
        let speed = speedText.isEmpty
            || speedText == "NA"
            || speedText.localizedCaseInsensitiveContains("Unknown")
            ? nil
            : speedText

        let etaText = fields.count > 5 ? fields[5] : ""
        let eta = etaText.isEmpty
            || etaText == "NA"
            || etaText.localizedCaseInsensitiveContains("Unknown")
            ? nil
            : etaText

        return DownloadProgress(
            fraction: min(max(fraction, 0), 1),
            downloadedBytes: downloaded,
            totalBytes: total,
            speed: speed,
            eta: eta
        )
    }

    private static func errorText(from data: Data) -> String {
        let text = String(decoding: data, as: UTF8.self)
        let lines = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return lines.suffix(20).joined(separator: "\n")
    }
}
