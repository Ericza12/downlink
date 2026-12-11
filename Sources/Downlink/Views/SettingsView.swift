import DownlinkCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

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

            Section("工具链") {
                if let tools = model.toolPaths {
                    LabeledContent("yt-dlp", value: tools.ytDlp.path)
                    LabeledContent(
                        "ffmpeg",
                        value: tools.ffmpeg?.path ?? "未找到（视频合并和 MP3 提取会失败）"
                    )
                } else {
                    Label("未找到 yt-dlp", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text("请运行：brew install yt-dlp ffmpeg")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("关于") {
                LabeledContent("版本", value: "0.1.1 MVP")
                Text("开发版依赖系统中安装的 yt-dlp 与 ffmpeg；正式分发前需要单独处理依赖许可证、签名和公证。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(16)
        .frame(width: 540)
    }
}
