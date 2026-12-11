import Foundation

public enum DownloadQuality: String, CaseIterable, Codable, Identifiable, Sendable {
    case best
    case p2160
    case p1080
    case p720
    case p480
    case audioMP3
    case audioM4A

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .best:
            return "最佳画质"
        case .p2160:
            return "4K / 2160P"
        case .p1080:
            return "1080P"
        case .p720:
            return "720P"
        case .p480:
            return "480P"
        case .audioMP3:
            return "仅音频 MP3"
        case .audioM4A:
            return "仅音频 M4A"
        }
    }

    public var shortTitle: String {
        switch self {
        case .best:
            return "Best"
        case .p2160:
            return "4K"
        case .p1080:
            return "1080P"
        case .p720:
            return "720P"
        case .p480:
            return "480P"
        case .audioMP3:
            return "MP3"
        case .audioM4A:
            return "M4A"
        }
    }

    public var isAudioOnly: Bool {
        self == .audioMP3 || self == .audioM4A
    }

    public var maxHeight: Int? {
        switch self {
        case .best, .audioMP3, .audioM4A:
            return nil
        case .p2160:
            return 2_160
        case .p1080:
            return 1_080
        case .p720:
            return 720
        case .p480:
            return 480
        }
    }

    public var formatSelector: String {
        if isAudioOnly {
            return "bestaudio/best"
        }

        guard let maxHeight else {
            return "bestvideo*+bestaudio/best"
        }

        return "bestvideo*[height<=\(maxHeight)]+bestaudio/best[height<=\(maxHeight)]/best"
    }
}

public enum CookieSource: String, CaseIterable, Codable, Identifiable, Sendable {
    case none
    case safari
    case chrome
    case edge
    case brave
    case firefox

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none:
            return "不使用浏览器登录信息"
        case .safari:
            return "Safari"
        case .chrome:
            return "Chrome"
        case .edge:
            return "Edge"
        case .brave:
            return "Brave"
        case .firefox:
            return "Firefox"
        }
    }
}

public struct DownloadRequest: Sendable {
    public let url: URL
    public let quality: DownloadQuality
    public let outputDirectory: URL
    public let cookieFile: URL?
    public let cookieSource: CookieSource
    public let downloadSubtitles: Bool
    public let subtitleLanguages: String
    public let directMedia: DirectMediaSource?
    public let outputTitle: String?

    public init(
        url: URL,
        quality: DownloadQuality,
        outputDirectory: URL,
        cookieFile: URL? = nil,
        cookieSource: CookieSource = .none,
        downloadSubtitles: Bool = false,
        subtitleLanguages: String = "zh.*,en",
        directMedia: DirectMediaSource? = nil,
        outputTitle: String? = nil
    ) {
        self.url = url
        self.quality = quality
        self.outputDirectory = outputDirectory
        self.cookieFile = cookieFile
        self.cookieSource = cookieSource
        self.downloadSubtitles = downloadSubtitles
        self.subtitleLanguages = subtitleLanguages
        self.directMedia = directMedia
        self.outputTitle = outputTitle
    }
}

public struct DownloadProgress: Equatable, Sendable {
    public let fraction: Double
    public let downloadedBytes: Int64?
    public let totalBytes: Int64?
    public let speed: String?
    public let eta: String?

    public init(
        fraction: Double,
        downloadedBytes: Int64?,
        totalBytes: Int64?,
        speed: String?,
        eta: String?
    ) {
        self.fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes
        self.speed = speed
        self.eta = eta
    }

    public var percentText: String {
        String(format: "%.0f%%", fraction * 100)
    }
}

public struct ToolPaths: Sendable {
    public let ytDlp: URL
    public let ffmpeg: URL?

    public init(ytDlp: URL, ffmpeg: URL?) {
        self.ytDlp = ytDlp
        self.ffmpeg = ffmpeg
    }
}

public struct ToolStatus: Equatable, Sendable {
    public let ytDlp: URL?
    public let ffmpeg: URL?

    public init(ytDlp: URL?, ffmpeg: URL?) {
        self.ytDlp = ytDlp
        self.ffmpeg = ffmpeg
    }

    public var hasYtDlp: Bool { ytDlp != nil }
    public var hasFFmpeg: Bool { ffmpeg != nil }
    public var isReady: Bool { hasYtDlp && hasFFmpeg }
}

public enum DownloadError: LocalizedError, Sendable {
    case cancelled
    case invalidURL
    case toolMissing(String)
    case processFailed(String)
    case outputPathMissing

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            return "下载已取消。"
        case .invalidURL:
            return "链接格式不正确，请粘贴 http 或 https 视频链接。"
        case .toolMissing(let tool):
            return "找不到 \(tool)。请先安装 yt-dlp 和 ffmpeg，例如运行：brew install yt-dlp ffmpeg"
        case .processFailed(let message):
            return message
        case .outputPathMissing:
            return "下载完成，但无法确定输出文件路径。"
        }
    }
}
