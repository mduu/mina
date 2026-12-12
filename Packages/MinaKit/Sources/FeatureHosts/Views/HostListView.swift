import DesignSystem
import MinaCore
import SwiftUI

/// One host as the Hosts view shows it.
public struct HostRowData: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var isOnline: Bool
    public var isThisMac: Bool
    public var lastSeen: Date?
    public var agents: [String]
    /// Titles of the tasks running or waiting on it, with their state.
    public var work: [String]

    public init(
        id: String, name: String, isOnline: Bool, isThisMac: Bool, lastSeen: Date?, agents: [String], work: [String]
    ) {
        self.id = id
        self.name = name
        self.isOnline = isOnline
        self.isThisMac = isThisMac
        self.lastSeen = lastSeen
        self.agents = agents
        self.work = work
    }

    /// When a host was last seen, in minutes at most: "just now", "3 min. ago", "2 hr. ago".
    public static func seenText(_ lastSeen: Date, now: Date) -> String {
        guard now.timeIntervalSince(lastSeen) >= 60 else { return String(localized: "just now") }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        // Whole minutes, so the text changes once a minute and never shows seconds.
        let minutes = (lastSeen.timeIntervalSince(now) / 60).rounded(.towardZero) * 60
        return formatter.localizedString(fromTimeInterval: minutes)
    }

    /// The order of the Hosts view: this Mac, then the online ones, then by name.
    public static func sortedForDisplay(_ hosts: [HostRowData]) -> [HostRowData] {
        hosts.sorted {
            ($0.isThisMac ? 0 : 1, $0.isOnline ? 0 : 1, $0.name.lowercased()) < (
                $1.isThisMac ? 0 : 1, $1.isOnline ? 0 : 1, $1.name.lowercased()
            )
        }
    }
}

/// Which Macs run Mina, whether they are online and what runs where (`specs/projectidea.md` §5.6). Pure view.
public struct HostListView: View {
    let hosts: [HostRowData]
    @Environment(\.minaPalette) private var palette

    public init(hosts: [HostRowData]) {
        self.hosts = hosts
    }

    public var body: some View {
        List {
            ForEach(HostRowData.sortedForDisplay(hosts)) { host in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Circle().fill(host.isOnline ? Color.green : palette.text2.opacity(0.5)).frame(
                            width: 9, height: 9
                        )
                        .help(host.isOnline ? "Online" : "Offline")
                        Text(host.name).font(.headline)
                        if host.isThisMac {
                            Text("This Mac").font(.caption).padding(.horizontal, 6).padding(.vertical, 1)
                                .background(palette.tint, in: .capsule)
                        }
                        Spacer()
                        if host.isThisMac {
                            Text("running now").font(.caption).foregroundStyle(palette.text2)
                        } else if let lastSeen = host.lastSeen {
                            // Minutes are enough: hosts report every five minutes, a ticking seconds count is noise.
                            TimelineView(.everyMinute) { context in
                                Text("seen \(HostRowData.seenText(lastSeen, now: context.date))")
                                    .font(.caption).foregroundStyle(palette.text2)
                            }
                        }
                    }
                    if !host.agents.isEmpty {
                        Text(host.agents.joined(separator: " · ")).font(.caption).foregroundStyle(palette.text2)
                    }
                    if host.work.isEmpty {
                        Text("Nothing runs here.").font(.callout).foregroundStyle(palette.text2)
                    } else {
                        ForEach(host.work, id: \.self) { line in
                            Label(line, systemImage: "terminal").font(.callout)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .overlay {
            if hosts.isEmpty {
                ContentUnavailableView(
                    "No hosts yet", systemImage: "desktopcomputer",
                    description: Text("Every Mac running Mina appears here with what runs on it."))
            }
        }
    }
}

#Preview {
    HostListView(hosts: [
        HostRowData(
            id: "a", name: "Work MacBook", isOnline: true, isThisMac: true, lastSeen: Date(),
            agents: ["claude-code 2.1"], work: ["Clean up tracking · Running"]),
        HostRowData(
            id: "b", name: "Mac mini", isOnline: false, isThisMac: false, lastSeen: Date().addingTimeInterval(-7200),
            agents: [], work: []),
    ])
    .frame(width: 420, height: 300)
}
