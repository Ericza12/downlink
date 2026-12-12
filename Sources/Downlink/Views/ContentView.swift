import AppKit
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

            if !model.toolchainReady {
                toolchainBanner
            }

            sourceArea
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 14)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)

            ScrollView {
                queueSection
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
                    .frame(maxWidth: 900)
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
        .animation(.easeInOut(duration: 0.2), value: model.mediaInfo?.id)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text("Downlink")
                    .font(.title2.weight(.semibold))
                Text("macOS 视频下载器 · \(AppInfo.version) Beta")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            if model.activeJobCount > 0 {
                Label(
                    "\(model.activeJobCount) 个下载中",
                    systemImage: "arrow.down.circle.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Button {
                model.openLoginBrowser()
            } label: {
                Label("网站登录", systemImage: "person.crop.circle")
            }
            .buttonStyle(.bordered)
            .help("打开 Downlink 内置登录浏览器")

            Button {
                model.openSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("设置")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Divider()
        }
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

            Button("打开设置") {
                model.openSettings()
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.06))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private var sourceArea: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("下载视频")
                        .font(.headline)
                    Text("粘贴网页链接、直链或整段分享文案")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    TextField(
                        "https://… 或粘贴分享文案",
                        text: $model.urlString
                    )
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .onSubmit {
                        model.resolve()
                    }

                    Button {
                        model.pasteAndResolve()
                    } label: {
                        Text("粘贴")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button {
                        model.resolve()
                    } label: {
                        if model.isResolving {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("解析中")
                            }
                            .frame(minWidth: 58)
                        } else {
                            Text("解析")
                                .frame(minWidth: 58)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.isResolving || !model.hasYtDlp)
                }

                if isDropTarget {
                    Label("松手后自动解析链接", systemImage: "arrow.down.doc")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if let resolveStage = model.resolveStage {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text(resolveStage)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(14)

            if let info = model.mediaInfo {
                Divider()
                    .padding(.horizontal, 14)

                resolvedMedia(info)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .top)),
                            removal: .opacity
                        )
                    )
            }
        }
        .downlinkCard()
        .overlay(
            RoundedRectangle(
                cornerRadius: DownlinkUI.cardRadius,
                style: .continuous
            )
            .strokeBorder(
                Color.accentColor.opacity(isDropTarget ? 0.55 : 0),
                lineWidth: 1.5
            )
            .animation(.easeInOut(duration: 0.15), value: isDropTarget)
        )
    }

    private func resolvedMedia(_ info: MediaInfo) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                mediaThumbnail(info)

                VStack(alignment: .leading, spacing: 5) {
                    Text(info.title)
                        .font(.headline)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(metadataText(info))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if !info.availableHeights.isEmpty {
                        Text(
                            "可用清晰度："
                                + info.availableHeights
                                    .map { "\($0)p" }
                                    .joined(separator: " · ")
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)
            }

            HStack(spacing: 12) {
                Picker("清晰度", selection: $model.selectedQuality) {
                    ForEach(DownloadQuality.allCases) { quality in
                        Text(quality.title).tag(quality)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 190)

                Spacer()

                Button {
                    model.enqueueDownload()
                } label: {
                    Label("加入下载队列", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.toolchainReady)
                .help(model.toolchainReady ? "加入下载队列" : "请先在设置中安装 yt-dlp 和 ffmpeg")
            }
        }
        .padding(14)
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
        .frame(width: 124, height: 70)
        .clipShape(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var thumbnailPlaceholder: some View {
        ZStack {
            Color.secondary.opacity(0.08)
            Image(systemName: "play.rectangle")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(.secondary)
        }
    }

    private func metadataText(_ info: MediaInfo) -> String {
        var parts: [String] = []
        if let uploader = info.uploader, !uploader.isEmpty {
            parts.append(uploader)
        }
        if !info.durationText.isEmpty {
            parts.append(info.durationText)
        }
        if let siteName = info.siteName, !siteName.isEmpty {
            parts.append(siteName)
        }
        return parts.joined(separator: "  ·  ")
    }

    private var queueSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("下载队列")
                    .font(.headline)

                Text("\(model.jobs.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer()

                if downloadingCount > 0 {
                    Text("\(downloadingCount) 个下载中")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if completedCount > 0 {
                    Button("清空已完成") {
                        model.clearCompleted()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                if model.jobs.isEmpty {
                    emptyQueue
                } else {
                    VStack(spacing: 0) {
                        ForEach(model.jobs) { job in
                            DownloadRow(job: job)
                                .environmentObject(model)

                            if job.id != model.jobs.last?.id {
                                Divider()
                                    .padding(.leading, 46)
                            }
                        }
                    }
                }
            }
            .downlinkCard()
        }
    }

    private var emptyQueue: some View {
        VStack(spacing: 7) {
            Image(systemName: "tray")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
            Text("还没有下载任务")
                .font(.headline)
            Text("粘贴链接后按 Return，或把链接拖到窗口中")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 160)
        .padding(.horizontal, 20)
    }

    private var downloadingCount: Int {
        model.jobs.filter { $0.state == .downloading }.count
    }

    private var completedCount: Int {
        model.jobs.filter { $0.state == .completed }.count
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
