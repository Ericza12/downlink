import DownlinkCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isDropTarget = false
    @State private var showToolchainSheet = false
    @AppStorage("hasSeenToolchainOnboarding") private var hasSeenToolchainOnboarding = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !model.toolchainReady {
                toolchainBanner
            }

            ScrollView {
                VStack(spacing: 16) {
                    inputCard

                    if let info = model.mediaInfo {
                        mediaCard(info)
                    }

                    queueCard

                    Text("请仅下载你拥有版权或已获得授权的内容。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                .padding(20)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 760, minHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .onDrop(
            of: [UTType.url, UTType.plainText],
            isTargeted: $isDropTarget,
            perform: handleDrop
        )
        .alert(item: $model.alert) { alert in
            if alert.showsLoginAction {
                Alert(
                    title: Text(alert.title),
                    message: Text(alert.message),
                    primaryButton: .default(Text("打开登录浏览器")) {
                        model.openLoginBrowser()
                    },
                    secondaryButton: .cancel(Text("好"))
                )
            } else {
                Alert(
                    title: Text(alert.title),
                    message: Text(alert.message),
                    dismissButton: .default(Text("好"))
                )
            }
        }
        .sheet(isPresented: $showToolchainSheet) {
            ToolchainOnboardingView(
                hasSeenOnboarding: $hasSeenToolchainOnboarding
            )
            .environmentObject(model)
        }
        .onAppear {
            if !model.toolchainReady && !hasSeenToolchainOnboarding {
                showToolchainSheet = true
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text("Downlink")
                    .font(.title2.weight(.semibold))
                Text("macOS 视频下载器 · \(AppInfo.version) Beta")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if model.activeJobCount > 0 {
                Label("\(model.activeJobCount) 个任务进行中", systemImage: "arrow.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                model.openLoginBrowser()
            } label: {
                Label("网站登录", systemImage: "person.crop.circle.badge.checkmark")
            }
            .buttonStyle(.bordered)
            .help("打开 Downlink 内置登录浏览器")

            Button {
                model.chooseDownloadDirectory()
            } label: {
                Label("下载目录", systemImage: "folder")
            }
            .buttonStyle(.bordered)

            Button {
                showToolchainSheet = true
            } label: {
                Label("环境", systemImage: "wrench.and.screwdriver")
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var toolchainBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: model.hasYtDlp
                  ? "exclamationmark.triangle.fill"
                  : "xmark.octagon.fill")
                .foregroundStyle(model.hasYtDlp ? Color.orange : Color.red)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.hasYtDlp ? "还差 ffmpeg" : "还没有安装下载工具")
                    .font(.subheadline.weight(.semibold))
                Text(model.hasYtDlp
                     ? "4K 合并和 MP3/M4A 提取需要 ffmpeg。"
                     : "Downlink 依赖 yt-dlp 与 ffmpeg 解析和下载视频。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("查看安装方法") {
                showToolchainSheet = true
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(
            (model.hasYtDlp ? Color.orange : Color.red).opacity(0.08)
        )
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("视频链接", systemImage: "link")
                    .font(.headline)
                Spacer()
                Text("支持 yt-dlp 可解析的站点")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                TextField(
                    "粘贴视频链接，或直接粘贴分享文案",
                    text: $model.urlString
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    model.resolve()
                }

                Button {
                    model.pasteAndResolve()
                } label: {
                    Label("粘贴", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)

                Button {
                    model.resolve()
                } label: {
                    if model.isResolving {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 54)
                    } else {
                        Text("解析")
                            .frame(width: 54)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isResolving || !model.hasYtDlp)
            }

            if isDropTarget {
                Label("松手后自动解析链接", systemImage: "arrow.down.doc")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
            }

            if let resolveStage = model.resolveStage {
                Label(resolveStage, systemImage: "safari")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .cardSurface()
    }

    private func mediaCard(_ info: MediaInfo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                mediaThumbnail(info)

                VStack(alignment: .leading, spacing: 8) {
                    Text(info.title)
                        .font(.headline)
                        .lineLimit(2)

                    HStack(spacing: 12) {
                        if let uploader = info.uploader, !uploader.isEmpty {
                            Label(uploader, systemImage: "person")
                        }
                        if !info.durationText.isEmpty {
                            Label(info.durationText, systemImage: "clock")
                        }
                        if let siteName = info.siteName, !siteName.isEmpty {
                            Text(siteName)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(Color.secondary.opacity(0.12))
                                )
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if !info.availableHeights.isEmpty {
                        Text(
                            "可用清晰度："
                                + info.availableHeights.map { "\($0)p" }.joined(separator: " · ")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                }

                Spacer()
            }

            Divider()

            HStack(spacing: 16) {
                Picker("清晰度", selection: $model.selectedQuality) {
                    ForEach(DownloadQuality.allCases) { quality in
                        Text(quality.title).tag(quality)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 190)

                HStack(spacing: 6) {
                    Image(systemName: "folder")
                    Text(model.downloadDirectory.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 280, alignment: .leading)
                    Button("更改") {
                        model.chooseDownloadDirectory()
                    }
                    .buttonStyle(.link)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                Button {
                    model.enqueueDownload()
                } label: {
                    Label("加入下载队列", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.toolchainReady)
                .help(model.toolchainReady ? "加入下载队列" : "请先安装 yt-dlp 和 ffmpeg")
            }
        }
        .padding(16)
        .cardSurface()
    }

    private func mediaThumbnail(_ info: MediaInfo) -> some View {
        Group {
            if let thumbnailURL = info.thumbnailURL {
                AsyncImage(url: thumbnailURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        thumbnailPlaceholder
                    case .empty:
                        ZStack {
                            Color.secondary.opacity(0.08)
                            ProgressView()
                                .controlSize(.small)
                        }
                    @unknown default:
                        thumbnailPlaceholder
                    }
                }
            } else {
                thumbnailPlaceholder
            }
        }
        .frame(width: 176, height: 99)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.08))
        )
    }

    private var thumbnailPlaceholder: some View {
        ZStack {
            Color.secondary.opacity(0.08)
            Image(systemName: "play.rectangle")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
        }
    }

    private var queueCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Label("下载队列", systemImage: "list.bullet")
                    .font(.headline)

                Text("\(model.jobs.count)")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(Color.secondary.opacity(0.12))
                    )

                Spacer()

                if model.jobs.contains(where: { $0.state == .completed }) {
                    Button("清空已完成") {
                        model.clearCompleted()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            .padding(16)

            Divider()

            if model.jobs.isEmpty {
                emptyQueue
            } else {
                VStack(spacing: 0) {
                    ForEach(model.jobs) { job in
                        DownloadRow(job: job)
                            .environmentObject(model)

                        if job.id != model.jobs.last?.id {
                            Divider()
                                .padding(.leading, 52)
                        }
                    }
                }
            }
        }
        .cardSurface()
    }

    private var emptyQueue: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("还没有下载任务")
                .font(.headline)
            Text("粘贴链接、解析后加入队列")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 150)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }

        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            provider.loadItem(
                forTypeIdentifier: UTType.url.identifier,
                options: nil
            ) { item, _ in
                let url: URL?
                if let item = item as? URL {
                    url = item
                } else if let item = item as? NSURL {
                    url = item as URL
                } else if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = nil
                }

                guard let url else { return }
                Task { @MainActor in
                    model.urlString = url.absoluteString
                    model.resolve()
                }
            }
            return true
        }

        if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            provider.loadItem(
                forTypeIdentifier: UTType.plainText.identifier,
                options: nil
            ) { item, _ in
                guard let text = item as? String, !text.isEmpty else { return }
                Task { @MainActor in
                    model.urlString = text
                    model.resolve()
                }
            }
            return true
        }

        return false
    }
}

private struct CardSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.08))
            )
    }
}

private extension View {
    func cardSurface() -> some View {
        modifier(CardSurface())
    }
}
