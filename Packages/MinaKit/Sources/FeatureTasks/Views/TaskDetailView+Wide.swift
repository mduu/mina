import DesignSystem
import SwiftUI

/// The left column of the wide detail: title and notes over the column's whole width.
extension TaskDetailView {
    @ViewBuilder var wideNotesColumn: some View {
        #if os(macOS)
            // A grouped Form on macOS keeps its rows at a reading width and centres them, which leaves half of a wide
            // column empty; the notes are the one part that profits from the width.
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    DetailCard { headerContent }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Notes").font(.headline).padding(.leading, 10)
                        DetailCard { notesContent(minHeight: 320) }
                    }
                }
                .padding(20)
            }
        #else
            Form {
                headerSection
                runSection
                notesSection(minHeight: 320)
            }
            .formStyle(.grouped)
        #endif
    }
}

/// A rounded group like a grouped Form's section, filled with the system's fill so it matches the Form beside it.
private struct DetailCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quinary, in: RoundedRectangle(cornerRadius: 8))
    }
}
