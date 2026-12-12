import DownlinkCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var loginSession = LoginSessionStore.shared
    @State private var copiedInstallCommand = false
    @State private var showingSiteData = false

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

            Section("站点登录（内置浏览器）") {
                Toggle(
                    "优先使用 Downlink 登录会话",
                    isOn: Binding(
                        get: { model.preferBuiltinLogin },
                        set: { model.preferBuiltinLogin = $0 }
                    )
                )

                HStack {
                    Label(
                        loginSession.hasSavedCookies
                            ? "已保存 \(loginSession.cookieCount) 个 cookies"
                            : "尚未保存登录 cookies",
                        systemImage: loginSession.hasSavedCookies
                            ? "checkmark.shield.fill"
                            : "lock.shield"
                    )
                    .font(.caption)
                    .foregroundStyle(
                        loginSession.hasSavedCookies ? Color.green : Color.secondary
                    )

                    Spacer()

                    Button("打开登录浏览器") {
                        model.openLoginBrowser()
                    }

                    Button("管理网站数据…") {
                        showingSiteData = true
                    }
                }

                Text("在 Downlink 自己的 WebKit 浏览器里登录抖音等站点；它只保存到 Downlink 的独立数据区，不读取 Safari/Chrome 的 cookies。登录后重新解析，若站点仍拒绝，再尝试下面的浏览器 cookies。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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

                Picker("备用 cookies 来源", selection: $model.cookieSource) {
                    ForEach(CookieSource.allCases) { source in
                        Text(source.title).tag(source)
                    }
                }
                .pickerStyle(.menu)
                Text("内置登录 cookies 不可用时才回退到这里；读取浏览器 cookies 可能触发 macOS 权限提示。")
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

                Text("请仅下载你拥有版权或已获得授权的内容。Downlink 与 Downie 无关联。")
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
        .frame(width: 620)
        .sheet(isPresented: $showingSiteData) {
            LoginWebsiteDataView(session: loginSession)
        }
        .task {
            await loginSession.refresh()
        }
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
