import DesignSystem
import FeaturePlanning
import FeatureSessions
import MinaCore
import ServiceManagement
import SwiftUI

/// Mina's settings, one tab per topic, each a grouped form.
struct SettingsView: View {
    let model: AppModel
    @State private var claude = ClaudeConnectionModel()
    @AppStorage(AppearanceSetting.storageKey) private var appearance = AppearanceSetting.auto

    var body: some View {
        TabView {
            form { general }.tabItem { Label("General", systemImage: "gearshape") }
            form { sessions }.tabItem { Label("Sessions", systemImage: "terminal") }
            form { automations }.tabItem { Label("Automations", systemImage: "clock.arrow.2.circlepath") }
            BriefingSettingsView(model: model).tabItem { Label("Briefing", systemImage: "sun.max") }
            ScrollView {
                CalendarSettingsView(
                    calendars: model.calendars, groups: model.snapshot.groups, mine: model.activeCalendarIDs,
                    groupOf: model.calendarGroups, accessGranted: model.calendarAccess == .granted,
                    onRequestAccess: { Task { await model.requestCalendarAccess() } },
                    onToggle: { model.setCalendar($0, mine: $1) }, onGroup: { model.setCalendar($0, group: $1) }
                )
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .tabItem { Label("Calendars", systemImage: "calendar") }
        }
        .frame(width: 540, height: 480)
    }

    private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form { content() }.formStyle(.grouped)
    }

    @ViewBuilder private var general: some View {
        Section("Appearance") {
            Picker("Theme", selection: Binding(get: { model.theme }, set: { model.setTheme($0) })) {
                ForEach(MinaTheme.allCases) { theme in Text(theme.displayName).tag(theme) }
            }
            .pickerStyle(.radioGroup)
            Picker("Appearance", selection: $appearance) {
                ForEach(AppearanceSetting.allCases) { setting in Text(setting.title).tag(setting) }
            }
            .pickerStyle(.segmented)
            .onChange(of: appearance) { AppearanceSetting.apply(appearance) }
        }
        Section("Quick capture") {
            Text("⌃⌥Space from anywhere, or the menu bar item.").foregroundStyle(.secondary)
        }
        Section("Personal context") {
            if model.snapshot.contexts.isEmpty {
                Text(
                    """
                    Create a context (for example “Me”: your role, tools and tone) under Contexts; \
                    it can then apply to everything.
                    """
                )
                .font(.caption).foregroundStyle(.secondary)
            }
            if !model.snapshot.contexts.isEmpty {
                // One menu, not a row per context: the list of contexts grows long.
                Picker("Context", selection: personalContextSelection) {
                    Text("None").tag("")
                    if model.snapshot.personalContexts.count > 1 {
                        // Several, set in mina.md by hand: shown as they are until one is picked here.
                        Text(personalContextNames).tag(Self.severalContexts)
                    }
                    ForEach(model.snapshot.contexts) { context in
                        Text(context.name).tag(context.id.rawValue)
                    }
                }
            }
            Text("Every list and task inherits it; a list or task can remove it.").font(.caption)
                .foregroundStyle(.secondary)
        }
        UpdateSettingsSection()
    }

    private static let severalContexts = "several"

    private var personalContextSelection: Binding<String> {
        Binding(
            get: {
                let ids = model.snapshot.personalContexts
                return ids.count > 1 ? Self.severalContexts : ids.first?.rawValue ?? ""
            },
            set: { value in
                guard value != Self.severalContexts else { return }
                model.setPersonalContexts(ItemID(value).map { [$0] } ?? [])
            })
    }

    private var personalContextNames: String {
        model.snapshot.personalContexts.compactMap { id in model.snapshot.contexts.first { $0.id == id }?.name }
            .joined(separator: ", ")
    }

    @ViewBuilder private var sessions: some View {
        TerminalSettingsView()
        Section("Remote Control") {
            Toggle(
                "Start sessions with Remote Control",
                isOn: Binding(get: { model.snapshot.remoteControl ?? false }, set: { model.setRemoteControl($0) }))
            Text("Follow and answer sessions in the Claude app. Groups, lists and tasks can say otherwise.")
                .font(.caption).foregroundStyle(.secondary)
        }
        claudeSection
        WorktreeSettingsSection(model: model)
    }

    /// Mina's tools and skills in sessions started outside Mina.
    private var claudeSection: some View {
        Section("Sessions outside Mina") {
            LabeledContent("Mina's tools") {
                Text(claude.isRegistered ? "Connected" : "Not connected")
                    .foregroundStyle(claude.isRegistered ? .primary : .secondary)
            }
            LabeledContent("Skills") {
                Text(claude.skillsInstalled ? "/mina-start, /mina-link, /mina-task" : "Not installed")
                    .foregroundStyle(claude.skillsInstalled ? .primary : .secondary)
            }
            HStack {
                Button(claude.isRegistered ? "Connect Again" : "Connect Claude Code") {
                    if let root = model.dataRoot, let host = model.host {
                        claude.connect(dataRoot: root.url, hostID: host.id)
                    }
                }
                .disabled(claude.isWorking || claude.cli == nil || model.dataRoot == nil || model.host == nil)
                .help("Adds Mina's tools to Claude Code for all your projects and the skills to ~/.claude/skills")
                if claude.isWorking { ProgressView().controlSize(.small) }
            }
            Text(
                claude.cli == nil
                    ? "Only an installed Mina can connect Claude Code (a build from Xcode has no command line tool)."
                    : """
                    Then, in any Claude Code session: /mina-start links it to a new task with a context, /mina-link \
                    to an existing task, /mina-task keeps a conclusion as a new task.
                    """
            )
            .font(.caption).foregroundStyle(.secondary)
            if let message = claude.message {
                Text(message).font(.caption)
            }
        }
        .onAppear { claude.refresh() }
    }

    @ViewBuilder private var automations: some View {
        Section("Background") {
            Toggle(
                "Run automations while Mina is closed",
                isOn: Binding(
                    get: {
                        model.helperServesThisRoot
                            && (model.helperStatus == .enabled || model.helperStatus == .requiresApproval)
                    },
                    set: { model.setHelper(on: $0) })
            )
            .disabled(!model.helperServesThisRoot)
            Text(
                model.helperServesThisRoot
                    ? model.helperStatusText
                    : String(
                        localized:
                            "This window uses another data folder; Mina schedules its automations while it is open.")
            )
            .font(.caption).foregroundStyle(.secondary)
            if model.helperStatus == .requiresApproval {
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
            }
            Picker(
                "Keep runs",
                selection: Binding(get: { model.snapshot.runRetentionDays }, set: { model.setRunRetention($0) })
            ) {
                Text("1 week").tag(7)
                Text("14 days").tag(14)
                Text("30 days").tag(30)
                Text("3 months").tag(90)
                Text("1 year").tag(365)
                Text("Forever").tag(0)
                // A value set by hand in mina.md shows as it is.
                let days = model.snapshot.runRetentionDays
                if ![7, 14, 30, 90, 365, 0].contains(days) {
                    Text("\(days) days").tag(days)
                }
            }
            .help("Each Mac deletes its older automation runs; the latest run of every automation stays")
        }
    }
}
