import FeatureSessions
import Foundation
import MinaCore

/// The Sessions overview (sidebar *Sessions*): what runs where, from this Mac's sessions, the hosts' status files
/// and the automation runs.
extension AppModel {
    /// Running sessions and runs, newest first.
    var activeSessionRows: [SessionOverviewRow] {
        var rows: [SessionOverviewRow] = sessions.sessions.filter(\.state.isActive).map { record in
            SessionOverviewRow(
                id: record.id.uuidString, title: title(of: record.taskID), taskID: record.taskID, state: record.state,
                place: terminals.sessions.contains(record.id) ? .mina : .externalTerminal, since: record.started,
                canStop: terminals.isRunning(record.id))
        }
        let local = Set(rows.compactMap(\.taskID))
        // Linked sessions report no state of their own: they count as open for half a day after linking.
        let linkedSince = Date().addingTimeInterval(-12 * 3600)
        for status in snapshot.statuses.values where !local.contains(status.taskID) {
            if status.hostID == host?.id {
                guard status.external, status.updated > linkedSince else { continue }
                rows.append(
                    SessionOverviewRow(
                        id: "linked:\(status.taskID)", title: title(of: status.taskID), taskID: status.taskID,
                        state: .idle, stateText: String(localized: "Linked"), place: .linked, since: status.updated))
            } else if status.external {
                guard status.updated > linkedSince else { continue }
                rows.append(
                    SessionOverviewRow(
                        id: "host:\(status.hostID):\(status.taskID)", title: title(of: status.taskID),
                        taskID: status.taskID, state: .idle, stateText: String(localized: "Linked"),
                        place: .otherHost(hostNames[status.hostID] ?? status.hostID), since: status.updated))
            } else if status.state.isActive {
                rows.append(
                    SessionOverviewRow(
                        id: "host:\(status.hostID):\(status.taskID)", title: title(of: status.taskID),
                        taskID: status.taskID, state: status.state,
                        place: .otherHost(hostNames[status.hostID] ?? status.hostID), since: status.updated))
            }
        }
        rows += snapshot.runs.filter { $0.state == .running }.map(runRow)
        return rows.sorted { $0.since > $1.since }
    }

    /// Sessions and runs of this Mac that ended in the last day, newest first.
    var recentSessionRows: [SessionOverviewRow] {
        let since = Date().addingTimeInterval(-24 * 3600)
        let ended: [SessionOverviewRow] = sessions.sessions.filter { !$0.state.isActive && $0.updated > since }.map {
            SessionOverviewRow(
                id: $0.id.uuidString, title: title(of: $0.taskID), taskID: $0.taskID, state: $0.state,
                place: .mina, since: $0.updated)
        }
        let runs = snapshot.runs.filter { $0.state != .running && ($0.finished ?? $0.started) > since }.map(runRow)
        return (ended + runs).sorted { $0.since > $1.since }
    }

    func openOverviewRow(_ row: SessionOverviewRow) {
        if let task = row.taskID {
            selectedTaskID = task
        } else if let automation = row.automationID {
            selection = .automations
            selectedAutomationID = automation
        }
    }

    func stopOverviewRow(_ row: SessionOverviewRow) {
        if let record = sessions.sessions.first(where: { $0.id.uuidString == row.id }) {
            stopSession(record)
        } else if let id = row.automationID, let automation = snapshot.automations.first(where: { $0.id == id }) {
            stopAutomation(automation)
        }
    }

    private func runRow(_ run: AutomationRun) -> SessionOverviewRow {
        let mine = run.host == nil || run.host == host?.id
        return SessionOverviewRow(
            id: "run:\(run.id)",
            title: snapshot.automations.first { $0.id == run.automation }?.title ?? String(localized: "Automation"),
            automationID: run.automation, state: run.state,
            place: .automation(mine ? nil : run.host.map { hostNames[$0] ?? $0 }),
            since: run.finished ?? run.started, canStop: mine && run.state == .running)
    }

    private func title(of task: ItemID) -> String {
        snapshot.task(task)?.title ?? String(localized: "Session")
    }
}
