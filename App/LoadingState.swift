/// How far Mina's launch got (shown at the foot of the sidebar until the container is read).
enum LoadingState: Equatable {
    /// Nothing read yet.
    case starting
    /// This Mac's last copy is shown; the coordinated read with iCloud is still running.
    case updating
    /// The container is read.
    case ready
}
