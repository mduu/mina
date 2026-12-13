import Foundation
import Testing

@testable import Platform

struct ICloudPlaceholderTests {
    @Test func stubNamesItsFile() {
        let folder = URL(filePath: "/c/contexts")
        #expect(
            ICloudPlaceholder.realURL(folder.appending(path: ".team-k2.md.icloud"))?.lastPathComponent == "team-k2.md")
        #expect(ICloudPlaceholder.realURL(folder.appending(path: "team-k2.md")) == nil)
        #expect(ICloudPlaceholder.realURL(folder.appending(path: ".DS_Store")) == nil)
        #expect(ICloudPlaceholder.realURL(folder.appending(path: ".icloud")) == nil)
        #expect(ICloudPlaceholder.placeholder(for: folder.appending(path: "a.md")).lastPathComponent == ".a.md.icloud")
    }

    /// Regression: files iCloud had not downloaded yet (on the iPhone) were skipped as hidden files, so contexts,
    /// groups and list settings made on the Mac were missing there.
    @Test func listsFilesNotDownloadedYet() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["here.md", ".later.md.icloud", ".DS_Store"] {
            try Data().write(to: folder.appending(path: name))
        }
        let fileSystem = CoordinatedFileSystem()
        let names = try fileSystem.contents(of: folder).map(\.lastPathComponent).sorted()
        #expect(names == ["here.md", "later.md"])
        #expect(fileSystem.exists(folder.appending(path: "later.md")))
        #expect(!fileSystem.exists(folder.appending(path: "gone.md")))
    }
}
