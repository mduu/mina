import MinaCore
import SwiftUI

/// ⌘K: finds tasks and lists by title and opens them (specs/ux_design.md §2).
struct CommandPalette: View {
    @Bindable var model: AppModel
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    private struct Hit: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        let open: () -> Void
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find tasks and lists", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { open(hits.indices.contains(highlighted) ? hits[highlighted] : hits.first) }
                    .onKeyPress(.downArrow) {
                        highlighted = min(highlighted + 1, max(hits.count - 1, 0)); return .handled
                    }
                    .onKeyPress(.upArrow) {
                        highlighted = max(highlighted - 1, 0); return .handled
                    }
                    .onChange(of: query) { highlighted = 0 }
            }
            .padding(14)
            Divider()
            if hits.isEmpty {
                Text(query.isEmpty ? "Type to search tasks and lists." : "Nothing found.")
                    .foregroundStyle(.secondary).padding(20).frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                            Button {
                                open(hit)
                            } label: {
                                HStack {
                                    Image(systemName: hit.symbol).frame(width: 20).foregroundStyle(.secondary)
                                    Text(hit.title).lineLimit(1)
                                    Spacer()
                                    Text(hit.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(
                                    index == highlighted ? Color.accentColor.opacity(0.18) : .clear,
                                    in: .rect(cornerRadius: 7)
                                )
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 360)
            }
        }
        .frame(width: 560)
        .onAppear { focused = true }
        .onExitCommand { model.showsCommandPalette = false }
    }

    private var hits: [Hit] {
        let words = query.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        func matches(_ text: String) -> Bool { words.allSatisfy { text.lowercased().contains($0) } }
        let names = model.listNames
        let lists = model.snapshot.lists.filter { matches($0.title) }.map { list in
            Hit(
                id: "l" + list.id.rawValue, title: list.title, detail: String(localized: "List"), symbol: "list.bullet"
            ) {
                model.selection = .list(list.id)
            }
        }
        let tasks = model.snapshot.allTasks.filter { matches($0.title) }
            .sorted { ($0.isDone ? 1 : 0, $0.title) < ($1.isDone ? 1 : 0, $1.title) }
            .prefix(40)
            .map { task in
                Hit(
                    id: "t" + task.id.rawValue, title: task.title, detail: names[task.id] ?? "",
                    symbol: task.isDone ? "checkmark.circle" : "circle"
                ) { model.reveal(task.id) }
            }
        return lists + tasks
    }

    private func open(_ hit: Hit?) {
        guard let hit else { return }
        hit.open()
        model.showsCommandPalette = false
    }
}
