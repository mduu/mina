import Foundation

/// Where Mina's files live (`specs/architecture.md` §4): the iCloud container, or a configurable folder.
public struct DataRoot: Sendable, Equatable {
    public enum Kind: String, Sendable {
        case iCloud
        case folder
    }

    public var url: URL
    public var kind: Kind

    public init(url: URL, kind: Kind) {
        self.url = url
        self.kind = kind
    }

    /// The iCloud container identifier (`specs/architecture.md` §13).
    public static let containerIdentifier = "iCloud.com.marcduerst.mina"

    /// The development folder used when iCloud is not available or not wanted.
    public static var developmentFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "Mina/dev", directoryHint: .isDirectory)
    }

    /// Resolves the data root: a `--data-root=<path>` argument, then a folder set in the settings, then the iCloud
    /// container, then the development folder. Call off the main actor: the iCloud lookup can block.
    public static func resolve(
        arguments: [String] = CommandLine.arguments, defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) -> DataRoot {
        if let argument = arguments.first(where: { $0.hasPrefix("--data-root=") }) {
            let path = (String(argument.dropFirst("--data-root=".count)) as NSString).expandingTildeInPath
            return DataRoot(url: URL(filePath: path, directoryHint: .isDirectory), kind: .folder)
        }
        if let path = defaults.string(forKey: folderDefaultsKey), !path.isEmpty {
            return DataRoot(url: URL(filePath: path, directoryHint: .isDirectory), kind: .folder)
        }
        if !defaults.bool(forKey: preferFolderDefaultsKey),
            let container = fileManager.url(forUbiquityContainerIdentifier: containerIdentifier)
        {
            return DataRoot(url: container.appending(path: "Documents", directoryHint: .isDirectory), kind: .iCloud)
        }
        return DataRoot(url: developmentFolder, kind: .folder)
    }

    /// The iCloud container found on the last launch, if it is still there: lets the iPhone show the last state at
    /// once, while the iCloud lookup (it can take seconds) runs.
    public static func lastICloud(defaults: UserDefaults = .standard) -> DataRoot? {
        guard let path = defaults.string(forKey: lastICloudDefaultsKey),
            FileManager.default.fileExists(atPath: path)
        else { return nil }
        return DataRoot(url: URL(filePath: path, directoryHint: .isDirectory), kind: .iCloud)
    }

    /// Remembers an iCloud root for `lastICloud`; any other root forgets it.
    public func remember(defaults: UserDefaults = .standard) {
        defaults.set(kind == .iCloud ? url.path : nil, forKey: Self.lastICloudDefaultsKey)
    }

    static let lastICloudDefaultsKey = "dataRootLastICloud"

    /// Settings key of a data folder chosen by the user.
    public static let folderDefaultsKey = "dataRootFolder"
    /// Settings key that ignores iCloud (development).
    public static let preferFolderDefaultsKey = "dataRootPreferFolder"
}
