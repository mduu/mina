import AppKit
import DesignSystem
import FeaturePlanning
import MinaCore
import SwiftUI

/// The floating window with the note of one meeting (specs/ux_design.md §2.1): above other windows and over
/// full-screen apps such as a video call; it remembers its position and size.
@MainActor
final class MeetingNoteWindow {
    private var panel: NSPanel?

    /// Shows the note of `noteID`, creating the panel on first use.
    func show(noteID: ItemID, model: AppModel) {
        let root = MeetingNotePanelContent(model: model, noteID: noteID) { [weak self] in self?.close() }
            .minaTheme(model.theme)
        if let panel {
            panel.contentView = NSHostingView(rootView: root)
            panel.orderFrontRegardless()
            return
        }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 560),
            styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel], backing: .buffered,
            defer: false)
        panel.title = String(localized: "Meeting Note")
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.setFrameAutosaveName("MinaMeetingNote")
        if panel.frame.origin == .zero { panel.center() }
        panel.contentView = NSHostingView(rootView: root)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func close() {
        panel?.orderOut(nil)
    }
}

/// The panel's content: the live note from the snapshot.
private struct MeetingNotePanelContent: View {
    let model: AppModel
    let noteID: ItemID
    let onClose: () -> Void

    var body: some View {
        if let note = model.snapshot.task(noteID) {
            MeetingNoteEditor(
                note: note, event: model.event(for: note),
                onChange: { body in
                    var updated = note
                    updated.body = body
                    model.update(updated)
                },
                onFinish: {
                    model.finishMeetingNote(note)
                    onClose()
                })
        } else {
            ContentUnavailableView("Note not found", systemImage: "note.text")
        }
    }
}
