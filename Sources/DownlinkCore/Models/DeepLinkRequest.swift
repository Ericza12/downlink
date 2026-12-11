import Foundation

public enum DeepLinkAction: String, Equatable, Sendable {
    case resolve
    case download
}

public struct DeepLinkRequest: Equatable, Sendable {
    public let targetURL: URL
    public let action: DeepLinkAction
    public let quality: DownloadQuality?

    public var shouldAutoDownload: Bool {
        action == .download
    }

    public init(url: URL) throws {
        guard url.scheme?.lowercased() == "downlink",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased() else {
            throw DeepLinkError.malformed
        }

        let items = components.queryItems ?? []
        let urlItems = items.filter { $0.name.caseInsensitiveCompare("url") == .orderedSame }
        let qualityItems = items.filter { $0.name.caseInsensitiveCompare("quality") == .orderedSame }
        let downloadItems = items.filter { $0.name.caseInsensitiveCompare("download") == .orderedSame }

        guard urlItems.count == 1,
              let rawTargetURL = urlItems[0].value,
              let targetURL = Self.normalizedWebURL(rawTargetURL) else {
            throw DeepLinkError.missingURL
        }
        guard qualityItems.count <= 1, downloadItems.count <= 1 else {
            throw DeepLinkError.duplicateParameter
        }

        guard host == DeepLinkAction.resolve.rawValue
                || host == DeepLinkAction.download.rawValue else {
            throw DeepLinkError.unknownAction
        }
        let isDownload = host == DeepLinkAction.download.rawValue
            || downloadItems.first?.value == "1"

        let quality: DownloadQuality?
        if let rawQuality = qualityItems.first?.value, !rawQuality.isEmpty {
            guard let parsed = DownloadQuality.allCases.first(where: {
                $0.rawValue.caseInsensitiveCompare(rawQuality) == .orderedSame
            }) else {
                throw DeepLinkError.invalidQuality(rawQuality)
            }
            quality = parsed
        } else {
            quality = nil
        }

        self.targetURL = targetURL
        self.action = isDownload ? .download : .resolve
        self.quality = quality
    }

    public static func makeURL(
        action: DeepLinkAction,
        targetURL: URL,
        quality: DownloadQuality? = nil
    ) -> URL? {
        var components = URLComponents()
        components.scheme = "downlink"
        components.host = action.rawValue
        components.queryItems = [URLQueryItem(name: "url", value: targetURL.absoluteString)]
        if let quality {
            components.queryItems?.append(URLQueryItem(name: "quality", value: quality.rawValue))
        }
        return components.url
    }

    private static func normalizedWebURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              let host = components.host,
              !host.isEmpty,
              ["http", "https"].contains(scheme),
              components.url != nil else {
            return nil
        }
        return components.url
    }
}

public struct DeepLinkRequestQueue: Sendable {
    public static let defaultCapacity = 32

    private var requests: [DeepLinkRequest] = []
    private var head = 0

    public init() {}

    public var count: Int {
        requests.count - head
    }

    public mutating func append(_ request: DeepLinkRequest) {
        requests.append(request)
    }

    @discardableResult
    public mutating func appendIfRoom(
        _ request: DeepLinkRequest,
        capacity: Int = Self.defaultCapacity
    ) -> Bool {
        guard capacity > 0, count < capacity else { return false }
        requests.append(request)
        return true
    }

    public mutating func next(isResolving: Bool) -> DeepLinkRequest? {
        guard !isResolving, head < requests.count else { return nil }
        let request = requests[head]
        head += 1

        if head == requests.count {
            requests.removeAll(keepingCapacity: true)
            head = 0
        } else if head >= 64, head * 2 >= requests.count {
            requests.removeFirst(head)
            head = 0
        }

        return request
    }
}

public func drainDeepLinks(
    _ queue: inout DeepLinkRequestQueue,
    isResolving: () -> Bool,
    handle: (DeepLinkRequest) -> Void
) {
    while !isResolving(), let request = queue.next(isResolving: false) {
        handle(request)
    }
}

private enum DeepLinkError: LocalizedError {
    case malformed
    case unknownAction
    case missingURL
    case duplicateParameter
    case invalidQuality(String)

    var errorDescription: String? {
        switch self {
        case .malformed:
            return "链接格式无法识别。"
        case .unknownAction:
            return "只支持 resolve 或 download 操作。"
        case .missingURL:
            return "没有找到可解析的 http 或 https 视频链接。"
        case .duplicateParameter:
            return "Deep Link 包含重复参数。"
        case .invalidQuality(let quality):
            return "不支持的清晰度：\(quality)。"
        }
    }
}
