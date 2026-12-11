import Foundation

final class DeepLinkCenter {
    static let shared = DeepLinkCenter()
    static let didReceive = Notification.Name("com.example.downlink.did-receive-url")

    private let lock = NSLock()
    private var pending: [URL] = []
    private var observerReady = false

    private init() {}

    func receive(_ url: URL) {
        lock.lock()
        if observerReady {
            lock.unlock()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: Self.didReceive, object: url)
            }
            return
        }

        pending.append(url)
        lock.unlock()
    }

    func markObserverReady() {
        lock.lock()
        observerReady = true
        lock.unlock()
    }

    func consumePending() -> [URL] {
        lock.lock()
        let urls = pending
        pending.removeAll()
        lock.unlock()
        return urls
    }
}
