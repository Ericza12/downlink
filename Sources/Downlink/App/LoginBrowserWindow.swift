import AppKit
import SwiftUI
import WebKit

@MainActor
final class LoginBrowserModel: NSObject, ObservableObject {
    @Published var addressText = ""
    @Published private(set) var pageTitle = ""
    @Published private(set) var isLoading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false

    let webView: WKWebView
    var onClose: (() -> Void)?

    private static let safariUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    init(startURL: URL) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.customUserAgent = Self.safariUserAgent
        load(startURL)
    }

    func load(_ url: URL) {
        addressText = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    func submitAddress() {
        let trimmed = addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else {
            addressText = webView.url?.absoluteString ?? trimmed
            return
        }
        load(url)
    }

    func goBack() {
        webView.goBack()
    }

    func goForward() {
        webView.goForward()
    }

    func reload() {
        webView.reload()
    }

    func goHome() {
        load(URL(string: "https://www.baidu.com/")!)
    }

    private func refreshNavigationState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        if let url = webView.url {
            addressText = url.absoluteString
        }
        pageTitle = webView.title ?? ""
    }
}

extension LoginBrowserModel: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        didStartProvisionalNavigation navigation: WKNavigation?
    ) {
        isLoading = true
        refreshNavigationState()
    }

    func webView(
        _ webView: WKWebView,
        didCommit navigation: WKNavigation?
    ) {
        refreshNavigationState()
    }

    func webView(
        _ webView: WKWebView,
        didFinish navigation: WKNavigation?
    ) {
        isLoading = false
        refreshNavigationState()

        // Keep the private cookie jar fresh even if the user closes the window
        // with the title-bar button instead of the save button.
        Task { @MainActor in
            try? await LoginSessionStore.shared.exportCookies()
        }
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation?,
        withError error: Error
    ) {
        isLoading = false
        refreshNavigationState()
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation?,
        withError error: Error
    ) {
        isLoading = false
        refreshNavigationState()
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if ["http", "https", "about", "data", "blob"].contains(scheme) {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }
}

extension LoginBrowserModel: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.targetFrame == nil,
           let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           ["http", "https"].contains(scheme) {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

struct LoginBrowserView: View {
    @ObservedObject var browser: LoginBrowserModel
    @ObservedObject var session: LoginSessionStore
    @State private var isFinishing = false
    @State private var errorMessage: String?
    @State private var showingSiteData = false

    private static let quickSites: [(name: String, url: String)] = [
        ("抖音", "https://www.douyin.com/"),
        ("小红书", "https://www.xiaohongshu.com/"),
        ("快手", "https://www.kuaishou.com/"),
        ("微博", "https://weibo.com/"),
        ("YouTube", "https://www.youtube.com/"),
        ("X", "https://x.com/"),
        ("TikTok", "https://www.tiktok.com/"),
        ("Instagram", "https://www.instagram.com/"),
        ("Facebook", "https://www.facebook.com/"),
        ("Vimeo", "https://vimeo.com/"),
        ("知乎", "https://www.zhihu.com/")
    ]

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            LoginWebView(webView: browser.webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(minWidth: 760, minHeight: 560)
        .sheet(isPresented: $showingSiteData) {
            LoginWebsiteDataView(session: session)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Button {
                browser.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!browser.canGoBack)
            .help("后退")

            Button {
                browser.goForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!browser.canGoForward)
            .help("前进")

            Button {
                browser.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("刷新")

            Button {
                browser.goHome()
            } label: {
                Image(systemName: "house")
            }
            .help("打开百度首页")

            Menu {
                ForEach(Self.quickSites, id: \.url) { site in
                    Button(site.name) {
                        if let url = URL(string: site.url) {
                            browser.load(url)
                        }
                    }
                }
            } label: {
                Label("快捷站点", systemImage: "bookmark")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("打开常用登录站点")

            TextField("输入登录页面地址", text: $browser.addressText)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    browser.submitAddress()
                }

            Button("转到") {
                browser.submitAddress()
            }

            if browser.isLoading {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Label(
                    session.hasSavedCookies
                        ? "已保存 \(session.cookieCount) 个登录 cookies"
                        : "登录完成后点击“完成并保存”",
                    systemImage: session.hasSavedCookies
                        ? "checkmark.shield.fill"
                        : "lock.shield"
                )
                .font(.callout)
                .foregroundStyle(session.hasSavedCookies ? Color.green : Color.secondary)

                if let lastExportedAt = session.lastExportedAt {
                    Text(lastExportedAt, style: .time)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("管理网站数据…") {
                    showingSiteData = true
                }
                .buttonStyle(.link)

                Button("清除登录数据") {
                    Task {
                        await session.clearAllWebsiteData()
                        browser.reload()
                    }
                }
                .buttonStyle(.link)

                Button {
                    finish()
                } label: {
                    if isFinishing {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 120)
                    } else {
                        Text("完成并保存")
                            .frame(width: 120)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isFinishing)
            }

            Text("这个窗口的 cookies 只保存在 Downlink 自己的网站数据里，不会读取或修改 Safari/Chrome 的登录状态。只登录你拥有账号并获授权访问的站点。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func finish() {
        guard !isFinishing else { return }
        isFinishing = true
        errorMessage = nil

        Task {
            do {
                let cookieFile = try await session.exportCookies()
                await session.refreshWebsites()
                guard cookieFile != nil else {
                    errorMessage = "还没有检测到可保存的 cookies。请先在网页中完成登录，再试一次。"
                    isFinishing = false
                    return
                }
                browser.onClose?()
            } catch {
                errorMessage = "保存登录状态失败：\(error.localizedDescription)"
                isFinishing = false
            }
        }
    }
}

private struct LoginWebView: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView {
        webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

@MainActor
final class LoginBrowserWindowController: NSWindowController, NSWindowDelegate {
    private let browser: LoginBrowserModel
    private let session: LoginSessionStore

    init(startURL: URL, session: LoginSessionStore) {
        browser = LoginBrowserModel(startURL: startURL)
        self.session = session

        let rootView = LoginBrowserView(browser: browser, session: session)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Downlink 登录浏览器"
        window.setContentSize(NSSize(width: 980, height: 720))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        browser.onClose = { [weak window] in
            window?.close()
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func load(_ url: URL) {
        browser.load(url)
    }

    func windowWillClose(_ notification: Notification) {
        Task { @MainActor in
            try? await session.exportCookies()
        }
    }
}
