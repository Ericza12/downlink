import Foundation

@main
struct InvariantPropertyTests {
    static func main() throws {
        let tests: [(String, () throws -> Void)] = [
            ("generated deep-link round trips", testDeepLinkRoundTrips),
            ("invalid deep links are rejected", testInvalidDeepLinks),
            ("deep-link queue preserves FIFO order", testDeepLinkQueue),
            ("deep-link queue enforces capacity for every action", testDeepLinkQueueCapacity),
            ("deep-link drain continues after synchronous work", testDeepLinkDrain),
            ("progress remains finite and bounded", testProgressBounds),
            ("available heights are unique and descending", testAvailableHeights),
            ("extreme duration does not trap", testExtremeDuration),
            ("metadata cache expires and keys by URL", testMediaInfoCache),
            ("stable uniqueness preserves first occurrences", testStableUnique),
            ("quality and tool status remain consistent", testQualityAndToolStatus)
        ]

        for (name, run) in tests {
            try run()
            print("ok - \(name)")
        }
        benchmarkCacheHits()
        print("\(tests.count) property groups passed")
    }

    private static func testDeepLinkRoundTrips() throws {
        var random = SeededGenerator(seed: 0xD01A11)

        for index in 0..<256 {
            let payload = String((0..<24).map { _ in
                Character(UnicodeScalar(32 + Int.random(in: 0..<90, using: &random))!)
            })
            var targetComponents = URLComponents()
            targetComponents.scheme = index.isMultiple(of: 2) ? "https" : "http"
            targetComponents.host = "example.com"
            targetComponents.path = "/watch"
            targetComponents.queryItems = [
                URLQueryItem(name: "payload", value: payload),
                URLQueryItem(name: "index", value: String(index))
            ]
            targetComponents.fragment = payload
            let targetURL = try require(targetComponents.url, "target URL should be constructible")

            for action in [DeepLinkAction.resolve, .download] {
                for quality in DownloadQuality.allCases {
                    let deepLink = try require(
                        DeepLinkRequest.makeURL(action: action, targetURL: targetURL, quality: quality),
                        "deep link should be constructible"
                    )
                    let request = try DeepLinkRequest(url: deepLink)
                    try expect(request.targetURL == targetURL, "target URL changed during encoding")
                    try expect(request.action == action, "action changed during encoding")
                    try expect(request.quality == quality, "quality changed during encoding")
                    try expect(request.shouldAutoDownload == (action == .download), "download action mismatch")
                }
            }
        }
    }

    private static func testInvalidDeepLinks() throws {
        for target in ["file:///tmp/movie.mp4", "ftp://example.com/movie.mp4", "https://"] {
            var components = URLComponents()
            components.scheme = "downlink"
            components.host = "resolve"
            components.queryItems = [URLQueryItem(name: "url", value: target)]
            let deepLink = try require(components.url, "deep link should be constructible")
            try expectThrows(try DeepLinkRequest(url: deepLink), "unsupported URL scheme accepted")
        }

        var unknownAction = URLComponents()
        unknownAction.scheme = "downlink"
        unknownAction.host = "delete"
        unknownAction.queryItems = [URLQueryItem(name: "url", value: "https://example.com")]
        let unknownActionURL = try require(unknownAction.url, "deep link should be constructible")
        try expectThrows(try DeepLinkRequest(url: unknownActionURL), "unknown action accepted")

        var unknownQuality = URLComponents()
        unknownQuality.scheme = "downlink"
        unknownQuality.host = "download"
        unknownQuality.queryItems = [
            URLQueryItem(name: "url", value: "https://example.com"),
            URLQueryItem(name: "quality", value: "lossless")
        ]
        let unknownQualityURL = try require(unknownQuality.url, "deep link should be constructible")
        try expectThrows(try DeepLinkRequest(url: unknownQualityURL), "unknown quality accepted")

        var duplicateURL = URLComponents()
        duplicateURL.scheme = "downlink"
        duplicateURL.host = "resolve"
        duplicateURL.queryItems = [
            URLQueryItem(name: "url", value: "https://example.com/a"),
            URLQueryItem(name: "url", value: "https://example.com/b")
        ]
        let duplicateURLLink = try require(duplicateURL.url, "deep link should be constructible")
        try expectThrows(try DeepLinkRequest(url: duplicateURLLink), "duplicate URL parameter accepted")
    }

    private static func testDeepLinkQueue() throws {
        var queue = DeepLinkRequestQueue()
        var expected: [DeepLinkRequest] = []

        for index in 0..<512 {
            let action: DeepLinkAction = index.isMultiple(of: 2) ? .resolve : .download
            let target = URL(string: "https://example.com/video/\(index)")!
            let deepLink = try require(
                DeepLinkRequest.makeURL(
                    action: action,
                    targetURL: target,
                    quality: DownloadQuality.allCases[index % DownloadQuality.allCases.count]
                ),
                "deep link should be constructible"
            )
            let request = try DeepLinkRequest(url: deepLink)
            expected.append(request)
            queue.append(request)
        }

        try expect(queue.count == expected.count, "queued count mismatch")
        try expect(queue.next(isResolving: true) == nil, "queue advanced during an active resolve")
        try expect(queue.count == expected.count, "busy queue changed size")

        for request in expected {
            try expect(queue.next(isResolving: false) == request, "queue did not preserve FIFO order")
        }
        try expect(queue.count == 0, "queue was not drained")
        try expect(queue.next(isResolving: false) == nil, "empty queue returned a request")
    }

    private static func testProgressBounds() throws {
        let values = [-Double.greatestFiniteMagnitude, -1, -0.25, 0, 0.25, 1, 2,
                      Double.greatestFiniteMagnitude, .infinity, -.infinity, .nan]

        for value in values {
            let progress = DownloadProgress(
                fraction: value,
                downloadedBytes: nil,
                totalBytes: nil,
                speed: nil,
                eta: nil
            )
            try expect(progress.fraction.isFinite, "progress fraction was not finite")
            try expect((0...1).contains(progress.fraction), "progress fraction escaped [0, 1]")
            let percent = Int(progress.percentText.dropLast())
            try expect(percent.map { (0...100).contains($0) } == true, "displayed percent escaped [0, 100]")
        }

        var queue = DeepLinkRequestQueue()
        let request = try DeepLinkRequest(url: DeepLinkRequest.makeURL(
            action: .download, targetURL: URL(string: "https://example.com/video")!
        )!)
        queue.append(request)
        try expect(queue.next(isResolving: false) == request, "single request was not served")
        try expect(queue.count == 0 && queue.next(isResolving: false) == nil, "single request queue did not reset")
    }

    private static func testDeepLinkDrain() throws {
        var queue = DeepLinkRequestQueue()
        for index in 0..<8 {
            let request = try DeepLinkRequest(url: require(
                DeepLinkRequest.makeURL(
                    action: index.isMultiple(of: 2) ? .resolve : .download,
                    targetURL: URL(string: "https://example.com/video/\(index)")!
                ),
                "deep link should be constructible"
            ))
            try expect(queue.appendIfRoom(request), "request was rejected below capacity")
        }

        var handled = 0
        var isResolving = false
        drainDeepLinks(&queue, isResolving: { isResolving }) { _ in
            handled += 1
            if handled == 3 {
                isResolving = true
            }
        }
        try expect(handled == 3, "synchronous drain stopped too early")
        try expect(queue.count == 5, "drain lost queued work")

        isResolving = false
        drainDeepLinks(&queue, isResolving: { isResolving }) { _ in
            handled += 1
        }
        try expect(handled == 8, "drain did not resume after async work")
        try expect(queue.count == 0, "drain left queued work behind")
    }

    private static func testDeepLinkQueueCapacity() throws {
        for capacity in [1, 2, 32, 64] {
            var queue = DeepLinkRequestQueue()
            var accepted: [DeepLinkRequest] = []

            for index in 0..<(capacity * 2) {
                let action: DeepLinkAction = index.isMultiple(of: 2) ? .resolve : .download
                let target = URL(string: "https://example.com/video/\(index)")!
                let request = try DeepLinkRequest(url: require(
                    DeepLinkRequest.makeURL(action: action, targetURL: target),
                    "deep link should be constructible"
                ))
                let inserted = queue.appendIfRoom(request, capacity: capacity)

                if index < capacity {
                    try expect(inserted, "request below capacity was rejected")
                    accepted.append(request)
                } else {
                    try expect(!inserted, "request beyond capacity was accepted")
                }
                try expect(queue.count == min(index + 1, capacity), "capacity count drifted")
            }

            for request in accepted {
                try expect(queue.next(isResolving: false) == request, "drain order changed")
            }
            try expect(queue.count == 0, "full queue did not drain")

            let next = try DeepLinkRequest(url: require(
                DeepLinkRequest.makeURL(
                    action: .download,
                    targetURL: URL(string: "https://example.com/after-drain")!
                ),
                "deep link should be constructible"
            ))
            try expect(queue.appendIfRoom(next, capacity: capacity), "drained queue rejected a request")
        }

        var queue = DeepLinkRequestQueue()
        let request = try DeepLinkRequest(url: require(
            DeepLinkRequest.makeURL(
                action: .download,
                targetURL: URL(string: "https://example.com/video")!
            ),
            "deep link should be constructible"
        ))
        try expect(!queue.appendIfRoom(request, capacity: 0), "zero-capacity queue accepted a request")
        try expect(queue.count == 0, "rejected request changed queue size")
    }

    private static func testAvailableHeights() throws {
        var random = SeededGenerator(seed: 0xF04A7)

        for sample in 0..<256 {
            let heights: [Int?] = (0..<64).map { _ in Int.random(in: -2...4320, using: &random) }
            let formats = heights.enumerated().map { index, height in
                MediaFormat(
                    id: "\(sample)-\(index)", ext: "mp4", width: nil,
                    height: height, fps: nil, videoCodec: "h264", audioCodec: "aac",
                    fileSize: nil, note: nil
                )
            }
            let info = MediaInfo(
                id: "\(sample)", title: "video", uploader: nil, duration: nil,
                thumbnailURL: nil, webpageURL: URL(string: "https://example.com")!,
                siteName: nil, formats: formats
            )
            let available = info.availableHeights
            try expect(available == Array(Set(available)).sorted(by: >), "heights were not unique and descending")
            try expect(available.allSatisfy { $0 > 0 }, "non-positive height was included")
        }
    }

    private static func testExtremeDuration() throws {
        let info = MediaInfo(
            id: "large", title: "video", uploader: nil,
            duration: Double(Int.max),
            thumbnailURL: nil, webpageURL: URL(string: "https://example.com")!,
            siteName: nil, formats: []
        )
        try expect(info.durationText.isEmpty, "unrepresentable duration was formatted")
    }

    private static func testMediaInfoCache() throws {
        let url = URL(string: "https://example.com/video")!
        let otherURL = URL(string: "https://example.com/other")!
        let timestamp = Date(timeIntervalSince1970: 1_800_000_000)
        let info = MediaInfo(
            id: "cached", title: "video", uploader: nil, duration: 10,
            thumbnailURL: nil, webpageURL: url, siteName: nil, formats: []
        )
        var cache = MediaInfoCache(lifetime: 30)
        cache.store(info, for: url, at: timestamp)

        try expect(cache.value(for: url, now: timestamp.addingTimeInterval(29)) == info, "fresh entry missed")
        try expect(cache.value(for: url, now: timestamp.addingTimeInterval(30)) == nil, "expired entry reused")
        try expect(cache.value(for: otherURL, now: timestamp) == nil, "cache crossed URL keys")
        try expect(cache.value(for: url, now: timestamp.addingTimeInterval(-1)) == nil, "clock rollback reused entry")
    }

    private static func testStableUnique() throws {
        var random = SeededGenerator(seed: 0x1D5)
        for _ in 0..<256 {
            let values = (0..<128).map { _ in Int.random(in: 0..<32, using: &random) }
            let unique = stableUnique(values, by: { $0 })
            try expect(unique == values.reduce(into: [Int]()) { result, value in
                if !result.contains(value) { result.append(value) }
            }, "unique list did not preserve first-occurrence order")
            try expect(Set(unique).count == unique.count, "duplicate identifier remained")
        }
    }

    private static func testQualityAndToolStatus() throws {
        let qualityValues = DownloadQuality.allCases.map(\.rawValue)
        try expect(
            Set(qualityValues).count == qualityValues.count,
            "quality raw values were not unique"
        )
        try expect(DownloadQuality.audioMP3.isAudioOnly, "MP3 was not audio-only")
        try expect(DownloadQuality.audioM4A.isAudioOnly, "M4A was not audio-only")
        try expect(!DownloadQuality.best.isAudioOnly, "best was marked audio-only")
        try expect(
            DownloadQuality.audioM4A.shortTitle == "M4A",
            "M4A short title changed"
        )

        let url = URL(string: "https://example.com/tool")!
        try expect(ToolStatus(ytDlp: url, ffmpeg: url).isReady, "complete toolchain was not ready")
        try expect(
            !ToolStatus(ytDlp: url, ffmpeg: nil).isReady,
            "toolchain without ffmpeg was marked ready"
        )
        try expect(
            ToolStatus(ytDlp: nil, ffmpeg: url).hasFFmpeg,
            "ffmpeg presence was lost when yt-dlp was missing"
        )

        let cookieValues = CookieSource.allCases.map(\.rawValue)
        try expect(
            Set(cookieValues).count == cookieValues.count,
            "cookie source raw values were not unique"
        )
    }

    private static func benchmarkCacheHits() {
        let url = URL(string: "https://example.com/video")!
        let timestamp = Date(timeIntervalSince1970: 1_800_000_000)
        let info = MediaInfo(
            id: "cached", title: "video", uploader: nil, duration: 10,
            thumbnailURL: nil, webpageURL: url, siteName: nil, formats: []
        )
        var cache = MediaInfoCache()
        cache.store(info, for: url, at: timestamp)
        var hits = 0
        let start = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<1_000_000 {
            if cache.value(for: url, now: timestamp.addingTimeInterval(1)) != nil {
                hits += 1
            }
        }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        print(String(format: "cache_hits=\(hits) cache_1m_lookup_ms=%.2f", elapsed))
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw PropertyTestFailure(message: message) }
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw PropertyTestFailure(message: message) }
        return value
    }

    private static func expectThrows<T>(_ expression: @autoclosure () throws -> T, _ message: String) throws {
        do {
            _ = try expression()
        } catch {
            return
        }
        throw PropertyTestFailure(message: message)
    }
}

private struct PropertyTestFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1
        return state
    }
}
