import SwiftUI

struct LoginWebsiteDataView: View {
    @ObservedObject var session: LoginSessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var selection = Set<String>()
    @State private var isWorking = false
    @State private var showingClearConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("网站数据")
                        .font(.title3.weight(.semibold))
                    Text("这些数据只属于 Downlink 内置登录浏览器。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if session.isLoadingWebsites {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            HStack(spacing: 0) {
                Text("服务器")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "cookie.fill")
                    .frame(width: 56)
                    .help("Cookies")
                Image(systemName: "externaldrive.fill")
                    .frame(width: 56)
                    .help("本地存储 / IndexedDB")
                Image(systemName: "archivebox.fill")
                    .frame(width: 56)
                    .help("缓存")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)

            Divider()

            List(selection: $selection) {
                ForEach(session.websites) { site in
                    HStack(spacing: 0) {
                        Text(site.name)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        statusDot(site.hasCookies, help: "Cookies")
                            .frame(width: 56)
                        statusDot(site.hasStorage, help: "本地存储 / IndexedDB")
                            .frame(width: 56)
                        statusDot(site.hasCache, help: "缓存")
                            .frame(width: 56)
                    }
                    .tag(site.id)
                    .padding(.vertical, 2)
                }
            }
            .listStyle(.inset)
            .overlay {
                if session.websites.isEmpty && !session.isLoadingWebsites {
                    VStack(spacing: 8) {
                        Image(systemName: "globe")
                            .font(.system(size: 30))
                            .foregroundStyle(.secondary)
                        Text("没有网站数据")
                            .font(.headline)
                        Text("打开登录浏览器访问站点后，这里会显示数据。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 8) {
                Button("刷新") {
                    Task { await session.refreshWebsites() }
                }
                .disabled(isWorking)

                Button("移除所选", role: .destructive) {
                    Task {
                        isWorking = true
                        await session.removeWebsites(Array(selection))
                        selection.removeAll()
                        isWorking = false
                    }
                }
                .disabled(selection.isEmpty || isWorking)

                Button("清除全部", role: .destructive) {
                    showingClearConfirmation = true
                }
                .disabled(session.websites.isEmpty || isWorking)

                Spacer()

                Button("完成") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 720, height: 520)
        .task {
            await session.refreshWebsites()
        }
        .alert("清除全部网站数据？", isPresented: $showingClearConfirmation) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                Task {
                    isWorking = true
                    await session.clearAllWebsiteData()
                    selection.removeAll()
                    isWorking = false
                }
            }
        } message: {
            Text("这会退出 Downlink 内置登录浏览器中的所有网站，但不会影响 Safari 或 Chrome。")
        }
    }

    private func statusDot(_ enabled: Bool, help: String) -> some View {
        Circle()
            .fill(enabled ? Color.green : Color.red.opacity(0.55))
            .frame(width: 12, height: 12)
            .help(enabled ? "\(help)：有" : "\(help)：无")
    }
}
