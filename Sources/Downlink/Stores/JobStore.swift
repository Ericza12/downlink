import Foundation
import DownlinkCore

final class JobStore {
    private let fileManager = FileManager.default
    private let fileURL: URL
    private(set) var recoveryWarning: String?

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
        guard let decodedJobs = try? decoder.decode([DownloadJob].self, from: data) else {
            let backupURL = fileURL.deletingLastPathComponent()
                .appendingPathComponent(
                    "jobs.corrupt-\(Int(Date().timeIntervalSince1970)).json"
                )
            let didBackUp = (try? fileManager.moveItem(at: fileURL, to: backupURL)) != nil
            recoveryWarning = didBackUp
                ? "下载历史无法读取，原文件已备份为 \(backupURL.lastPathComponent)。"
                : "下载历史无法读取，且备份原文件失败。"
            return []
        }

        let jobs = decodedJobs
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
            try fileManager.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: fileURL.path
            )
        } catch {
            // History is a convenience; a write failure must not stop downloads.
        }
    }
}
