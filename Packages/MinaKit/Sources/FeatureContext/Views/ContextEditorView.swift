import DesignSystem
import MinaCore
import SwiftUI

/// A host a context can name.
public struct HostChoice: Identifiable, Hashable, Sendable {
    /// The host id (`hosts/<id>/host.md`).
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Edits one context (`specs/file_formats.md` §6): host and what may run, repositories, knowledge, documents, notes.
/// Pure: the context in, every change out through `onChange`; files are picked by the container.
public struct ContextEditorView: View {
    let context: ContextItem
    let topics: [KnowledgeTopic]
    let hosts: [HostChoice]
    let onChange: (ContextItem) -> Void
    let onAddLocalRepository: () -> Void
    let onAddDocument: () -> Void
    let onDelete: () -> Void

    @Environment(\.minaPalette) private var palette
    @State private var name = ""
    @State private var toolsText = ""
    @State private var mcpText = ""
    @State private var limitText = ""
    @State private var notes = ""
    @State private var newRepository = ""

    public init(
        context: ContextItem, topics: [KnowledgeTopic], hosts: [HostChoice], onChange: @escaping (ContextItem) -> Void,
        onAddLocalRepository: @escaping () -> Void, onAddDocument: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.context = context
        self.topics = topics
        self.hosts = hosts
        self.onChange = onChange
        self.onAddLocalRepository = onAddLocalRepository
        self.onAddDocument = onAddDocument
        self.onDelete = onDelete
    }

    public var body: some View {
        Form {
            Section {
                TextField("Name", text: $name, prompt: Text("Name"))
                    .labelsHidden()
                    .font(.title2.weight(.semibold))
                    .textFieldStyle(.plain)
                    .onSubmit(commitName)
            }
            runSection
            repositoriesSection
            knowledgeSection
            documentsSection
            Section("Notes") {
                MarkdownEditor(text: $notes)
                    .frame(minHeight: 100)
                    .onChange(of: notes) { _, value in
                        if value != context.body { change { $0.body = value } }
                    }
                caption("Markdown. Every session of this context gets these notes.")
            }
            Section {
                Button("Delete Context", role: .destructive, action: onDelete)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: syncFields)
        .onChange(of: context) { old, new in
            if old.id != new.id {
                syncFields()
                return
            }
            if name == old.name { name = new.name }
            if notes == old.body { notes = new.body }
            if ContextEditing.lines(toolsText) == old.run.tools { toolsText = new.run.tools.joined(separator: "\n") }
            if ContextEditing.lines(mcpText) == old.run.mcp { mcpText = new.run.mcp.joined(separator: "\n") }
            if Int(limitText) == old.run.limitMinutes { limitText = new.run.limitMinutes.map(String.init) ?? "" }
        }
        .onDisappear(perform: commitName)
    }

    // MARK: Sections

    private var runSection: some View {
        Section("Host") {
            Picker("Host", selection: binding(\.host)) {
                Text("No host").tag(String?.none)
                ForEach(hosts) { host in Text(host.name).tag(String?.some(host.id)) }
                if let host = context.host, !hosts.contains(where: { $0.id == host }) {
                    Text("Unknown host (\(host))").tag(String?.some(host))
                }
            }
            Toggle("Allow tasks to run on this host", isOn: binding(\.run.allowed))
                .disabled(context.host == nil)
                .help(context.host == nil ? "Choose a host first" : "Tasks of this context may run on its host")
            if context.run.allowed {
                LabeledContent("Tools") {
                    VStack(alignment: .trailing, spacing: 4) {
                        lineEditor($toolsText) { tools in change { $0.run.tools = tools } }
                        caption("One per line, in Claude Code's permission syntax, e.g. Bash(git *).")
                    }
                }
                LabeledContent("MCP servers") {
                    VStack(alignment: .trailing, spacing: 4) {
                        lineEditor($mcpText) { servers in change { $0.run.mcp = servers } }
                        caption("One per line, by the names the host lists. Mina's own server is always included.")
                    }
                }
                LabeledContent("Time limit") {
                    HStack {
                        TextField("none", text: $limitText)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80)
                            .onSubmit(commitLimit)
                        Text("minutes").foregroundStyle(palette.text2)
                    }
                    .help("How long an automation run of this context may take")
                }
            }
        }
    }

    private var repositoriesSection: some View {
        Section("Repositories") {
            ForEach(context.repositories) { repository in
                HStack {
                    Button {
                        change { $0.repositories = ContextEditing.togglingWorking(repository.id, in: $0.repositories) }
                    } label: {
                        Image(systemName: repository.working ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(repository.working ? palette.primary : palette.text2)
                    .help(
                        repository.working
                            ? "The working repository: sessions get their worktree from it. Click to clear."
                            : "Make this the working repository")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(repository.displayName).foregroundStyle(palette.text)
                        Text(repository.github != nil ? "GitHub" : (repository.path ?? ""))
                            .font(.caption)
                            .foregroundStyle(palette.text2)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    removeButton("Remove the repository") {
                        change { $0.repositories.removeAll { $0.id == repository.id } }
                    }
                }
            }
            HStack {
                TextField("Add GitHub repository", text: $newRepository, prompt: Text("owner/repo or GitHub URL"))
                    .labelsHidden()
                    .onSubmit(addGitHubRepository)
                Button("Add", action: addGitHubRepository)
                    .disabled(GitHubRepository.parse(newRepository) == nil)
                    .help("Add the GitHub repository; each host maps it to its own clone")
            }
            if !newRepository.trimmingCharacters(in: .whitespaces).isEmpty, GitHubRepository.parse(newRepository) == nil
            {
                caption("Enter owner/repo or a github.com URL.")
            }
            Button("Add Folder…", action: onAddLocalRepository)
                .help("Add a local repository; it is only available on this context's host")
            caption("The checked repository is the working one: sessions get their worktree from it.")
        }
    }

    private var knowledgeSection: some View {
        ContextKnowledgeSection(knowledge: context.knowledge, topics: topics) { ids in change { $0.knowledge = ids } }
    }

    private var documentsSection: some View {
        Section("Documents") {
            ForEach(context.documents, id: \.self) { path in
                HStack {
                    Image(systemName: "doc").foregroundStyle(palette.text2)
                    Text(path).lineLimit(1).truncationMode(.middle).foregroundStyle(palette.text)
                    Spacer()
                    removeButton("Remove the document") { change { $0.documents.removeAll { $0 == path } } }
                }
            }
            Button("Add Document…", action: onAddDocument)
                .help("Reference a document on this context's host; it is never copied")
        }
    }

    // MARK: Pieces

    private func caption(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(palette.text2)
    }

    private func removeButton(_ help: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.text2)
        .help(help)
    }

    private func lineEditor(_ text: Binding<String>, commit: @escaping ([String]) -> Void) -> some View {
        TextEditor(text: text)
            .font(.body.monospaced())
            .frame(minWidth: 200, minHeight: 52)
            .scrollContentBackground(.hidden)
            .onChange(of: text.wrappedValue) { _, value in commit(ContextEditing.lines(value)) }
    }

    // MARK: Helpers

    private func binding<Value>(_ keyPath: WritableKeyPath<ContextItem, Value>) -> Binding<Value> {
        Binding(get: { context[keyPath: keyPath] }, set: { value in change { $0[keyPath: keyPath] = value } })
    }

    private func change(_ edit: (inout ContextItem) -> Void) {
        var updated = context
        edit(&updated)
        if updated != context { onChange(updated) }
    }

    private func commitName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != context.name else { return }
        change { $0.name = trimmed }
    }

    private func commitLimit() {
        let trimmed = limitText.trimmingCharacters(in: .whitespaces)
        let minutes = Int(trimmed).flatMap { $0 > 0 ? $0 : nil }
        if minutes == nil { limitText = "" }
        change { $0.run.limitMinutes = minutes }
    }

    private func addGitHubRepository() {
        guard let github = GitHubRepository.parse(newRepository) else { return }
        change { $0.repositories = ContextEditing.adding(RepositoryRef(github: github), to: $0.repositories) }
        newRepository = ""
    }

    private func syncFields() {
        name = context.name
        notes = context.body
        toolsText = context.run.tools.joined(separator: "\n")
        mcpText = context.run.mcp.joined(separator: "\n")
        limitText = context.run.limitMinutes.map(String.init) ?? ""
        newRepository = ""
    }
}

#Preview("Context") {
    ContextEditorView(
        context: ContextFixtures.team, topics: [ContextFixtures.payments, ContextFixtures.feed],
        hosts: ContextFixtures.hosts, onChange: { _ in }, onAddLocalRepository: {}, onAddDocument: {}, onDelete: {}
    )
    .frame(width: 480, height: 900)
}

#Preview("New context") {
    ContextEditorView(
        context: ContextFixtures.personal, topics: [], hosts: ContextFixtures.hosts, onChange: { _ in },
        onAddLocalRepository: {}, onAddDocument: {}, onDelete: {}
    )
    .frame(width: 480, height: 700)
}
