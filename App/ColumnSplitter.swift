import DesignSystem
import SwiftUI

/// A divider between two columns that the user drags to resize the column before (`edge: .leading`) or after it
/// (`edge: .trailing`). The width stays within `range` and is kept by the caller (usually `@AppStorage`).
struct ColumnSplitter: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let edge: HorizontalEdge
    @State private var start: Double?
    @Environment(\.minaPalette) private var palette

    var body: some View {
        Rectangle()
            .fill(palette.line)
            .frame(width: 1)
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let origin = start ?? width
                        start = origin
                        let delta = edge == .leading ? drag.translation.width : -drag.translation.width
                        width = min(max(origin + delta, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in start = nil }
            )
            .padding(.horizontal, -3)
            .accessibilityHidden(true)
    }
}
