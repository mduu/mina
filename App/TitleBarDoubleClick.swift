import AppKit

/// A double-click in a window's title bar does what the user chose in *Desktop & Dock* (zoom or minimize), also over
/// the list and detail columns: there SwiftUI's split view toolbar takes the click and AppKit never sees it as a
/// double-click in the title bar. Clicks on controls in the toolbar stay theirs.
@MainActor
enum TitleBarDoubleClick {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard event.clickCount == 2, let window = event.window, isInTitleBar(event, of: window) else {
                return event
            }
            perform(on: window)
            // Taken: where AppKit would also see it (above the sidebar), it would undo the zoom.
            return nil
        }
    }

    private static func isInTitleBar(_ event: NSEvent, of window: NSWindow) -> Bool {
        guard window.styleMask.contains(.titled), !window.styleMask.contains(.fullScreen),
            event.locationInWindow.y > window.contentLayoutRect.maxY,
            let frameView = window.contentView?.superview
        else { return false }
        var view = frameView.hitTest(frameView.convert(event.locationInWindow, from: nil))
        while let current = view {
            if current is NSControl || NSStringFromClass(type(of: current)).contains("ItemViewer") { return false }
            view = current.superview
        }
        return true
    }

    /// The action of *Double-click a window's title bar to*: Maximize (zoom, the default), Minimize or nothing.
    private static func perform(on window: NSWindow) {
        let defaults = UserDefaults.standard
        switch defaults.string(forKey: "AppleActionOnDoubleClick") {
        case "None": return
        case "Minimize": window.performMiniaturize(nil)
        case "Maximize": window.performZoom(nil)
        default:
            if defaults.bool(forKey: "AppleMiniaturizeOnDoubleClick") {
                window.performMiniaturize(nil)
            } else {
                window.performZoom(nil)
            }
        }
    }
}
