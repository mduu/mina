import Foundation

/// File access for the container, behind a protocol so services can be tested in temporary folders.
///
/// Implementations coordinate with iCloud (`NSFileCoordinator`) and never run on the main actor.
public protocol FileSystem: Sendable {
    func read(_ url: URL) throws -> Data
    /// Writes atomically, creating missing folders.
    func write(_ data: Data, to url: URL) throws
    func remove(_ url: URL) throws
    func exists(_ url: URL) -> Bool
    func isDirectory(_ url: URL) -> Bool
    /// The entries of a folder, without hidden files; empty if the folder does not exist. Files iCloud has not
    /// downloaded yet are listed by their real name (see `ICloudPlaceholder`).
    func contents(of directory: URL) throws -> [URL]
    func createDirectory(_ url: URL) throws
}

/// The real file system, with file coordination so iCloud sees consistent files.
public struct CoordinatedFileSystem: FileSystem {
    public init() {}

    public func read(_ url: URL) throws -> Data {
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        var coordinationError: NSError?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
            result = Result { try Data(contentsOf: url) }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    public func write(_ data: Data, to url: URL) throws {
        try createDirectory(url.deletingLastPathComponent())
        var result: Result<Void, Error> = .success(())
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url, options: .forReplacing, error: &coordinationError
        ) { url in
            result = Result { try data.write(to: url, options: .atomic) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    public func remove(_ url: URL) throws {
        var result: Result<Void, Error> = .success(())
        var coordinationError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url, options: .forDeleting, error: &coordinationError
        ) { url in
            result = Result { try FileManager.default.removeItem(at: url) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

}

/// Listing and checks shared by both file systems; they read no file contents, so they need no coordination.
extension FileSystem {
    public func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
            || FileManager.default.fileExists(atPath: ICloudPlaceholder.placeholder(for: url).path)
    }

    public func isDirectory(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    public func contents(of directory: URL) throws -> [URL] {
        guard isDirectory(directory) else { return [] }
        let entries = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey])
        let placeholders = entries.compactMap(ICloudPlaceholder.realURL)
        // A coordinated read downloads the file too; starting now fetches them all at once, not one by one.
        for url in placeholders { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        let visible = entries.filter { !$0.lastPathComponent.hasPrefix(".") }
        let names = Set(visible.map(\.lastPathComponent))
        return visible + placeholders.filter { !names.contains($0.lastPathComponent) }
    }

    public func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}

/// Reads what is on this device right now, without waiting for iCloud: shows the last state at once on launch,
/// before the coordinated read brings it up to date. Read only: writing goes through `CoordinatedFileSystem`.
public struct LocalSnapshotFileSystem: FileSystem {
    public init() {}

    public func read(_ url: URL) throws -> Data { try Data(contentsOf: url) }

    public func write(_ data: Data, to url: URL) throws { throw CocoaError(.featureUnsupported) }

    public func remove(_ url: URL) throws { throw CocoaError(.featureUnsupported) }
}

/// A file iCloud knows but has not downloaded yet: on iOS (and on a Mac that optimizes storage) it shows as a hidden
/// `.<name>.icloud` stub beside where the file will be. Skipping hidden files would hide it from Mina altogether.
public enum ICloudPlaceholder {
    /// The file a stub stands for, or nil if `url` is no stub.
    public static func realURL(_ url: URL) -> URL? {
        let name = url.lastPathComponent
        guard name.hasPrefix("."), name.hasSuffix(".icloud"), name.count > ".icloud".count + 1 else { return nil }
        let real = String(name.dropFirst().dropLast(".icloud".count))
        return url.deletingLastPathComponent().appending(path: real)
    }

    /// The stub's place for a file.
    public static func placeholder(for url: URL) -> URL {
        url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).icloud")
    }
}
