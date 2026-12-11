import SwiftUI

struct DownloadRow: View {
    let job: DownloadJob
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: stateIcon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(stateColor)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 5) {
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)

                HStack(spacing: 9) {
                    Text(job.quality.shortTitle)
                    Text(job.state.label)

                    if job.state == .downloading {
                        if let speed = job.speed, !speed.isEmpty {
                            Text(speed)
                        }
                        if let eta = job.eta, !eta.isEmpty {
                            Text("剩余 \(eta)")
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if job.state == .downloading || job.state == .paused {
                    ProgressView(value: job.progress)
                        .progressViewStyle(.linear)
                        .frame(maxWidth: 340)
                }

                if job.state == .failed, let error = job.error, !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 12)

            controls
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private var controls: some View {
        HStack(spacing: 6) {
            switch job.state {
            case .downloading:
                iconButton("pause.fill", help: "暂停") {
                    model.pause(job.id)
                }
                iconButton("xmark", help: "取消") {
                    model.cancel(job.id)
                }
            case .paused, .failed:
                iconButton("play.fill", help: "继续") {
                    model.resume(job.id)
                }
                iconButton("trash", help: "移除") {
                    model.remove(job.id)
                }
            case .completed:
                iconButton("folder", help: "在 Finder 中显示") {
                    model.reveal(job.id)
                }
                iconButton("trash", help: "移除记录") {
                    model.remove(job.id)
                }
            case .queued:
                iconButton("xmark", help: "取消") {
                    model.cancel(job.id)
                }
            case .cancelled:
                iconButton("arrow.clockwise", help: "重试") {
                    model.resume(job.id)
                }
                iconButton("trash", help: "移除") {
                    model.remove(job.id)
                }
            }
        }
    }

    private func iconButton(
        _ systemName: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 18, height: 18)
        }
        .buttonStyle(.borderless)
        .help(help)
    }

    private var stateIcon: String {
        switch job.state {
        case .queued:
            return "clock"
        case .downloading:
            return "arrow.down.circle.fill"
        case .paused:
            return "pause.circle.fill"
        case .completed:
            return "checkmark.circle.fill"
        case .failed:
            return "exclamationmark.circle.fill"
        case .cancelled:
            return "xmark.circle.fill"
        }
    }

    private var stateColor: Color {
        switch job.state {
        case .queued:
            return .secondary
        case .downloading:
            return .accentColor
        case .paused:
            return .orange
        case .completed:
            return .green
        case .failed:
            return .red
        case .cancelled:
            return .secondary
        }
    }
}
