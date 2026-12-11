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

    private init() {}

    public func tools() throws -> ToolPaths {
        guard let ytDlp = Self.findExecutable(named: "yt-dlp") else {
            throw DownloadError.toolMissing("yt-dlp")
        }
        return ToolPaths(
            ytDlp: ytDlp,
            ffmpeg: Self.findExecutable(named: "ffmpeg")
        )
    }

    public func resolve(_ url: URL) async throws -> MediaInfo {
        let toolPaths = try tools()
        let result = try await ProcessRunner.run(
            executable: toolPaths.ytDlp,
            arguments: [
                "--ignore-config",
                "--no-warnings",
                "--no-color",
                "--no-playlist",
                "--skip-download",
                "--dump-single-json",
                "--socket-timeout", "20",
                url.absoluteString
            ],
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

        let markerURL = fileManager.temporaryDirectory
            .appendingPathComponent("downlink-\(UUID().uuidString).path")
        fileManager.createFile(atPath: markerURL.path, contents: nil)

        let outputTemplate = request.quality.isAudioOnly
            ? "%(title).180B [%(id)s] [audio].%(ext)s"
            : "%(title).180B [%(id)s].%(ext)s"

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

        if let ffmpeg = toolPaths.ffmpeg {
            arguments.append(contentsOf: ["--ffmpeg-location", ffmpeg.path])
        }

        if request.quality.isAudioOnly {
            arguments.append(contentsOf: [
                "--extract-audio",
                "--audio-format", "mp3",
                "--audio-quality", "0"
            ])
        } else {
            arguments.append(contentsOf: ["--merge-output-format", "mp4"])
        }

        arguments.append(request.url.absoluteString)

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
            stdoutPipe.fileHandleForWriting.closeFile()
            stderrPipe.fileHandleForWriting.closeFile()
            try? fileManager.removeItem(at: markerURL)
            throw DownloadError.processFailed(
                "无法启动 yt-dlp：\(error.localizedDescription)"
            )
        }

        return handle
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
