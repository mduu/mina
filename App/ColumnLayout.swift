import SwiftUI

/// The columns whose widths are remembered (per screen setup, see `DisplaySetupMonitor`).
///
/// `NavigationSplitView` and `.inspector` don't persist column widths, so each column reports its width
/// and the stored value becomes the column's ideal width when the columns are built (at launch and after a
/// screen change). Feeding the values back while dragging would fight the split view.
enum ColumnLayout {
    enum Column: String, CaseIterable {
        /// The sidebar, a list of tasks (or contexts, knowledge, automations …), *Today* with its meetings, and
        /// the meetings column inside *Today*.
        case sidebar, list, today, meetings

        var range: ClosedRange<CGFloat> {
            switch self {
            case .sidebar: 200...360
            case .list: 300...640
            case .today: 500...1600
            case .meetings: 200...520
            }
        }

        var defaultWidth: CGFloat {
            switch self {
            case .sidebar: 240
            case .list: 420
            // Meetings and a tasks column wide enough for titles on one line.
            case .today: 780
            case .meetings: 280
            }
        }

        var memoryName: String { "columnWidth.\(rawValue)" }
    }
}

extension View {
    /// Column width that is stable while content changes and remembered per screen setup.
    ///
    /// The content can neither widen nor narrow the column (otherwise a refresh that changes a chip or a
    /// title makes the split view redistribute the columns); the limits come from the split view alone.
    ///
    /// `minHeight: 0` matters: a column whose minimum height follows its content (wrapping text in a pinned,
    /// non-scrolling area gets taller when narrower) made the split view re-layout endlessly — AppKit then
    /// aborted while zooming, or the window grew taller than the screen and no column could scroll.
    func rememberedColumn(_ column: ColumnLayout.Column, ideal: CGFloat) -> some View {
        frame(minWidth: 0, idealWidth: ideal, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .clipped()
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: { width in
                DisplaySetupMonitor.shared.saveWidth(width, for: column)
            }
    }

    /// The detail column: only decoupled from its content (it takes the remaining width).
    func stableColumn() -> some View {
        frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped()
    }
}

extension View {
    /// A list column (tasks, contexts, knowledge, automations, hosts, sessions): one remembered width for all.
    func listColumn() -> some View {
        let width = DisplaySetupMonitor.shared.width(.list)
        let range = ColumnLayout.Column.list.range
        return rememberedColumn(.list, ideal: width)
            .navigationSplitViewColumnWidth(min: range.lowerBound, ideal: width, max: range.upperBound)
    }
}
