import Foundation

enum MediaInfoParser {
    static func parse(_ data: Data, originalURL: URL) throws -> MediaInfo {
        guard
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw DownloadError.processFailed("yt-dlp 返回了无法识别的视频信息。")
        }

        let videoID = string(object["id"]) ?? originalURL.absoluteString
        let title = string(object["title"]) ?? string(object["fulltitle"]) ?? "未命名视频"
        let uploader = string(object["uploader"])
            ?? string(object["channel"])
            ?? string(object["creator"])
        let duration = double(object["duration"])
        let thumbnailURL = string(object["thumbnail"]).flatMap(URL.init(string:))
        let webpageURL = string(object["webpage_url"]).flatMap(URL.init(string:)) ?? originalURL
        let siteName = string(object["extractor_key"]) ?? string(object["extractor"])

        let rawFormats = object["formats"] as? [[String: Any]] ?? []
        let formats = rawFormats.enumerated().compactMap { index, raw -> MediaFormat? in
            let videoCodec = string(raw["vcodec"])
            let audioCodec = string(raw["acodec"])
            let hasVideo = videoCodec != nil && videoCodec != "none"
            let hasAudio = audioCodec != nil && audioCodec != "none"
            guard hasVideo || hasAudio else { return nil }

            return MediaFormat(
                id: string(raw["format_id"]) ?? "format-\(index)",
                ext: string(raw["ext"]) ?? "bin",
                width: int(raw["width"]),
                height: int(raw["height"]),
                fps: double(raw["fps"]),
                videoCodec: videoCodec,
                audioCodec: audioCodec,
                fileSize: int64(raw["filesize"]) ?? int64(raw["filesize_approx"]),
                note: string(raw["format_note"])
            )
        }

        return MediaInfo(
            id: videoID,
            title: title,
            uploader: uploader,
            duration: duration,
            thumbnailURL: thumbnailURL,
            webpageURL: webpageURL,
            siteName: siteName,
            formats: formats
        )
    }

    private static func string(_ value: Any?) -> String? {
        if let value = value as? String, !value.isEmpty {
            return value
        }
        if let value = value as? NSNumber {
            return value.stringValue
        }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let value = value as? Int {
            return value
        }
        if let value = value as? NSNumber {
            return value.intValue
        }
        if let value = value as? String {
            return Int(value)
        }
        return nil
    }

    private static func int64(_ value: Any?) -> Int64? {
        if let value = value as? Int64 {
            return value
        }
        if let value = value as? NSNumber {
            return value.int64Value
        }
        if let value = value as? String {
            return Int64(value)
        }
        return nil
    }

    private static func double(_ value: Any?) -> Double? {
        if let value = value as? Double {
            return value
        }
        if let value = value as? NSNumber {
            return value.doubleValue
        }
        if let value = value as? String {
            return Double(value)
        }
        return nil
    }
}
