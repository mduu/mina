import MinaCore
import MinaStore

/// The contexts in effect and their host, as the task and list details show them (shared by the Mac and the iPhone).
extension Snapshot {
    public var contextChoices: [(id: ItemID, name: String)] {
        contexts.map { ($0.id, $0.name) }
    }

    public func contextEntries(_ effective: [ContextResolver.Effective]) -> [EffectiveContextEntry] {
        effective.compactMap { item in
            context(item.id).map { EffectiveContextEntry(id: item.id, name: $0.name, origin: item.origin) }
        }
    }

    /// The host the contexts run on, or the hosts they disagree about, by name (`hostNames` maps ids to names).
    public func hostLine(_ effective: [ContextResolver.Effective], hostNames: [String: String]) -> (
        host: String?, conflict: [String]
    ) {
        let result = ContextResolver.host(of: effective, contexts: contextsByID)
        return (result.host.map { hostNames[$0] ?? $0 }, result.conflict.map { hostNames[$0] ?? $0 })
    }
}
