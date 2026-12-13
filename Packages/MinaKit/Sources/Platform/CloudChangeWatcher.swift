import Foundation

/// Watches the iCloud container while the app is in front: reports when iCloud brings changed or new files, and
/// starts downloading every file that is not current, so the next read does not wait for it. The iPhone has no
/// file events for iCloud; without this it learnt of changes only on launch and on pull to refresh.
@MainActor
public final class CloudChangeWatcher {
    private let query = NSMetadataQuery()
    private let onChange: @MainActor () -> Void
    private var observers: [NSObjectProtocol] = []

    public init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
        let center = NotificationCenter.default
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(
                center.addObserver(forName: name, object: query, queue: .main) { [weak self] notification in
                    let gathered = notification.name == .NSMetadataQueryDidFinishGathering
                    MainActor.assumeIsolated { self?.handle(gathered: gathered) }
                })
        }
    }

    public func start() {
        guard !query.isStarted else { return }
        query.start()
    }

    public func stop() {
        query.stop()
    }

    private func handle(gathered: Bool) {
        query.disableUpdates()
        defer { query.enableUpdates() }
        for index in 0..<query.resultCount {
            guard let item = query.result(at: index) as? NSMetadataItem,
                let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL,
                let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String,
                status != NSMetadataUbiquitousItemDownloadingStatusCurrent
            else { continue }
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
        // The first gathering lists what is already there; only updates are changes.
        if !gathered { onChange() }
    }
}
