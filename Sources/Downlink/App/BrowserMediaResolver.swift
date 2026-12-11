import AppKit
import DownlinkCore
import WebKit

struct BrowserMediaResult: Sendable {
    let pageURL: URL
    let title: String
    let directURL: URL
    let audioURL: URL?
    let posterURL: URL?
    let width: Int?
    let height: Int?
    let duration: Double?
    let bodyText: String
}

enum BrowserMediaResolverError: LocalizedError, Sendable {
    case alreadyRunning
    case noMedia
    case pageUnavailable(String)
    case timedOut
    case navigationFailed(String)

    var errorDescription: String? {
        switch self {
        case .alreadyRunning:
            return "内置浏览器正在处理另一个页面，请稍后重试。"
        case .noMedia:
            return "内置浏览器没有从页面中找到可下载的视频。请先确认视频能在登录浏览器中播放；DRM、加密流和动态签名内容无法通过此方式保存。"
        case .pageUnavailable(let message):
            return message
        case .timedOut:
            return "内置浏览器解析超时。请确认已在登录浏览器中登录并能播放该视频，然后重试。"
        case .navigationFailed(let message):
            return "内置浏览器打开页面失败：\(message)"
        }
    }
}

@MainActor
final class BrowserMediaResolver: NSObject, WKNavigationDelegate, WKUIDelegate {
    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
    private static let maximumWait: TimeInterval = 30
    private static let muteMediaScript = WKUserScript(
        source: #"""
        (() => {
          const mute = (root) => {
            const scope = root && root.querySelectorAll ? root : document;
            for (const element of scope.querySelectorAll("video, audio")) {
              element.muted = true;
              element.volume = 0;
            }
          };
          const muteEvent = (event) => {
            const element = event.target;
            if (element && "muted" in element) {
              element.muted = true;
              element.volume = 0;
            }
          };
          document.addEventListener("play", muteEvent, true);
          document.addEventListener("playing", muteEvent, true);
          document.addEventListener("volumechange", muteEvent, true);
          const start = () => {
            mute(document);
            let scheduled = false;
            new MutationObserver(() => {
              if (scheduled) return;
              scheduled = true;
              setTimeout(() => {
                scheduled = false;
                mute(document);
              }, 50);
            }).observe(document.documentElement, { childList: true, subtree: true });
          };
          if (document.readyState === "loading") {
            document.addEventListener("DOMContentLoaded", start, { once: true });
          } else {
            start();
          }
        })();
        """#,
        injectionTime: .atDocumentStart,
        forMainFrameOnly: true
    )

    private static let structuredMediaScript = WKUserScript(
        source: #"""
        (() => {
          if (!/(?:^|\.)douyin\.com$/i.test(location.hostname)) return;
          if (window.__downlinkStructuredMediaInstalled) return;
          window.__downlinkStructuredMediaInstalled = true;

          const normalizeURL = (value) => {
            if (typeof value !== "string" || !value) return null;
            try {
              const url = new URL(value, location.href);
              return ["http:", "https:"].includes(url.protocol) ? url.href : null;
            } catch (_) {
              return null;
            }
          };
          const urlsFrom = (address) => {
            if (!address) return [];
            const list = address.url_list;
            const raw = Array.isArray(list)
              ? list
              : list && typeof list === "object"
                ? [list.main_url, list.backup_url, list.fallback_url]
                : [address.main_url, address.backup_url, address.fallback_url];
            return [...new Set(raw.map(normalizeURL).filter(Boolean))];
          };
          const number = (value) => {
            const parsed = Number(value);
            return Number.isFinite(parsed) ? parsed : 0;
          };
          const parseDetail = (body) => {
            let payload;
            try {
              payload = JSON.parse(body);
            } catch (_) {
              return;
            }
            const detail = payload && payload.aweme_detail;
            const video = detail && detail.video;
            if (!detail || !video) return;

            const variants = [];
            const seen = new Set();
            const addVariant = (address, meta = {}) => {
              const urls = urlsFrom(address);
              if (!urls.length) return;
              const format = String(meta.format || "").toLowerCase();
              const variant = {
                url: urls[0],
                width: number(address && address.width) || number(meta.width),
                height: number(address && address.height) || number(meta.height),
                bitrate: number(meta.bit_rate) || number(address && address.bit_rate),
                muxed: meta.muxed === true || format === "mp4"
              };
              if (seen.has(variant.url)) return;
              seen.add(variant.url);
              variants.push(variant);
            };

            for (const entry of video.bit_rate || []) {
              addVariant(entry && entry.play_addr, entry || {});
            }
            addVariant(video.play_addr, { muxed: true });
            addVariant(video.play_addr_h264, { muxed: true });
            addVariant(video.play_addr_265, { muxed: true });

            const audioCandidates = [];
            for (const entry of video.bit_rate_audio || []) {
              const meta = entry && entry.audio_meta;
              for (const url of urlsFrom(meta)) {
                if (!audioCandidates.includes(url)) audioCandidates.push(url);
              }
            }
            for (const url of urlsFrom(video.audio)) {
              if (!audioCandidates.includes(url)) audioCandidates.push(url);
            }

            window.__downlinkStructuredMedia = {
              title: String(detail.desc || ""),
              durationMs: number(video.duration),
              width: number(video.width),
              height: number(video.height),
              variants,
              audioCandidates
            };
          };

          const originalFetch = window.fetch;
          if (typeof originalFetch === "function") {
            window.fetch = function (...args) {
              return originalFetch.apply(this, args).then((response) => {
                try {
                  const url = response.url
                    || (args[0] && args[0].url)
                    || String(args[0] || "");
                  if (url.includes("/aweme/v1/web/aweme/detail/")) {
                    response.clone().text().then(parseDetail).catch(() => {});
                  }
                } catch (_) {}
                return response;
              });
            };
          }

          const originalOpen = XMLHttpRequest.prototype.open;
          const originalSend = XMLHttpRequest.prototype.send;
          XMLHttpRequest.prototype.open = function (method, url, ...rest) {
            this.__downlinkURL = String(url || "");
            return originalOpen.call(this, method, url, ...rest);
          };
          XMLHttpRequest.prototype.send = function (...args) {
            this.addEventListener("load", function () {
              try {
                if (!(this.__downlinkURL || this.responseURL || "")
                    .includes("/aweme/v1/web/aweme/detail/")) {
                  return;
                }
                const body = this.responseType === "json"
                  ? JSON.stringify(this.response)
                  : this.responseText;
                if (body) parseDetail(body);
              } catch (_) {}
            });
            return originalSend.apply(this, args);
          };
        })();
        """#,
        injectionTime: .atDocumentStart,
        forMainFrameOnly: false
    )

    private var webView: WKWebView?
    private var window: NSWindow?
    private var continuation: CheckedContinuation<BrowserMediaResult, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var extractionTask: Task<Void, Never>?
    private var deadline = Date()
    private var startedAt = Date()
    private var lastPageTitle = ""
    private var lastBodyText = ""
    private var deferredResult: BrowserMediaResult?

    func resolve(_ pageURL: URL) async throws -> BrowserMediaResult {
        guard continuation == nil else {
            throw BrowserMediaResolverError.alreadyRunning
        }

        deadline = Date().addingTimeInterval(Self.maximumWait)
        startedAt = Date()
        deferredResult = nil
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            start(pageURL)

            timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(
                    nanoseconds: UInt64((Self.maximumWait + 1) * 1_000_000_000)
                )
                guard !Task.isCancelled else { return }
                self?.finish(.failure(BrowserMediaResolverError.timedOut))
            }
        }
    }

    static func makeMediaInfo(
        from result: BrowserMediaResult,
        originalURL: URL
    ) -> MediaInfo {
        let rawTitle = result.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = Self.isUsefulTitle(rawTitle)
            ? rawTitle
            : Self.fallbackTitle(for: result.pageURL)
        let host = result.pageURL.host ?? originalURL.host ?? ""
        let format = MediaFormat(
            id: "browser-direct",
            ext: "mp4",
            width: result.width,
            height: result.height,
            fps: nil,
            videoCodec: "h264",
            audioCodec: "aac",
            fileSize: nil,
            note: "内置浏览器直链"
        )

        return MediaInfo(
            id: result.pageURL.lastPathComponent.isEmpty
                ? originalURL.absoluteString
                : result.pageURL.lastPathComponent,
            title: title,
            uploader: nil,
            duration: result.duration,
            thumbnailURL: result.posterURL,
            webpageURL: result.pageURL,
            siteName: host.isEmpty ? "内置浏览器" : "\(host) · 内置浏览器",
            formats: [format],
            directMedia: DirectMediaSource(
                url: result.directURL,
                audioURL: result.audioURL,
                referer: result.pageURL,
                userAgent: userAgent,
                duration: result.duration
            )
        )
    }

    private func start(_ pageURL: URL) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.addUserScript(Self.muteMediaScript)
        configuration.userContentController.addUserScript(Self.structuredMediaScript)

        let webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 430, height: 900),
            configuration: configuration
        )
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.customUserAgent = Self.userAgent
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsMagnification = false

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 2, height: 2),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.alphaValue = 1
        window.level = .floating
        window.isMovable = false
        window.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .fullScreenAuxiliary
        ]
        if let screen = NSScreen.main {
            let visibleFrame = screen.visibleFrame
            window.setFrameOrigin(
                NSPoint(x: visibleFrame.maxX - 2, y: visibleFrame.minY)
            )
        }
        window.orderFrontRegardless()

        self.webView = webView
        self.window = window
        webView.load(URLRequest(url: pageURL))
        scheduleExtraction(attempt: 1, delay: 2.5)
    }

    func webView(
        _ webView: WKWebView,
        didCommit navigation: WKNavigation?
    ) {
        scheduleExtraction(attempt: 1, delay: 1.5)
    }

    func webView(
        _ webView: WKWebView,
        didFinish navigation: WKNavigation?
    ) {
        scheduleExtraction(attempt: 1, delay: 0.8)
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation?,
        withError error: Error
    ) {
        finish(
            .failure(
                BrowserMediaResolverError.navigationFailed(error.localizedDescription)
            )
        )
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation?,
        withError error: Error
    ) {
        finish(
            .failure(
                BrowserMediaResolverError.navigationFailed(error.localizedDescription)
            )
        )
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        decisionHandler(
            ["http", "https", "about", "data", "blob"].contains(scheme)
                ? .allow
                : .cancel
        )
    }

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

    private func scheduleExtraction(attempt: Int, delay: TimeInterval) {
        extractionTask?.cancel()
        extractionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(max(delay, 0) * 1_000_000_000)
            )
            guard !Task.isCancelled else { return }
            self?.extract(attempt: attempt)
        }
    }

    private func extract(attempt: Int) {
        guard let webView, continuation != nil else { return }
        let script = #"""
        (() => {
          const normalizeURL = (value) => {
            if (typeof value !== "string" || !value) return null;
            try {
              const url = new URL(value, location.href);
              return ["http:", "https:"].includes(url.protocol) ? url.href : null;
            } catch (_) {
              return null;
            }
          };
          const isBlocked = (value) =>
            /(?:douyin_pc_client|favicon|\.(?:jpe?g|png|webp|gif|css|js|ts|m4s)(?:[?#]|$))/i
              .test(value);
          const isMedia = (value) =>
            /(?:video\/tos|douyinvod|bytecdn|\.(?:mp4|webm|mov|m3u8|mpd)(?:[?#]|$))/i
              .test(value);
          const isAudioMedia = (value) =>
            /(?:media-audio|audio-und|audio_mp4|mime_type=audio|\.m4a(?:[?#]|$)|\.mp3(?:[?#]|$))/i
              .test(value);
          const metaContent = (selector) =>
            (document.querySelector(selector)?.content || "").trim();
          const firstText = (selector) =>
            [...document.querySelectorAll(selector)]
              .map((element) => (element.innerText || "").trim())
              .find((value) => value.length > 0) || "";
          const primaryCandidates = [];
          const fallbackCandidates = [];
          const add = (value, trusted = false) => {
            const url = normalizeURL(value);
            const candidates = trusted ? primaryCandidates : fallbackCandidates;
            if (url && !isBlocked(url) && (trusted || isMedia(url)) &&
                !candidates.includes(url)) {
              candidates.push(url);
            }
          };

          const videos = [...document.querySelectorAll("video")];
          const primary = videos.find((video) => video.readyState > 0) || videos[0] || null;
          for (const video of videos) {
            try {
              if (!video.muted) video.muted = true;
              video.autoplay = true;
              video.setAttribute("autoplay", "");
              video.setAttribute("playsinline", "");
              if (video.readyState === 0) video.load();
              const playResult = video.play();
              if (playResult && playResult.catch) playResult.catch(() => {});
            } catch (_) {}
            add(video.currentSrc, true);
            add(video.src, true);
            for (const source of video.querySelectorAll("source")) {
              add(source.src, true);
            }
          }
          if (primary && primary.paused) {
            const playControl = document.querySelector(
              '[data-e2e="video-play"], .xgplayer-play, .xgplayer-start, ' +
              '[class*="play-btn"], [aria-label*="播放"]'
            );
            if (playControl) {
              try { playControl.click(); } catch (_) {}
            }
          }

          for (const source of document.querySelectorAll("source")) {
            add(source.src, true);
          }

          for (const entry of performance.getEntriesByType("resource")) {
            add(entry.name);
          }

          const html = document.documentElement ? document.documentElement.innerHTML : "";
          const escapedPattern = /https?:(?:\\?\/\\?\/)[^"'\\\s<>]+/g;
          for (const match of html.matchAll(escapedPattern)) {
            const value = match[0]
              .replace(/\\u002F/g, "/")
              .replace(/\\\//g, "/")
              .replace(/&amp;/g, "&");
            add(value);
            if (fallbackCandidates.length >= 24) break;
          }

          const structured = window.__downlinkStructuredMedia || null;
          return JSON.stringify({
            href: location.href,
            title: [
              document.title,
              metaContent('meta[property="og:title"]'),
              metaContent('meta[name="twitter:title"]'),
              firstText("h1")
            ].map((value) => (value || "").trim()).find((value) =>
              value && !/^(?:抖音|douyin|抖音\\s*-\\s*记录美好生活|www\\.douyin\\.com|视频|video)$/i.test(value)
            ) || "",
            bodyText: (document.body ? document.body.innerText : "").slice(0, 600),
            duration: primary && Number.isFinite(primary.duration) ? primary.duration : null,
            width: primary && primary.videoWidth > 0 ? primary.videoWidth : null,
            height: primary && primary.videoHeight > 0 ? primary.videoHeight : null,
            poster: primary ? (primary.poster || "") : "",
            primaryCandidates: primaryCandidates.slice(0, 8),
            audioCandidates: [...primaryCandidates, ...fallbackCandidates]
              .filter(isAudioMedia)
              .slice(0, 8),
            candidates: fallbackCandidates.slice(0, 24),
            structured
          });
        })()
        """#

        webView.evaluateJavaScript(script) { [weak self] value, error in
            guard let self, self.continuation != nil else { return }
            guard error == nil,
                  let text = value as? String,
                  let data = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data)
                    as? [String: Any] else {
                self.retryExtraction(attempt: attempt)
                return
            }

            self.lastPageTitle = object["title"] as? String ?? ""
            self.lastBodyText = object["bodyText"] as? String ?? ""

            let structured = object["structured"] as? [String: Any]
            let structuredVariants = Self.structuredVariants(
                from: structured?["variants"]
            )
            let structuredAudioCandidates = (structured?["audioCandidates"] as? [String] ?? [])
                .compactMap(URL.init(string:))
                .filter(Self.isUsableMediaURL)
            if !Self.isUsefulTitle(self.lastPageTitle),
               let structuredTitle = structured?["title"] as? String,
               Self.isUsefulTitle(structuredTitle) {
                self.lastPageTitle = structuredTitle
            }

            let primaryCandidates = (object["primaryCandidates"] as? [String] ?? [])
                .compactMap(URL.init(string:))
                .filter(Self.isUsableMediaURL)
            let fallbackCandidates = (object["candidates"] as? [String] ?? [])
                .compactMap(URL.init(string:))
                .filter(Self.isUsableMediaURL)
            let audioCandidates = (object["audioCandidates"] as? [String] ?? [])
                .compactMap(URL.init(string:))
                .filter(Self.isUsableMediaURL)
            let allCandidates = primaryCandidates + fallbackCandidates
            let videoCandidates = allCandidates.filter { !Self.isAudioOnlyURL($0) }
            let bestStructuredVariant = StructuredMediaSelector.bestVideo(
                from: structuredVariants
            )
            guard let directURL = bestStructuredVariant?.url
                    ?? Self.chooseCandidate(videoCandidates)
                    ?? Self.chooseCandidate(allCandidates) else {
                if self.lastBodyText.contains("视频不存在") ||
                    self.lastBodyText.contains("视频数据加载中") {
                    self.retryExtraction(attempt: attempt)
                    return
                }
                self.retryExtraction(attempt: attempt)
                return
            }

            let pageText = object["href"] as? String
                ?? self.webView?.url?.absoluteString
                ?? ""
            let pageURL = URL(string: pageText)
                ?? URL(string: "about:blank")!
            let posterURL = (object["poster"] as? String)
                .flatMap(URL.init(string:))
                .flatMap { Self.isUsableImageURL($0) ? $0 : nil }
            let domDuration = (object["duration"] as? NSNumber)?.doubleValue
            let structuredDurationMs = (structured?["durationMs"] as? NSNumber)?
                .doubleValue
            let structuredDuration = structuredDurationMs.flatMap {
                $0 > 0 ? $0 / 1_000 : nil
            }
            let duration = domDuration ?? structuredDuration
            let width = bestStructuredVariant?.width
                ?? (object["width"] as? NSNumber)?.intValue
            let height = bestStructuredVariant?.height
                ?? (object["height"] as? NSNumber)?.intValue
            let audioURL = bestStructuredVariant.flatMap {
                StructuredMediaSelector.companionAudioURL(
                    for: $0,
                    candidates: structuredAudioCandidates.isEmpty
                        ? audioCandidates
                        : structuredAudioCandidates
                )
            }

            let result = BrowserMediaResult(
                pageURL: pageURL,
                title: self.lastPageTitle,
                directURL: directURL,
                audioURL: audioURL,
                posterURL: posterURL,
                width: width,
                height: height,
                duration: duration,
                bodyText: self.lastBodyText
            )

            if !Self.isUsefulTitle(result.title),
               attempt < 4,
               Date().timeIntervalSince(self.startedAt) < 7 {
                self.deferredResult = result
                self.retryExtraction(attempt: attempt)
                return
            }

            self.finish(.success(result))
        }
    }

    private func retryExtraction(attempt: Int) {
        guard continuation != nil else { return }
        if let deferredResult, Date().timeIntervalSince(startedAt) >= 7 {
            finish(.success(deferredResult))
            return
        }
        if lastBodyText.contains("视频不存在"), attempt >= 2 {
            finish(
                .failure(
                    BrowserMediaResolverError.pageUnavailable(
                        "这个视频不存在、已删除，或当前账号没有访问权限。"
                    )
                )
            )
            return
        }
        guard Date() < deadline else {
            finish(.failure(BrowserMediaResolverError.noMedia))
            return
        }
        scheduleExtraction(attempt: attempt + 1, delay: 1.5)
    }

    private func finish(_ result: Result<BrowserMediaResult, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        deferredResult = nil
        timeoutTask?.cancel()
        extractionTask?.cancel()
        timeoutTask = nil
        extractionTask = nil

        let webViewToClose = webView
        let windowToClose = window
        webView = nil
        window = nil
        webViewToClose?.stopLoading()
        webViewToClose?.navigationDelegate = nil
        DispatchQueue.main.async {
            windowToClose?.orderOut(nil)
            windowToClose?.close()
        }
        continuation.resume(with: result)
    }

    private static func chooseCandidate(_ urls: [URL]) -> URL? {
        StructuredMediaSelector.bestCandidate(from: urls)
    }

    private static func structuredVariants(from value: Any?) -> [StructuredMediaVariant] {
        guard let entries = value as? [[String: Any]] else { return [] }
        return StructuredMediaSelector.ordered(entries.compactMap { entry -> StructuredMediaVariant? in
            guard let urlText = entry["url"] as? String,
                  let url = URL(string: urlText),
                  isUsableMediaURL(url) else {
                return nil
            }
            return StructuredMediaVariant(
                url: url,
                width: (entry["width"] as? NSNumber)?.intValue,
                height: (entry["height"] as? NSNumber)?.intValue,
                bitrate: (entry["bitrate"] as? NSNumber)?.intValue ?? 0,
                muxed: entry["muxed"] as? Bool == true
            )
        })
    }

    private static func isUsableMediaURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else {
            return false
        }
        let value = url.absoluteString.lowercased()
        let fileExtension = Self.pathExtension(of: value)
        return !value.contains("douyin_pc_client")
            && !value.contains("favicon")
            && !["m4s", "ts"].contains(fileExtension)
    }

    private static func isAudioOnlyURL(_ url: URL) -> Bool {
        let value = url.absoluteString.lowercased()
        return value.contains("media-audio")
            || value.contains("audio-und")
            || value.contains("audio_mp4")
            || value.contains("mime_type=audio")
            || value.contains(".m4a")
            || value.contains(".mp3")
    }

    private static func isUsableImageURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else {
            return false
        }
        return true
    }

    private static func isUsefulTitle(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let normalized = trimmed.lowercased()
        let generic = [
            "抖音",
            "douyin",
            "抖音-记录美好生活",
            "抖音 - 记录美好生活",
            "www.douyin.com",
            "视频",
            "video"
        ]
        return !generic.contains(normalized)
    }

    private static func fallbackTitle(for pageURL: URL) -> String {
        let identifier = pageURL.lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !identifier.isEmpty,
           identifier != "/",
           !identifier.contains(".") {
            return "视频 \(identifier)"
        }
        return "未命名视频"
    }

    private static func pathExtension(of value: String) -> String {
        guard let components = URLComponents(string: value) else { return "" }
        return (components.path as NSString).pathExtension.lowercased()
    }
}
