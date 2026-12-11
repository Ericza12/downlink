import DownlinkCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var copiedInstallCommand = false

    var body: some View {
        Form {
            Section("下载") {
                Stepper(
                    "同时下载 \(model.maxConcurrent) 个任务",
                    value: $model.maxConcurrent,
                    in: 1...4
                )

                Picker("默认清晰度", selection: $model.defaultQuality) {
                    ForEach(DownloadQuality.allCases) { quality in
                        Text(quality.title).tag(quality)
                    }
                }
                .pickerStyle(.menu)

                HStack {
                    Text("保存目录")
                    Spacer()
                    Text(model.downloadDirectory.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Button("更改…") {
                        model.chooseDownloadDirectory()
                    }
                }
            }

            Section("浏览器与格式") {
                Toggle(
                    "允许浏览器直接开始下载",
                    isOn: Binding(
                        get: { model.allowBrowserAutoDownload },
                        set: { model.allowBrowserAutoDownload = $0 }
                    )
                )
                Text("关闭后，扩展发来的下载请求只会在 App 内解析，需手动加入队列。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("登录站点 cookies", selection: $model.cookieSource) {
                    ForEach(CookieSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.menu)
                Text("只在需要登录的网站启用；读取浏览器 cookie 可能触发 macOS 权限提示。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle(
                    "同时下载字幕",
                    isOn: Binding(
                        get: { model.downloadSubtitles },
                        set: { model.downloadSubtitles = $0 }
                    )
                )
                    .disabled(!model.hasFFmpeg)
                TextField("字幕语言，例如 zh.*,en", text: $model.subtitleLanguages)
                    .disabled(!model.downloadSubtitles)
                Text("字幕会转换为 SRT；自动字幕也会尝试下载。需要 ffmpeg。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("工具链") {
                if let ytDlp = model.toolStatus.ytDlp {
                    LabeledContent("yt-dlp", value: ytDlp.path)
                } else {
                    Label("未找到 yt-dlp", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }

                if let ffmpeg = model.toolStatus.ffmpeg {
                    LabeledContent("ffmpeg", value: ffmpeg.path)
                } else {
                    Label("未找到 ffmpeg", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }

                HStack(spacing: 8) {
                    Button("重新检测") {
                        model.refreshTools()
                    }

                    Button(copiedInstallCommand ? "已复制安装命令" : "复制安装命令") {
                        ToolchainInstaller.copyInstallCommand(
                            hasYtDlp: model.hasYtDlp,
                            hasFFmpeg: model.hasFFmpeg
                        )
                        copiedInstallCommand = true
                    }

                    Button("打开 Terminal") {
                        ToolchainInstaller.openTerminal()
                    }

                    if !ToolchainInstaller.hasHomebrew {
                        Button("安装 Homebrew") {
                            ToolchainInstaller.openHomebrew()
                        }
                    }
                }
                .buttonStyle(.bordered)

                Text(model.toolchainReady
                     ? "依赖只在你的 Mac 上运行。"
                     : "安装完成后点“重新检测”，排队中的任务会自动继续。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("关于") {
                LabeledContent("版本", value: AppInfo.displayVersion)
                LabeledContent("架构", value: architecture)
                LabeledContent("最低系统", value: "macOS 13")

                Text("当前是公开测试版（Beta）：依赖用户自行安装的 yt-dlp/ffmpeg，未经过 Developer ID 公证。正式分发前需要完成签名、公证、依赖许可证和更新机制。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Button("复制诊断信息") {
                        model.copyDiagnostics()
                    }
                    Button("打开下载目录") {
                        model.openDownloadDirectory()
                    }
                }
                .buttonStyle(.bordered)
            }
        }
        .formStyle(.grouped)
        .padding(16)
        .frame(width: 560)
    }

    private var architecture: String {
#if arch(arm64)
        return "Apple Silicon (arm64)"
#elseif arch(x86_64)
        return "Intel (x86_64)"
#else
        return "未知"
#endif
    }
}
