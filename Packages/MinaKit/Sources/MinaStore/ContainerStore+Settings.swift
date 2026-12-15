import Foundation
import MinaCore

/// Errors of the store, and writing `mina.md`.
extension ContainerStore {
    public enum StoreError: LocalizedError, Equatable {
        case notFound(ItemID)
        case invalidTitle
        /// `mina.md` exists but could not be read: writing it would replace what the user wrote there.
        case unreadableSettings

        public var errorDescription: String? {
            switch self {
            case .notFound: String(localized: "The item is no longer there.")
            case .invalidTitle: String(localized: "A title is needed.")
            case .unreadableSettings:
                String(localized: "mina.md can't be read, so Mina doesn't change it. Fix the file, then try again.")
            }
        }
    }

    /// `mina.md` to change: empty for a new container, but never a fresh copy over a file that could not be read.
    func settingsToWrite() throws -> MarkdownDocument {
        if let settings = documents[layout.settingsFile] { return settings }
        if fileSystem.exists(layout.settingsFile) { throw StoreError.unreadableSettings }
        return MarkdownDocument()
    }

    /// Sets the theme in `mina.md`; the iOS app follows it (`specs/ux_design.md` §3.1).
    public func setTheme(_ theme: String) throws {
        var settings = try settingsToWrite()
        settings.set("theme", theme)
        try write(settings, to: layout.settingsFile)
        snapshot.theme = theme
    }
}
