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
            ("quality and tool status remain consistent", testQualityAndToolStatus),
            ("structured variants choose the highest quality", testStructuredMediaVariants),
            ("structured audio companions follow muxing", testStructuredAudioCompanion),
            ("Netscape cookies preserve fields and permissions", testNetscapeCookieWriter),
            ("direct media stays separate from the page URL", testDirectMediaRequest),
            ("share text URL extraction", testShareTextURLExtraction)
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

    private static func testStructuredMediaVariants() throws {
        let mixed = [
            structuredVariant(height: 576, bitrate: 1_600, muxed: true, index: 0),
            structuredVariant(height: 1_080, bitrate: 2_000, muxed: false, index: 1),
            structuredVariant(height: 2_160, bitrate: 5_000, muxed: false, index: 2),
            structuredVariant(height: 1_440, bitrate: 8_000, muxed: true, index: 3)
        ]
        try expect(
            StructuredMediaSelector.bestVideo(from: mixed)?.height == 2_160,
            "2160p variant lost to the page player's 576p stream"
        )

        let sameHeight = [
            structuredVariant(height: 1_080, bitrate: 1_000, muxed: false, index: 4),
            structuredVariant(height: 1_080, bitrate: 3_000, muxed: false, index: 5),
            structuredVariant(height: 1_080, bitrate: 3_000, muxed: true, index: 6)
        ]
        let best = try require(
            StructuredMediaSelector.bestVideo(from: sameHeight),
            "same-height variants produced no best variant"
        )
        try expect(best.bitrate == 3_000, "same-height selection did not prefer bitrate")
        try expect(best.muxed, "same-height selection did not prefer the muxed MP4")

        var random = SeededGenerator(seed: 0x5760)
        for sample in 0..<256 {
            let variants = (0..<32).map { index in
                structuredVariant(
                    height: Int.random(in: 144...4_320, using: &random),
                    bitrate: Int.random(in: 0...20_000, using: &random),
                    muxed: Bool.random(using: &random),
                    index: sample * 100 + index
                )
            }
            let ordered = StructuredMediaSelector.ordered(variants)
            try expect(ordered.count == variants.count, "ordering dropped a variant")
            for pair in zip(ordered, ordered.dropFirst()) {
                let left = pair.0
                let right = pair.1
                let leftHeight = left.height ?? 0
                let rightHeight = right.height ?? 0
                try expect(leftHeight >= rightHeight, "heights were not descending")
                if leftHeight == rightHeight {
                    try expect(left.bitrate >= right.bitrate, "bitrate was not descending")
                }
                if leftHeight == rightHeight && left.bitrate == right.bitrate {
                    try expect(!(right.muxed && !left.muxed), "muxed variant sorted last")
                }
            }
            try expect(
                StructuredMediaSelector.bestVideo(from: variants) == ordered.first,
                "best variant disagreed with the head of the ordering"
            )
        }
    }

    private static func testStructuredAudioCompanion() throws {
        let videoURL = URL(string: "https://v26-web.douyinvod.com/video/tos/cn/video.mp4")!
        let lowAudio = URL(string: "https://v26-web.douyinvod.com/video/tos/cn/audio.mp4?br=128")!
        let highAudio = URL(string: "https://v26-web.douyinvod.com/video/tos/cn/audio.mp4?br=256")!
        let muxed = StructuredMediaVariant(
            url: videoURL,
            width: 1_920,
            height: 1_080,
            bitrate: 3_000,
            muxed: true
        )
        let split = StructuredMediaVariant(
            url: videoURL,
            width: 3_840,
            height: 2_160,
            bitrate: 5_000,
            muxed: false
        )

        try expect(
            StructuredMediaSelector.companionAudioURL(
                for: muxed,
                candidates: [lowAudio, highAudio]
            ) == nil,
            "muxed video requested a separate audio track"
        )
        try expect(
            StructuredMediaSelector.companionAudioURL(
                for: split,
                candidates: [videoURL, lowAudio, highAudio]
            ) == highAudio,
            "split video did not select the highest-bitrate audio track"
        )
        try expect(
            StructuredMediaSelector.companionAudioURL(
                for: split,
                candidates: [videoURL]
            ) == nil,
            "split video reused the video URL as its audio track"
        )
    }

    private static func structuredVariant(
        height: Int,
        bitrate: Int,
        muxed: Bool,
        index: Int
    ) -> StructuredMediaVariant {
        let url = URL(
            string: "https://v26-web.douyinvod.com/video/tos/cn/"
                + "\(height)-\(bitrate)-\(muxed)-\(index).mp4?br=\(bitrate)"
        )!
        return StructuredMediaVariant(
            url: url,
            width: height * 16 / 9,
            height: height,
            bitrate: bitrate,
            muxed: muxed
        )
    }

    private static func testNetscapeCookieWriter() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let sessionCookie = try require(
            HTTPCookie(properties: [
                .domain: ".douyin.com",
                .path: "/",
                .name: "s_v_web_id",
                .value: "verify_session",
                .secure: "TRUE"
            ]),
            "session cookie should be constructible"
        )
        let persistentCookie = try require(
            HTTPCookie(properties: [
                .domain: ".example.com",
                .path: "/watch",
                .name: "sid",
                .value: "abc123",
                .secure: "FALSE",
                .expires: now.addingTimeInterval(3_600)
            ]),
            "persistent cookie should be constructible"
        )
        let expiredCookie = try require(
            HTTPCookie(properties: [
                .domain: ".example.com",
                .path: "/",
                .name: "old",
                .value: "expired",
                .expires: now.addingTimeInterval(-1)
            ]),
            "expired cookie should be constructible"
        )
        let duplicateCookie = try require(
            HTTPCookie(properties: [
                .domain: ".example.com",
                .path: "/watch",
                .name: "sid",
                .value: "newer",
                .secure: "FALSE",
                .expires: now.addingTimeInterval(7_200)
            ]),
            "replacement cookie should be constructible"
        )

        let text = NetscapeCookieWriter.serialize(
            [sessionCookie, persistentCookie, expiredCookie, duplicateCookie],
            now: now
        )
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let cookieLines = lines.filter { !$0.hasPrefix("#") }
        try expect(cookieLines.count == 2, "cookie dedup or expiry filtering failed")

        let sessionFields = try require(
            cookieLines.first { $0.contains("s_v_web_id") },
            "session cookie line missing"
        ).split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        try expect(sessionFields.count == 7, "cookie line did not have seven fields")
        try expect(sessionFields[0] == ".douyin.com", "cookie domain changed")
        try expect(sessionFields[1] == "TRUE", "domain includeSubdomains was not inferred")
        try expect(sessionFields[2] == "/", "cookie path changed")
        try expect(sessionFields[3] == "TRUE", "secure flag changed")
        try expect(sessionFields[4] == "0", "session cookie should use expiry 0")

        let replacement = try require(
            cookieLines.first { $0.contains("\tsid\t") },
            "replacement cookie line missing"
        )
        try expect(replacement.contains("\tnewer"), "duplicate cookie did not keep the last value")

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("downlink-cookie-test-\(UUID().uuidString)")
        let file = directory.appendingPathComponent("cookies.txt")
        defer { try? FileManager.default.removeItem(at: directory) }
        let written = try NetscapeCookieWriter.write([sessionCookie], to: file)
        try expect(written == 1, "writer count mismatch")
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        let permissions = try require(
            attributes[.posixPermissions] as? NSNumber,
            "cookie file permissions missing"
        )
        try expect(permissions.intValue == 0o600, "cookie file should be owner-readable only")
    }

    private static func testDirectMediaRequest() throws {
        let pageURL = URL(string: "https://www.douyin.com/video/6961737553342991651")!
        let mediaURL = URL(string: "https://v26-web.douyinvod.com/video/tos/cn/example.mp4?br=1609")!
        let audioURL = URL(string: "https://v26-web.douyinvod.com/video/tos/cn/example-audio.m4a?br=189")!
        let source = DirectMediaSource(
            url: mediaURL,
            audioURL: audioURL,
            referer: pageURL,
            userAgent: "Downlink-Test-Agent",
            duration: 19.735
        )
        let request = DownloadRequest(
            url: pageURL,
            quality: .best,
            outputDirectory: URL(fileURLWithPath: "/tmp/downlink-test"),
            directMedia: source,
            outputTitle: "网页标题"
        )

        try expect(request.url == pageURL, "page URL was replaced by the direct media URL")
        try expect(request.directMedia == source, "direct media source changed")
        try expect(request.directMedia?.audioURL == audioURL, "audio companion URL changed")
        try expect(request.directMedia?.duration == 19.735, "direct media duration changed")
        try expect(request.outputTitle == "网页标题", "output title changed")

        let encoded = try JSONEncoder().encode(source)
        let decoded = try JSONDecoder().decode(DirectMediaSource.self, from: encoded)
        try expect(decoded == source, "direct media source did not survive codable round trip")

        let legacyJSON = Data(
            #"{"url":"https://v26-web.douyinvod.com/video/tos/cn/example.mp4?br=1609","referer":"https://www.douyin.com/video/6961737553342991651","userAgent":"Downlink-Test-Agent"}"#.utf8
        )
        let legacySource = try JSONDecoder().decode(
            DirectMediaSource.self,
            from: legacyJSON
        )
        try expect(legacySource.audioURL == nil, "legacy direct media gained an audio URL")
        try expect(legacySource.duration == nil, "legacy direct media gained a duration")
    }

    private static func testShareTextURLExtraction() throws {
        let douyinURL = try require(
            URL(string: "https://v.douyin.com/PMC6NlIocpg/"),
            "fixture URL should be constructible"
        )
        let shareSamples = [
            "https://v.douyin.com/PMC6NlIocpg/",
            #"https\://v.douyin.com/PMC6NlIocpg/"#,
            #"https:\/\/v.douyin.com/PMC6NlIocpg/"#,
            #"https:\\/\\/v.douyin.com/PMC6NlIocpg/"#,
            #"2.89 08/28 :8pm N@j.cN NWM:/ 人生副本：极寒末日，风力发电机里生存一年 # 末日生存 # 极寒生存 # 疯车车 # 人生副本  https\://v.douyin.com/PMC6NlIocpg/ 复制此链接，打开Dou音搜索，直接观看视频！"#,
            "标题：https：//v.douyin.com/PMC6NlIocpg/ 复制",
            "v.douyin.com/PMC6NlIocpg/",
            "看看 https://v.douyin.com/PMC6NlIocpg/，复制此链接",
            "https://v.douyin.com/PMC6NlIocpg/)."
        ]

        for sample in shareSamples {
            let extracted = try require(
                URLTextExtractor.extract(from: sample),
                "failed to extract from share text: \(sample)"
            )
            try expect(
                extracted.absoluteString == douyinURL.absoluteString,
                "unexpected share-text URL: \(extracted.absoluteString)"
            )
        }

        let wwwURL = try require(
            URLTextExtractor.extract(
                from: "标题 www.douyin.com/video/6961737553342991651 复制"
            ),
            "failed to extract a bare www URL"
        )
        try expect(
            wwwURL.absoluteString == "https://www.douyin.com/video/6961737553342991651",
            "bare www URL was not normalized"
        )

        let first = try require(
            URLTextExtractor.extract(
                from: "first https://example.com/a second https://example.com/b"
            ),
            "failed to extract the first of two URLs"
        )
        try expect(
            first.absoluteString == "https://example.com/a",
            "extractor did not return the first URL"
        )

        for invalid in [
            "",
            "2.89 08/28 :8pm N@j.cN NWM:/ 没有任何链接",
            "foo@example.com",
            "https://",
            "ftp://example.com/video",
            "file:///tmp/movie.mp4"
        ] {
            try expect(
                URLTextExtractor.extract(from: invalid) == nil,
                "unexpected URL extracted from: \(invalid)"
            )
        }

        var random = SeededGenerator(seed: 0x5A4E)
        for index in 0..<128 {
            let query = Int.random(in: 0..<10_000, using: &random)
            let target = try require(
                URL(string: "https://example.com/watch/\(index)?v=\(query)"),
                "generated URL should be constructible"
            )
            let escaped = "https\\://example.com/watch/\(index)?v=\(query)"
            for text in [
                "分享文案 \(index) \(target.absoluteString) 复制此链接",
                "分享文案 \(index) \(escaped) 复制此链接"
            ] {
                let extracted = try require(
                    URLTextExtractor.extract(from: text),
                    "failed generated extraction: \(text)"
                )
                try expect(
                    extracted == target,
                    "generated URL changed: \(extracted.absoluteString)"
                )
            }
        }

        try expect(
            URLTextExtractor.extract(from: douyinURL.absoluteString) == douyinURL,
            "clean URL extraction is not idempotent"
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
