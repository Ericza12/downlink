import Foundation

public struct MediaInfoCache {
    private struct Entry {
        let url: URL
        let info: MediaInfo
        let storedAt: Date
    }

    private var entry: Entry?
    private let lifetime: TimeInterval

    public init(lifetime: TimeInterval = 30) {
        self.lifetime = lifetime.isFinite ? max(lifetime, 0) : 0
    }

    public func value(for url: URL, now: Date = Date()) -> MediaInfo? {
        guard let entry,
              entry.url == url else {
            return nil
        }

        let age = now.timeIntervalSince(entry.storedAt)
        guard age >= 0, age < lifetime else { return nil }
        return entry.info
    }

    public mutating func store(_ info: MediaInfo, for url: URL, at date: Date = Date()) {
        entry = Entry(url: url, info: info, storedAt: date)
    }
}
