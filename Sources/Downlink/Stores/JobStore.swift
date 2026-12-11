import Foundation
import DownlinkCore

final class JobStore {
    private let fileManager = FileManager.default
    private let fileURL: URL

    init() {
        let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.homeDirectoryForCurrentUser

        fileURL = applicationSupport
            .appendingPathComponent("Downlink", isDirectory: true)
            .appendingPathComponent("jobs.json")
    }

    func load() -> [DownloadJob] {
        guard let data = try? Data(contentsOf: fileURL) else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let jobs = (try? decoder.decode([DownloadJob].self, from: data)) ?? []
        return stableUnique(jobs, by: \.id).map { storedJob in
            var job = storedJob
            let finiteProgress = job.progress.isFinite ? job.progress : 0
            job.progress = min(max(finiteProgress, 0), 1)
            return job
        }
    }

    func save(_ jobs: [DownloadJob]) {
        do {
            try fileManager.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(jobs)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // History is a convenience in this MVP; a write failure must not stop downloads.
        }
    }
}
