import FeatureAutomations
import FeatureContext
import FeatureKnowledge
import FeaturePlanning
import FeatureTasks
import MinaCore
import SwiftUI

/// Detail panes of the knowledge and context screens, and the list of unreadable files.
extension RootView {
    @ViewBuilder var knowledgeDetail: some View {
        switch model.knowledgeSelection {
        case .topic(let id):
            if let topic = model.snapshot.topic(id) {
                TopicEditorView(topic: topic) { model.update($0) }.id(id)
            }
        case .page(let id, let fileName):
            if let page = model.snapshot.topic(id)?.pages.first(where: { $0.fileName == fileName }) {
                PageEditorView(
                    page: page, onChange: { model.update($0, in: id) }, onDelete: { model.deletePage(fileName, in: id) }
                )
                .id(fileName)
            }
        case .memory(let id, let fileName):
            if let entry = model.snapshot.topic(id)?.memory.first(where: { $0.fileName == fileName }) {
                MemoryEntryView(
                    entry: entry, sourceTitle: entry.source.flatMap(model.snapshot.task)?.title,
                    onDelete: { model.deleteMemory(fileName, in: id) })
            }
        case .proposals:
            ProposalListView(
                proposals: model.snapshot.proposals,
                topicTitle: { model.snapshot.topic($0)?.title ?? String(localized: "Unknown topic") },
                taskTitle: { model.snapshot.task($0)?.title }, onAccept: { model.accept($0, text: $1) },
                onDismiss: { model.dismiss($0) }, onOpenTask: { model.reveal($0) })
        case nil:
            ContentUnavailableView(
                "No page selected", systemImage: "books.vertical",
                description: Text("Select a topic or a page to edit it."))
        }
    }

    @ViewBuilder var contextDetail: some View {
        if let context = model.selectedContext {
            ContextEditorView(
                context: context, topics: model.snapshot.topics, hosts: model.hostChoices,
                onChange: { model.update($0) },
                onAddLocalRepository: { model.addLocalRepository(to: context) },
                onAddDocument: { model.addDocument(to: context) },
                onDelete: { model.deleteContext(context) }
            )
            .id(context.id)
        } else {
            ContentUnavailableView(
                "No context selected", systemImage: "square.stack.3d.up",
                description: Text("Select a context to edit its repositories, knowledge, notes and host."))
        }
    }

    var problemList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Files Mina can't read").font(.headline)
            Text("They stay untouched. Fix them in an editor; Mina picks up the change.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(model.snapshot.problems.keys.sorted { $0.path < $1.path }, id: \.self) { url in
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent).font(.callout.monospaced())
                    Text(model.snapshot.problems[url] ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
            }
        }
        .padding(16)
        .frame(width: 380, alignment: .leading)
    }

    @ViewBuilder var automationDetail: some View {
        if let automation = model.selectedAutomation {
            let effective = model.snapshot.effectiveContexts(of: automation)
            let hostLine = model.hostLine(effective)
            let target = RunTarget(
                effective: effective, contexts: model.snapshot.contextsByID, hostNames: model.hostNames)
            AutomationDetailView(
                automation: automation, runs: model.runs(of: automation.id),
                isRunning: model.isRunning(automation.id), hostWarning: target.isReady ? nil : target.message,
                onChange: { model.update($0) }, onRunNow: { model.runAutomation(automation) },
                onStop: { model.stopAutomation(automation) }, onContinue: { model.continueRun($0) },
                onDelete: { model.deleteAutomation(automation) },
                contextSection: {
                    EffectiveContextsView(
                        entries: model.snapshot.contextEntries(effective), available: model.snapshot.contextChoices,
                        host: hostLine.host, hostConflict: hostLine.conflict,
                        onAdd: { id in model.update(automation.with(contexts: automation.contexts.adding(id))) },
                        onRemove: { id in model.update(automation.with(contexts: automation.contexts.removing(id))) })
                }
            )
            .id(automation.id)
            .onAppear { model.markRead(automation: automation.id) }
            .onChange(of: model.runs(of: automation.id).first?.state) { model.markRead(automation: automation.id) }
        } else {
            ContentUnavailableView(
                "No automation selected", systemImage: "clock.arrow.2.circlepath",
                description: Text("Select an automation to see its trigger, prompt and runs."))
        }
    }

    static let sideColumnWidths: ClosedRange<Double> = 200...520

    private var todayMinimumWidth: CGFloat {
        todayWidth(side: Self.sideColumnWidths.lowerBound, meetings: 0)
    }

    /// The width last used with these screens, at least the meetings and the tasks at their minimum.
    private var todayIdealWidth: CGFloat {
        max(displays.width(.today), todayMinimumWidth)
    }

    /// Tasks at their minimum plus the meetings column if shown, at `side` or else its own width.
    private func todayWidth(side: Double, meetings: Double) -> CGFloat {
        var width = 300.0
        if model.calendarAccess == .granted { width += max(side, meetings) + 1 }
        return width
    }

    /// Today in columns: meetings and tasks with the briefing on top (specs/ux_design.md §2.1), resizable.
    @ViewBuilder var todayContent: some View {
        GeometryReader { geometry in
            todayColumns(meetingsWidth: todaySideWidths(available: geometry.size.width))
        }
        .onChange(of: meetingsWidth) { _, width in displays.saveWidth(CGFloat(width), for: .meetings) }
        .onChange(of: displays.setup) { meetingsWidth = Double(displays.width(.meetings)) }
        .rememberedColumn(.today, ideal: todayIdealWidth)
        // Side columns give way down to their minimum when the window is narrow.
        .navigationSplitViewColumnWidth(min: todayMinimumWidth, ideal: todayIdealWidth)
    }

    /// The meetings width that fits beside the tasks at their minimum.
    private func todaySideWidths(available: CGFloat) -> CGFloat {
        let wanted = [model.calendarAccess == .granted ? meetingsWidth : 0]
        return SideColumns.widths(
            wanted, available: available - 2, main: 300, minimum: Self.sideColumnWidths.lowerBound)[0]
    }

    private func todayColumns(meetingsWidth width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if model.calendarAccess == .granted {
                ScrollView {
                    MeetingTimelineView(
                        events: model.todayEvents, calendarColors: calendarColors, notes: model.notedEventIDs,
                        refresh: .init(isRefreshing: model.isRefreshingCalendar) { model.syncCalendar() },
                        onOpenNote: { model.selectedMeetingID = $0.id }
                    )
                    .padding(16)
                }
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .background(palette.elevated, ignoresSafeAreaEdges: [])
                ColumnSplitter(width: $meetingsWidth, range: Self.sideColumnWidths, edge: .leading)
            }
            taskSections(
                title: String(localized: "Today"),
                empty: String(localized: "Tasks that start today, are due today or are overdue show up here."),
                symbol: "sun.max", showsLists: true
            )
            // Planned effort against free time, above the tasks it sums; nothing to say without estimates.
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if showsBriefingBand {
                        DayBriefingView(
                            briefing: model.dayBriefing(startEarly: briefingStartEarly, upcoming: briefingUpcoming),
                            note: model.briefingNote, isExpanded: $briefingExpanded,
                            onOpenTask: { model.openBriefingTask($0) },
                            onOpenMeeting: { model.openBriefingMeeting($0) },
                            onOpenInbox: { model.selection = .inbox },
                            onHide: {
                                briefingHiddenOn = BriefingSettings.dayKey(Date())
                                briefingExpanded = false
                            }
                        )
                        .noteRewrite(model.briefingNoteRewrite)
                        .padding(12)
                        .background(palette.surface, ignoresSafeAreaEdges: [])
                    } else if plannedToday.minutes > 0 {
                        CapacityHeader(planned: plannedToday, freeMinutes: model.freeMinutesToday)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                            .background(palette.surface, ignoresSafeAreaEdges: [])
                    }
                }
            }
            .frame(minWidth: 300, maxWidth: .infinity)
        }
    }

    /// The band shows unless it is turned off or was hidden today.
    var showsBriefingBand: Bool {
        showsBriefing && briefingHiddenOn != BriefingSettings.dayKey(Date())
    }

    /// The briefing in full, where the detail would be when nothing is selected on *Today*.
    var briefingDetail: some View {
        ScrollView {
            DayBriefingView(
                briefing: model.dayBriefing(startEarly: briefingStartEarly, upcoming: briefingUpcoming),
                note: model.briefingNote, style: .full,
                onOpenTask: { model.openBriefingTask($0) }, onOpenMeeting: { model.openBriefingMeeting($0) },
                onOpenInbox: { model.selection = .inbox }
            )
            .noteRewrite(model.briefingNoteRewrite)
            .padding(16)
        }
        .background(palette.elevated)
    }

    /// The task detail: its fields, its context and its Remote Control setting.
    func taskDetail(
        _ task: TaskItem, effective: [ContextResolver.Effective], hostLine: (host: String?, conflict: [String])
    ) -> some View {
        TaskDetailView(
            task: task, lists: model.listChoices, currentList: model.snapshot.listRef(of: task.id),
            onChange: { model.update($0) }, onMove: { model.move(task, to: $0) },
            onDelete: {
                model.delete(task)
                model.selectedTaskID = nil
            },
            contextSection: {
                EffectiveContextsView(
                    entries: model.snapshot.contextEntries(effective), available: model.snapshot.contextChoices,
                    host: hostLine.host,
                    hostConflict: hostLine.conflict,
                    onAdd: { model.setContexts(task.contexts.adding($0), of: task) },
                    onRemove: { model.setContexts(task.contexts.removing($0), of: task) })
            }
        )
        .remoteControl(inherited: model.inheritedRemoteControl(of: task))
        .scrollContentBackground(.hidden)
        .background(palette.elevated)
        .id(task.id)
    }
}
