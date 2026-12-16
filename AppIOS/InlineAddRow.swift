import DesignSystem
import SwiftUI

/// "New List", "New Group" on the home's deep background: a tap turns the label into a field that takes the focus at
/// once (the keyboard comes up) with a readable placeholder; it goes away again when it loses the focus empty.
struct InlineAddRow: View {
    let label: String
    let placeholder: String
    /// Called when the field closes (added or left empty), for a row shown only while adding.
    var onEnd: (() -> Void)?
    let onAdd: (String) -> Void
    @State private var adding: Bool
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.minaPalette) private var palette

    var body: some View {
        if adding {
            HStack(spacing: 12) {
                Image(systemName: "plus").foregroundStyle(palette.sbDot1).frame(width: 22)
                TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(palette.sbText2))
                    .foregroundStyle(palette.sbText)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(add)
            }
            .padding(.vertical, 10).padding(.horizontal, 4)
            // Set after the field is in the hierarchy: on appear it is often too early and no keyboard comes up.
            .task {
                await Task.yield()
                focused = true
            }
            .onChange(of: focused) { _, isFocused in
                if !isFocused, text.trimmingCharacters(in: .whitespaces).isEmpty { close() }
            }
        } else {
            Button {
                adding = true
            } label: {
                Label(label, systemImage: "plus").font(.body).foregroundStyle(palette.sbDot1)
                    .padding(.vertical, 10).padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func add() {
        let title = text.trimmingCharacters(in: .whitespaces)
        if !title.isEmpty { onAdd(title) }
        text = ""
        close()
    }

    private func close() {
        adding = false
        onEnd?()
    }

    init(
        label: String, placeholder: String, startsAdding: Bool = false, onEnd: (() -> Void)? = nil,
        onAdd: @escaping (String) -> Void
    ) {
        self.label = label
        self.placeholder = placeholder
        self.onEnd = onEnd
        self.onAdd = onAdd
        _adding = State(initialValue: startsAdding)
    }
}

/// "New List" on the left and "New Group" on the right, on one line: a tap turns the line into the field for it.
struct AddListOrGroupRow: View {
    let onAddList: (String) -> Void
    let onAddGroup: (String) -> Void
    @State private var adding: Kind?
    @Environment(\.minaPalette) private var palette

    private enum Kind { case list, group }

    var body: some View {
        switch adding {
        case .list:
            InlineAddRow(
                label: String(localized: "New List"), placeholder: String(localized: "List name"), startsAdding: true,
                onEnd: { adding = nil }, onAdd: onAddList)
        case .group:
            InlineAddRow(
                label: String(localized: "New Group"), placeholder: String(localized: "Group name"),
                startsAdding: true, onEnd: { adding = nil }, onAdd: onAddGroup)
        case nil:
            HStack {
                button(String(localized: "New List"), .list)
                Spacer(minLength: 16)
                button(String(localized: "New Group"), .group)
            }
        }
    }

    private func button(_ title: String, _ kind: Kind) -> some View {
        Button {
            adding = kind
        } label: {
            Label(title, systemImage: "plus").font(.body).foregroundStyle(palette.sbDot1)
                .padding(.vertical, 10).padding(.horizontal, 4)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    VStack {
        AddListOrGroupRow(onAddList: { _ in }, onAddGroup: { _ in })
        InlineAddRow(label: "New List", placeholder: "List name") { _ in }
    }
    .padding()
    .background(MinaTheme.default.palette(for: .dark).sidebar)
}
