import AppKit
import SwiftUI

struct ToolchainOnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var hasSeenOnboarding: Bool
    @State private var copied = false

    private var command: String {
        ToolchainInstaller.installCommand(
            hasYtDlp: model.hasYtDlp,
            hasFFmpeg: model.hasFFmpeg
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: model.toolchainReady
                      ? "checkmark.seal.fill"
                      : "wrench.and.screwdriver.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(model.toolchainReady ? Color.green : Color.accentColor)

                VStack(alignment: .leading, spacing: 5) {
                    Text(model.toolchainReady ? "环境已就绪" : "首次使用，先装好下载工具")
                        .font(.title3.weight(.semibold))
                    Text(model.toolchainReady
                         ? "现在可以解析、下载 MP4，或提取 MP3/M4A。"
                         : "Downlink 使用 yt-dlp 解析站点，用 ffmpeg 合并视频和提取音频。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 8) {
                toolRow(
                    name: "yt-dlp",
                    detail: model.toolStatus.ytDlp?.path ?? "未找到",
                    installed: model.hasYtDlp
                )
                toolRow(
                    name: "ffmpeg",
                    detail: model.toolStatus.ffmpeg?.path ?? "未找到",
                    installed: model.hasFFmpeg
                )
            }

            if !model.toolchainReady {
                VStack(alignment: .leading, spacing: 9) {
                    Text("在 Terminal 里运行")
                        .font(.headline)

                    Text(command)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(Color(nsColor: .textBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(Color.primary.opacity(0.1))
                        )

                    HStack(spacing: 8) {
                        Button(copied ? "已复制" : "复制安装命令") {
                            ToolchainInstaller.copyInstallCommand(
                                hasYtDlp: model.hasYtDlp,
                                hasFFmpeg: model.hasFFmpeg
                            )
                            copied = true
                        }

                        Button("打开 Terminal") {
                            ToolchainInstaller.openTerminal()
                        }

                        if !ToolchainInstaller.hasHomebrew {
                            Button("先安装 Homebrew") {
                                ToolchainInstaller.openHomebrew()
                            }
                        }
                    }
                    .buttonStyle(.bordered)

                    Text(ToolchainInstaller.hasHomebrew
                         ? "安装完成后回到这里，点“重新检测”。"
                         : "没有检测到 Homebrew。请先打开 brew.sh 安装 Homebrew，再运行上面的命令。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Label(
                    "依赖只在你的 Mac 上运行，不会上传链接或文件。",
                    systemImage: "lock.shield"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            HStack {
                Button("稍后再设置") {
                    hasSeenOnboarding = true
                    dismiss()
                }
                .buttonStyle(.link)

                Spacer()

                Button("重新检测") {
                    model.refreshTools()
                    copied = false
                }

                Button(model.toolchainReady ? "完成" : "已安装，完成") {
                    model.refreshTools()
                    if model.toolchainReady {
                        hasSeenOnboarding = true
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 570)
    }

    private func toolRow(name: String, detail: String, installed: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: installed ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(installed ? Color.green : Color.orange)
                .frame(width: 20)

            Text(name)
                .font(.system(.body, design: .monospaced).weight(.medium))

            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}
