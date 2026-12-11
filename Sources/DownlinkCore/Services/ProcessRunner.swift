import Foundation

struct ProcessResult {
    let stdout: Data
    let stderr: Data
    let status: Int32
}

enum ProcessRunner {
    static func run(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice

                var environment = ProcessInfo.processInfo.environment
                let searchDirectories = [
                    executable.deletingLastPathComponent().path,
                    "/opt/homebrew/bin",
                    "/usr/local/bin",
                    "/opt/local/bin",
                    "/usr/bin",
                    "/bin"
                ]
                let existingPath = environment["PATH"] ?? ""
                let mergedPath = (searchDirectories + existingPath.split(separator: ":").map(String.init))
                    .filter { !$0.isEmpty }
                    .joined(separator: ":")
                environment["PATH"] = mergedPath
                process.environment = environment

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(
                        throwing: DownloadError.processFailed(
                            "无法启动 \(executable.lastPathComponent)：\(error.localizedDescription)"
                        )
                    )
                    return
                }

                var stdout = Data()
                var stderr = Data()
                let readGroup = DispatchGroup()

                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    stdout = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    readGroup.leave()
                }

                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    readGroup.leave()
                }

                let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                var didTimeOut = false
                timer.schedule(deadline: .now() + timeout)
                timer.setEventHandler {
                    guard process.isRunning else { return }
                    didTimeOut = true
                    process.terminate()
                }
                timer.resume()

                process.waitUntilExit()
                timer.cancel()
                readGroup.wait()

                if didTimeOut {
                    continuation.resume(
                        throwing: DownloadError.processFailed("yt-dlp 解析超时，请检查网络后重试。")
                    )
                    return
                }

                continuation.resume(
                    returning: ProcessResult(
                        stdout: stdout,
                        stderr: stderr,
                        status: process.terminationStatus
                    )
                )
            }
        }
    }
}
