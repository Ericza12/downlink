import DownlinkCore
import Foundation
import WebKit

struct LoginWebsite: Identifiable, Equatable {
    let id: String
    let name: String
    let hasCookies: Bool
    let hasStorage: Bool
    let hasCache: Bool
}

@MainActor
final class LoginSessionStore: ObservableObject {
    static let shared = LoginSessionStore()
    static let didChangeCookies = Notification.Name("com.example.downlink.login-cookies-changed")

    @Published private(set) var cookieCount = 0
    @Published private(set) var lastExportedAt: Date?
    @Published private(set) var isExporting = false
    @Published private(set) var websites: [LoginWebsite] = []
    @Published private(set) var isLoadingWebsites = false

    let websiteDataStore = WKWebsiteDataStore.default()
    let cookieFileURL: URL

    private let fileManager = FileManager.default
    private var websiteRecords: [String: WKWebsiteDataRecord] = [:]

    private init() {
        let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.homeDirectoryForCurrentUser

        cookieFileURL = applicationSupport
            .appendingPathComponent("Downlink", isDirectory: true)
            .appendingPathComponent("login-cookies.txt")

        if fileManager.fileExists(atPath: cookieFileURL.path) {
            cookieCount = Self.countCookies(in: cookieFileURL)
            lastExportedAt = try? fileManager.attributesOfItem(
                atPath: cookieFileURL.path
            )[.modificationDate] as? Date
        }
    }

    var hasSavedCookies: Bool {
        cookieCount > 0
    }

    func refresh() async {
        if fileManager.fileExists(atPath: cookieFileURL.path) {
            cookieCount = Self.countCookies(in: cookieFileURL)
            lastExportedAt = try? fileManager.attributesOfItem(
                atPath: cookieFileURL.path
            )[.modificationDate] as? Date
        } else {
            cookieCount = 0
            lastExportedAt = nil
        }
        await refreshWebsites()
    }

    @discardableResult
    func exportCookies() async throws -> URL? {
        isExporting = true
        defer { isExporting = false }

        let cookies = await readCookies()
        let count = try NetscapeCookieWriter.write(cookies, to: cookieFileURL)

        if count == 0 {
            try? fileManager.removeItem(at: cookieFileURL)
            cookieCount = 0
            lastExportedAt = nil
            NotificationCenter.default.post(name: Self.didChangeCookies, object: nil)
            return nil
        }

        cookieCount = count
        lastExportedAt = Date()
        NotificationCenter.default.post(name: Self.didChangeCookies, object: nil)
        return cookieFileURL
    }

    func refreshWebsites() async {
        isLoadingWebsites = true
        defer { isLoadingWebsites = false }

        let records = await fetchDataRecords()
        var byDomain: [String: WKWebsiteDataRecord] = [:]
        for record in records {
            byDomain[record.displayName] = record
        }

        let cookies = await readCookies()
        let cookieDomains = Set(cookies.map { Self.normalizedDomain($0.domain) })
        var domains = Set(byDomain.keys)
        domains.formUnion(cookieDomains)

        websiteRecords = byDomain
        websites = domains.compactMap { domain in
            guard !domain.isEmpty else { return nil }
            let dataTypes = byDomain[domain]?.dataTypes ?? []
            return LoginWebsite(
                id: domain,
                name: domain,
                hasCookies: dataTypes.contains(WKWebsiteDataTypeCookies)
                    || cookieDomains.contains(domain),
                hasStorage: dataTypes.contains(WKWebsiteDataTypeLocalStorage)
                    || dataTypes.contains(WKWebsiteDataTypeIndexedDBDatabases)
                    || dataTypes.contains(WKWebsiteDataTypeSessionStorage),
                hasCache: dataTypes.contains(WKWebsiteDataTypeDiskCache)
                    || dataTypes.contains(WKWebsiteDataTypeMemoryCache)
                    || dataTypes.contains(WKWebsiteDataTypeOfflineWebApplicationCache)
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func removeWebsites(_ ids: [String]) async {
        let records = ids.compactMap { websiteRecords[$0] }
        guard !records.isEmpty else { return }

        await removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            for: records
        )
        _ = try? await exportCookies()
        await refreshWebsites()
    }

    func clearAllWebsiteData() async {
        await removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        )
        try? fileManager.removeItem(at: cookieFileURL)
        cookieCount = 0
        lastExportedAt = nil
        websites = []
        websiteRecords = [:]
        NotificationCenter.default.post(name: Self.didChangeCookies, object: nil)
    }

    private func readCookies() async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            websiteDataStore.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
    }

    private func fetchDataRecords() async -> [WKWebsiteDataRecord] {
        await withCheckedContinuation { continuation in
            websiteDataStore.fetchDataRecords(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()
            ) { records in
                continuation.resume(returning: records)
            }
        }
    }

    private func removeData(
        ofTypes dataTypes: Set<String>,
        for records: [WKWebsiteDataRecord]
    ) async {
        await withCheckedContinuation { continuation in
            websiteDataStore.removeData(ofTypes: dataTypes, for: records) {
                continuation.resume()
            }
        }
    }

    private func removeData(
        ofTypes dataTypes: Set<String>,
        modifiedSince date: Date
    ) async {
        await withCheckedContinuation { continuation in
            websiteDataStore.removeData(ofTypes: dataTypes, modifiedSince: date) {
                continuation.resume()
            }
        }
    }

    private static func countCookies(in url: URL) -> Int {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return 0 }
        return text.split(whereSeparator: \.isNewline)
            .filter { !$0.hasPrefix("#") || $0.hasPrefix("#HttpOnly_") }
            .count
    }

    private static func normalizedDomain(_ domain: String) -> String {
        domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
    }
}
