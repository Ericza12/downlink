import SwiftUI

struct DownloadRow: View {
    let job: DownloadJob
    @EnvironmentObject private var model: AppModel
    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: stateIcon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(stateColor)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 5) {
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text(job.quality.shortTitle)
                    Text("·")
                    Text(job.state.label)

                    if job.state == .downloading {
                        if let speed = job.speed, !speed.isEmpty {
                            Text("·")
                            Text(speed)
                        }
                        if let eta = job.eta, !eta.isEmpty {
                            Text("·")
                            Text("剩余 \(eta)")
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if job.state == .downloading || job.state == .paused {
                    ProgressView(value: job.progress)
                        .progressViewStyle(.linear)
                        .tint(stateColor)
                        .scaleEffect(x: 1, y: 0.8, anchor: .center)
                        .frame(maxWidth: 360)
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
                .opacity(isHovering ? 1 : 0.68)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            Color.primary.opacity(isHovering ? 0.035 : 0)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 4) {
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
        .controlSize(.small)
        .foregroundStyle(.secondary)
        .help(help)
        .accessibilityLabel(help)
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
