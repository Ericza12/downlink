import AppKit
import Foundation
import WebKit

private let pageURL = URL(string: ProcessInfo.processInfo.environment["DOUYIN_URL"]
    ?? "https://www.douyin.com/video/7716635980670081274")!
private let cookieFile = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Downlink/login-cookies.txt")
private let outputURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DOUYIN_OUT"]
    ?? "/tmp/douyin-probe-output.json")

private let captureScript = #"""
(() => {
  if (window.__downlinkProbeInstalled) return;
  window.__downlinkProbeInstalled = true;
  window.__downlinkProbe = [];
  const interesting = (value) =>
    typeof value === "string" &&
    /(?:aweme|douyin|video|play|media|image)/i.test(value);
  const record = (entry) => {
    if (window.__downlinkProbe.length >= 300) return;
    window.__downlinkProbe.push(entry);
  };
  const remember = (url, body) => {
    if (!interesting(url) || typeof body !== "string") return;
    if (!/(?:aweme|video|play|media)/i.test(body)) return;
    record({ url: String(url), body: body.slice(0, 2_000_000) });
  };

  const originalFetch = window.fetch;
  if (typeof originalFetch === "function") {
    window.fetch = function (...args) {
      return originalFetch.apply(this, args).then((response) => {
        try {
          const url = response.url || (args[0] && args[0].url) || String(args[0] || "");
          response.clone().text().then((body) => remember(url, body)).catch(() => {});
        } catch (_) {}
        return response;
      });
    };
  }

  const originalOpen = XMLHttpRequest.prototype.open;
  const originalSend = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (method, url, ...rest) {
    this.__downlinkProbeURL = String(url || "");
    return originalOpen.call(this, method, url, ...rest);
  };
  XMLHttpRequest.prototype.send = function (...args) {
    this.addEventListener("load", function () {
      try {
        const body = this.responseType === "json"
          ? JSON.stringify(this.response)
          : this.responseText;
        remember(this.__downlinkProbeURL || this.responseURL || "", body || "");
      } catch (_) {}
    });
    return originalSend.apply(this, args);
  };
})();
"""#

private final class Probe: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    let window: NSWindow

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: captureScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )

        webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 1440, height: 1000),
            configuration: configuration
        )
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 1000),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        super.init()
        webView.navigationDelegate = self
        webView.customUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
            + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.orderBack(nil)
    }

    func start() {
        loadCookies {
            DispatchQueue.main.async {
                self.webView.load(URLRequest(url: pageURL))
                DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
                    self.snapshot(label: "8s", exit: false)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 22) {
                    self.snapshot(label: "22s", exit: true)
                }
            }
        }
    }

    private func loadCookies(completion: @escaping () -> Void) {
        guard let text = try? String(contentsOf: cookieFile, encoding: .utf8) else {
            completion()
            return
        }
        let cookies = text.split(whereSeparator: \.isNewline).compactMap { line -> HTTPCookie? in
            var value = String(line)
            guard !value.isEmpty else { return nil }
            if value.hasPrefix("#HttpOnly_") {
                value.removeFirst("#HttpOnly_".count)
            } else if value.hasPrefix("#") {
                return nil
            }
            let fields = value.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 7 else { return nil }
            let expiry = TimeInterval(fields[4]) ?? 0
            return HTTPCookie(properties: [
                .domain: String(fields[0]),
                .path: String(fields[2]),
                .secure: String(fields[3]),
                .expires: Date(timeIntervalSince1970: expiry),
                .name: String(fields[5]),
                .value: String(fields[6])
            ])
        }
        let group = DispatchGroup()
        let store = WKWebsiteDataStore.default().httpCookieStore
        for cookie in cookies {
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main, execute: completion)
    }

    private func snapshot(label: String, exit: Bool) {
        let script = #"""
        (() => {
          const keys = Object.keys(window)
            .filter((key) => /render|route|data|aweme|video|play/i.test(key))
            .slice(0, 100);
          return JSON.stringify({
            href: location.href,
            title: document.title,
            keys,
            resources: performance.getEntriesByType("resource")
              .map((entry) => entry.name)
              .filter((name) => /(?:aweme|video|play|douyin)/i.test(name))
              .slice(-300),
            captures: window.__downlinkProbe || []
          });
        })()
        """#
        webView.evaluateJavaScript(script) { value, error in
            if let error {
                FileHandle.standardError.write(Data("snapshot \(label): \(error)\n".utf8))
            }
            if let text = value as? String,
               let data = text.data(using: .utf8) {
                try? data.write(to: outputURL)
                print("snapshot \(label): \(data.count) bytes -> \(outputURL.path)")
            }
            if exit {
                NSApp.stop(nil)
                NSApp.postEvent(
                    NSEvent.otherEvent(
                        with: .applicationDefined,
                        location: .zero,
                        modifierFlags: [],
                        timestamp: 0,
                        windowNumber: 0,
                        context: nil,
                        subtype: 0,
                        data1: 0,
                        data2: 0
                    )!,
                    atStart: true
                )
            }
        }
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
private let probe = Probe()
probe.start()
application.run()
