import DownlinkCore
import Foundation

enum DownloadState: String, Codable, Equatable {
    case queued
    case downloading
    case paused
    case completed
    case failed
    case cancelled

    var label: String {
        switch self {
        case .queued:
            return "等待中"
        case .downloading:
            return "下载中"
        case .paused:
            return "已暂停"
        case .completed:
            return "已完成"
        case .failed:
            return "失败"
        case .cancelled:
            return "已取消"
        }
    }

    var canResume: Bool {
        switch self {
        case .paused, .failed, .cancelled:
            return true
        default:
            return false
        }
    }
}

struct DownloadJob: Identifiable, Codable, Equatable {
    let id: UUID
    let url: URL
    let directMedia: DirectMediaSource?
    var title: String
    let quality: DownloadQuality
    let outputDirectory: URL
    var state: DownloadState
    var progress: Double
    var speed: String?
    var eta: String?
    var fileURL: URL?
    var error: String?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        url: URL,
        directMedia: DirectMediaSource? = nil,
        title: String,
        quality: DownloadQuality,
        outputDirectory: URL,
        state: DownloadState = .queued,
        progress: Double = 0,
        speed: String? = nil,
        eta: String? = nil,
        fileURL: URL? = nil,
        error: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.url = url
        self.directMedia = directMedia
        self.title = title
        self.quality = quality
        self.outputDirectory = outputDirectory
        self.state = state
        let finiteProgress = progress.isFinite ? progress : 0
        self.progress = min(max(finiteProgress, 0), 1)
        self.speed = speed
        self.eta = eta
        self.fileURL = fileURL
        self.error = error
        self.createdAt = createdAt
    }
}

struct AppAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let showsLoginAction: Bool

    init(title: String, message: String, showsLoginAction: Bool = false) {
        self.title = title
        self.message = message
        self.showsLoginAction = showsLoginAction
    }
}
