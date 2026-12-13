import SwiftUI

/// A sidebar row's label whose symbol takes the theme's sidebar colour. macOS would otherwise tint sidebar symbols
/// with the app's accent colour, which is too dark on the dark sidebar of light appearance.
public struct SidebarLabel: View {
    let title: Text
    let systemImage: String
    @Environment(\.minaPalette) private var palette
    /// Increased on the selected row of the focused sidebar, which is filled with the accent colour: the symbol in
    /// the sidebar colour would vanish on it.
    @Environment(\.backgroundProminence) private var prominence

    /// A label with a localized title (a literal is looked up in the app's String Catalog).
    public init(_ title: LocalizedStringResource, systemImage: String) {
        self.title = Text(title)
        self.systemImage = systemImage
    }

    /// A label with a title shown as is, such as a list's name.
    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, systemImage: String) {
        self.title = Text(title)
        self.systemImage = systemImage
    }

    public var body: some View {
        Label {
            title.foregroundStyle(palette.sbText)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(prominence == .increased ? palette.sbText : palette.sbDot1)
        }
    }
}
