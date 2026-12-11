import Foundation

public struct DirectMediaSource: Codable, Equatable, Sendable {
    public let url: URL
    public let audioURL: URL?
    public let referer: URL?
    public let userAgent: String?
    public let duration: Double?

    public init(
        url: URL,
        audioURL: URL? = nil,
        referer: URL?,
        userAgent: String?,
        duration: Double? = nil
    ) {
        self.url = url
        self.audioURL = audioURL
        self.referer = referer
        self.userAgent = userAgent
        self.duration = duration
    }
}

public struct MediaInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let uploader: String?
    public let duration: Double?
    public let thumbnailURL: URL?
    public let webpageURL: URL
    public let siteName: String?
    public let formats: [MediaFormat]
    public let directMedia: DirectMediaSource?

    public init(
        id: String,
        title: String,
        uploader: String?,
        duration: Double?,
        thumbnailURL: URL?,
        webpageURL: URL,
        siteName: String?,
        formats: [MediaFormat],
        directMedia: DirectMediaSource? = nil
    ) {
        self.id = id
        self.title = title
        self.uploader = uploader
        self.duration = duration
        self.thumbnailURL = thumbnailURL
        self.webpageURL = webpageURL
        self.siteName = siteName
        self.formats = formats
        self.directMedia = directMedia
    }

    public var availableHeights: [Int] {
        Array(Set(formats.compactMap(\.height).filter { $0 > 0 })).sorted(by: >)
    }

    public var durationText: String {
        guard let duration,
              duration.isFinite,
              duration > 0,
              duration < Double(Int.max) else {
            return ""
        }

        let totalSeconds = Int(duration.rounded())
        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

public struct MediaFormat: Identifiable, Equatable, Sendable {
    public let id: String
    public let ext: String
    public let width: Int?
    public let height: Int?
    public let fps: Double?
    public let videoCodec: String?
    public let audioCodec: String?
    public let fileSize: Int64?
    public let note: String?

    public init(
        id: String,
        ext: String,
        width: Int?,
        height: Int?,
        fps: Double?,
        videoCodec: String?,
        audioCodec: String?,
        fileSize: Int64?,
        note: String?
    ) {
        self.id = id
        self.ext = ext
        self.width = width
        self.height = height
        self.fps = fps
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.fileSize = fileSize
        self.note = note
    }

    public var hasVideo: Bool {
        guard let videoCodec else { return false }
        return videoCodec != "none"
    }

    public var hasAudio: Bool {
        guard let audioCodec else { return false }
        return audioCodec != "none"
    }

    public var resolutionText: String {
        if let height, height > 0 {
            return "\(height)p"
        }
        if let width, width > 0 {
            return "\(width)w"
        }
        return ext.uppercased()
    }

    public var fileSizeText: String? {
        guard let fileSize, fileSize > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}
