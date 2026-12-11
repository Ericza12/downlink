import DownlinkCore
import Foundation

@main
struct DownlinkCLI {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let command = arguments.first else {
            printUsage()
            exit(1)
        }

        switch command {
        case "resolve":
            guard arguments.count >= 2,
                  let url = URLTextExtractor.extract(from: arguments[1]) else {
                printUsage()
                exit(1)
            }

            do {
                let info = try await YtDlpService.shared.resolve(url)
                print("标题: \(info.title)")
                if let uploader = info.uploader {
                    print("作者: \(uploader)")
                }
                if let siteName = info.siteName {
                    print("站点: \(siteName)")
                }
                if !info.durationText.isEmpty {
                    print("时长: \(info.durationText)")
                }
                print("可用清晰度: \(info.availableHeights.map { "\($0)p" }.joined(separator: ", "))")
                print("格式数: \(info.formats.count)")
            } catch {
                fputs("解析失败: \(error.localizedDescription)\n", stderr)
                exit(1)
            }

        case "download":
            guard arguments.count >= 4 else {
                printUsage()
                exit(1)
            }

            let urlText = arguments[1]
            let qualityText = arguments[2]
            let outputPath = arguments[3]
            guard let url = URLTextExtractor.extract(from: urlText) else {
                fputs("无效链接\n", stderr)
                exit(1)
            }
            guard let quality = DownloadQuality(rawValue: qualityText) else {
                fputs(
                    "无效清晰度。可选：\(DownloadQuality.allCases.map(\.rawValue).joined(separator: ", "))\n",
                    stderr
                )
                exit(1)
            }

            do {
                let fileURL = try await download(
                    url: url,
                    quality: quality,
                    outputDirectory: URL(fileURLWithPath: outputPath)
                )
                print("完成: \(fileURL.path)")
            } catch {
                fputs("\n下载失败: \(error.localizedDescription)\n", stderr)
                exit(1)
            }

        default:
            printUsage()
            exit(1)
        }
    }

    private static func download(
        url: URL,
        quality: DownloadQuality,
        outputDirectory: URL
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            do {
                _ = try YtDlpService.shared.download(
                    DownloadRequest(
                        url: url,
                        quality: quality,
                        outputDirectory: outputDirectory
                    ),
                    progress: { update in
                        var line = "\r\(update.percentText)"
                        if let speed = update.speed {
                            line += "  \(speed)"
                        }
                        if let eta = update.eta {
                            line += "  剩余 \(eta)"
                        }
                        fputs(line, stderr)
                    },
                    completion: { result in
                        fputs("\n", stderr)
                        continuation.resume(with: result)
                    }
                )
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private static func printUsage() {
        print(
            """
            用法：
              downlink-cli resolve <url>
              downlink-cli download <url> <quality> <output-directory>

            清晰度：
              \(DownloadQuality.allCases.map(\.rawValue).joined(separator: ", "))
            """
        )
    }
}
