import DesignSystem
import FeatureContext
import MinaCore
import SwiftUI

/// What the settings sheet edits.
enum SettingsTarget: Identifiable, Hashable {
    case list(ItemID)
    case group(ItemID)

    var id: String {
        switch self {
        case .list(let id): "list-\(id)"
        case .group(let id): "group-\(id)"
        }
    }
}

/// Settings of a list or a group: name and contexts (lists inherit the group's, specs/projectidea.md §5.2).
struct ListSettingsSheet: View {
    let model: AppModel
    let target: SettingsTarget
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $title).onSubmit(save)
                    if case .list(let id) = target, let list = model.snapshot.list(id), !model.snapshot.groups.isEmpty {
                        Picker("Group", selection: Binding(get: { list.group }, set: { model.move(list, to: $0) })) {
                            Text("No Group").tag(ItemID?.none)
                            ForEach(model.snapshot.groups) { Text($0.title).tag(ItemID?.some($0.id)) }
                        }
                        .help("Lists of a group inherit its contexts and Remote Control setting")
                    }
                }
                Section("Contexts") { contexts }
                Section("Sessions") { remoteControl }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Done") {
                    save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 460, height: 480)
        .onAppear { title = currentTitle }
    }

    @ViewBuilder private var remoteControl: some View {
        let help = String(
            localized:
                "Start the sessions of its tasks with Claude Code's Remote Control, to follow them in the Claude app")
        switch target {
        case .list(let id):
            if let list = model.snapshot.list(id) {
                InheritedBoolPicker(
                    "Remote Control", value: list.remoteControl,
                    inherited: model.snapshot.remoteControl(inheritedBy: list),
                    help: help
                ) { value in
                    var updated = list
                    updated.remoteControl = value
                    model.update(updated)
                }
            }
        case .group(let id):
            if let group = model.snapshot.group(id) {
                InheritedBoolPicker(
                    "Remote Control", value: group.remoteControl,
                    inherited: .resolve(
                        task: nil, list: nil, group: nil, settings: model.snapshot.remoteControl, standard: false),
                    help: help
                ) { value in
                    var updated = group
                    updated.remoteControl = value
                    model.update(updated)
                }
            }
        }
    }

    @ViewBuilder private var contexts: some View {
        switch target {
        case .list(let id):
            if let list = model.snapshot.list(id) {
                let effective = model.snapshot.effectiveContexts(of: .list(id))
                let hostLine = model.hostLine(effective)
                EffectiveContextsView(
                    entries: model.snapshot.contextEntries(effective), available: model.snapshot.contextChoices,
                    host: hostLine.host,
                    hostConflict: hostLine.conflict,
                    onAdd: { model.setContexts(list.contexts.adding($0), of: list) },
                    onRemove: { model.setContexts(list.contexts.removing($0), of: list) })
                Text("Tasks of this list inherit these contexts.").font(.caption).foregroundStyle(.secondary)
            }
        case .group(let id):
            if let group = model.snapshot.group(id) {
                EffectiveContextsView(
                    entries: model.snapshot.contextEntries(
                        group.contexts.map { ContextResolver.Effective(id: $0, origin: .group) }),
                    available: model.snapshot.contextChoices,
                    onAdd: { contextID in
                        var updated = group
                        if !updated.contexts.contains(contextID) { updated.contexts.append(contextID) }
                        model.update(updated)
                    },
                    onRemove: { contextID in
                        var updated = group
                        updated.contexts.removeAll { $0 == contextID }
                        model.update(updated)
                    })
                Text("Every list of this group inherits these contexts.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var currentTitle: String {
        switch target {
        case .list(let id): model.snapshot.list(id)?.title ?? ""
        case .group(let id): model.snapshot.group(id)?.title ?? ""
        }
    }

    private func save() {
        guard title != currentTitle else { return }
        switch target {
        case .list(let id):
            if let list = model.snapshot.list(id) { model.rename(list, to: title) }
        case .group(let id):
            if var group = model.snapshot.group(id), !title.trimmingCharacters(in: .whitespaces).isEmpty {
                group.title = title.trimmingCharacters(in: .whitespaces)
                model.update(group)
            }
        }
    }
}
