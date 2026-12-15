import Foundation

/// The files only this Mac writes in the container (`specs/file_formats.md` §9): its sessions' status, its
/// automation runs and its host file. Changes there need no reload; proposals in its folder do (another device may
/// decide them).
public enum OwnWrites {
    public static func isOwn(_ path: String, root: URL, hostID: String) -> Bool {
        let folder = ContainerLayout(root: root).hostFolder(hostID).resolvingSymlinksInPath().path
        let changed = URL(filePath: path).resolvingSymlinksInPath().path
        guard changed.hasPrefix(folder + "/") else { return false }
        let inside = changed.dropFirst(folder.count + 1)
        return inside == "host.md" || inside.hasPrefix("status/") || inside.hasPrefix("runs/") || inside == "status"
            || inside == "runs"
    }
}
