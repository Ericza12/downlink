import Foundation

public struct StructuredMediaVariant: Equatable, Sendable {
    public let url: URL
    public let width: Int?
    public let height: Int?
    public let bitrate: Int
    public let muxed: Bool

    public init(
        url: URL,
        width: Int? = nil,
        height: Int? = nil,
        bitrate: Int = 0,
        muxed: Bool = false
    ) {
        self.url = url
        self.width = width
        self.height = height
        self.bitrate = bitrate
        self.muxed = muxed
    }
}

public enum StructuredMediaSelector {
    public static func ordered(
        _ variants: [StructuredMediaVariant]
    ) -> [StructuredMediaVariant] {
        variants.sorted(by: precedes)
    }

    public static func bestVideo(
        from variants: [StructuredMediaVariant]
    ) -> StructuredMediaVariant? {
        ordered(variants).first
    }

    public static func companionAudioURL(
        for video: StructuredMediaVariant,
        candidates: [URL]
    ) -> URL? {
        guard !video.muxed else { return nil }
        return bestCandidate(from: candidates.filter { $0 != video.url })
    }

    public static func bestCandidate(from urls: [URL]) -> URL? {
        urls.max { lhs, rhs in
            candidateScore(lhs) < candidateScore(rhs)
        }
    }

    public static func candidateScore(_ url: URL) -> Int {
        let text = url.absoluteString.lowercased()
        var score = 0
        if text.contains("douyinvod") || text.contains("video/tos") {
            score += 100
        }
        if text.contains("br=") {
            let bitrate = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first(where: { $0.name.lowercased() == "br" })?
                .value
                .flatMap(Int.init) ?? 0
            score += min(max(bitrate, 0), 20_000)
        }
        if text.contains("watermark=0") {
            score += 10
        }
        return score
    }

    private static func precedes(
        _ lhs: StructuredMediaVariant,
        _ rhs: StructuredMediaVariant
    ) -> Bool {
        let leftHeight = lhs.height ?? 0
        let rightHeight = rhs.height ?? 0
        if leftHeight != rightHeight {
            return leftHeight > rightHeight
        }
        if lhs.bitrate != rhs.bitrate {
            return lhs.bitrate > rhs.bitrate
        }
        return lhs.muxed && !rhs.muxed
    }
}
