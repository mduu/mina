# Mina — Architecture

Status: **living document**. It describes the design as built; parts not built yet are marked *(planned)*. It is updated as decisions are made. Product scope: [`projectidea.md`](projectidea.md); how sessions and automation runs are hosted: [`session_host.md`](session_host.md).

## 1. Overview

Mina is a native macOS app (Swift, SwiftUI, AppKit where needed) with an iOS app as a remote client. There is **no Mina backend**: the personal iCloud container is the only shared storage, and agents run only on Macs.

```mermaid
flowchart TB
    subgraph Mac["Mac (host)"]
        subgraph App["Mina.app"]
            UI["Screens and views"] --> Slices["Feature slices"]
            Slices --> Store["MinaStore (the one core)"]
            MCP["MCP server (shared, loopback)"] --> Store
        end
        Helper["Background helper (automation runs)"] --> Store
        CLI["mina CLI (+ mina mcp over stdio)"] --> Store
        Sessions["Claude Code sessions (PTY)"] -- "MCP over HTTP, token per session" --> MCP
        Sessions -- "hooks append events to a log" --> Slices
        Runs["Headless runs (claude -p)"] -- "MCP" --> Helper
        Worktrees[("Worktrees and clones (local only)")]
        Sessions --- Worktrees
    end
    Store <--> Container[("iCloud container: Markdown")]
    iOS["Mina for iOS"] <--> Container
```

All data stays on the user's devices and in their personal iCloud, except what an agent sends to its provider when a session or automation runs.

## 2. Platform and tooling

| Topic | Decision |
|---|---|
| Language | Swift 6, strict concurrency checking enabled |
| UI | SwiftUI first; AppKit (`NSViewRepresentable`) for the terminal and performance-critical text |
| Minimum OS | Latest major macOS and iOS releases |
| State | Observation (`@Observable`), no Combine in new code |
| Concurrency | `async/await`, actors for shared mutable state |
| Project layout | Xcode project with the app targets (composition roots) + local Swift package `MinaKit` with one target per slice |
| Tests | Swift Testing (`import Testing`); XCTest only for UI tests |
| Lint / format | SwiftLint (rules) + `swift format` (formatting), see §12 |
| Dependencies | Minimal. Accepted: SwiftTerm (terminal), MCP Swift SDK (MCP server), Yams (YAML frontmatter). Everything else needs a reason. |

## 3. Code organization: feature slices

Code is organized **by topic (feature)**, as in Sylvra: inspired by vertical slice architecture, not a strict 1:1 implementation.

```
mina/
├── Mina.xcodeproj
├── App/                        # macOS app target: @main, scenes, menu bar extra, composition root, routing
├── AppIOS/                     # iOS app target (MinaMobile): links the package's MinaMobileKit product
├── Packages/MinaKit/
│   ├── Package.swift
│   ├── Sources/
│   │   ├── MinaCore/          # Domain models + protocols shared across slices (no UI, no I/O)
│   │   ├── MinaStore/         # THE core: file formats (parse/write), in-memory index, file watching,
│   │   │                       # write paths and the one-writer rules. Used by app, helper, CLI and MCP.
│   │   ├── Platform/           # Infrastructure: ProcessRunner, PTY, GitRunner, Keychain, iCloud container
│   │   │                       # access, Logging, Notifications, Calendar (EventKit)
│   │   ├── DesignSystem/       # Themes and tokens, typography, animations, AI and user accents, components
│   │   ├── AgentAccess/        # Command table, MCP server and tool scoping (shared by app, helper, CLI)
│   │   ├── FeatureTasks/       # Tasks, smart views, quick capture
│   │   ├── FeatureLists/       # Lists and groups
│   │   ├── FeaturePlanning/    # Today and Scheduled, calendar events, reminders and their notifications, briefing
│   │   ├── FeatureContext/     # Named contexts and their references
│   │   ├── FeatureKnowledge/   # Topics, pages, memory, proposals
│   │   ├── FeatureSessions/    # Sessions, session hub, worktrees, terminal
│   │   ├── FeatureAutomations/ # Triggers, runs, results for review
│   │   ├── FeatureHosts/       # Host files, pickup, status
│   │   ├── FeatureActivity/    # Running work, menu bar list, notifications, command log
│   │   │                      # (the settings window lives in the App target: it composes several slices)
│   │   ├── FeatureUpdates/     # Self-update from GitHub Releases (as in Sylvra)
│   │   ├── AutomationEngine/  # Automation runs: due runs, the run, the helper pass (app + helper)
│   │   └── MinaCLI/           # `mina` executable (thin main): CLI, `mina mcp`, `mina hook`
│   └── Tests/                  # One test target per slice and shared module
├── scripts/                    # lint, format, test, release
├── .github/workflows/          # PR validation (§12)
├── specs/
└── AGENTS.md
```

### 3.1 Inside a slice

```
FeatureTasks/
├── Screens/      # TaskListScreen — container: owns its model, loading, side effects
├── Views/        # TaskRow, StatusChip … — pure, presentational
├── ViewModels/   # TaskListScreenModel (@Observable, @MainActor)
├── Domain/       # Slice-specific models and logic
├── Services/     # Use cases
└── Adapters/     # Slice-specific infrastructure (if any)
```

### 3.2 Dependency rules

- Slices **do not import each other**. Composition happens in the app targets or via protocols in `MinaCore`.
- `MinaCore` depends on nothing. `Platform` and `DesignSystem` depend only on `MinaCore`. `MinaStore` depends on `MinaCore` and `Platform`.
- `AgentAccess` depends on `MinaStore`; `AutomationEngine` and `MinaCLI` depend on `AgentAccess` and `MinaStore`, never on UI modules. The helper's thin main is the `MinaHelper` target of the Xcode project (`Helper/main.swift`), linked against the package's `MinaHelperKit` product and copied into `Mina.app/Contents/MacOS`; its launch agent plist (`LaunchAgents/`) goes to `Contents/Library/LaunchAgents`.
- The Swift package enforces these rules at compile time; there is no separate architecture test.

### 3.3 One core

Lesson from comparable apps: two implementations of the same file logic (for example a classic and a "fast" one) drift apart and leak into every caller. Mina has **exactly one** implementation of reading, parsing, indexing and writing its files: `MinaStore`. The app, the background helper, the CLI and the MCP server all use it. No other module opens the container's files.

### 3.4 View layer

| Suffix | Role |
|---|---|
| `*Screen` | Top-level destination; **container**: owns its `*ScreenModel`, triggers loading and side effects. |
| `*Panel`, `*Inspector`, `*Sheet` | Containers for a region of a screen; may own state and side effects. |
| `*View`, `*Row`, `*Cell`, `*Badge` | **Pure**: data in, closures out. No services, no side-effecting `Task {}`, no service lookups from the environment. |
| `*ScreenModel` / `*Model` | `@Observable @MainActor` view model. |

Every presentational view has a SwiftUI preview with fixture data.

## 4. Files, index and sync (`MinaStore`)

- **Plain Markdown is the source of truth** (formats: [`file_formats.md`](file_formats.md)). Everything else — the in-memory index, a launch snapshot — is derived and can be rebuilt from the files at any time.
- **Index in memory**: built at launch from the files (from a snapshot in Application Support if present, verified against modification dates), then kept current from file events. The UI reads only the index; nothing blocks the main thread.
- **Watching**: FSEvents for the data folder, also the iCloud container on the Mac. *(planned:* `NSMetadataQuery` for the iCloud container, which also notices files not downloaded yet and downloads them on demand.*)* *(planned:* changes parsed incrementally, per file; as built, a change reloads the container.*)*
- **Writing**: coordinated (`NSFileCoordinator`), atomic, and only by the file's single writer (product rule 2). iCloud conflict versions (`NSFileVersion`) are detected and shown, never resolved silently.
- **One file per task**; a list is a folder with a small file of its own settings. Files stay small without limits on lists; knowledge pages have a size limit, and the store warns before a page grows past it.
- **Local areas** *(planned)*: a context can be *local to a host*. Its lists, tasks and notes then live in that host's Application Support instead of the container, and the host mirrors only each task's title and status into the container for the iOS app.
- **Stable IDs** per task, context, topic, automation and host; links between files use IDs, not titles or paths.
- **Host-local state** stays in `~/Library/Application Support/Mina/` and never in iCloud: worktrees, session registry and hook event logs, run logs, launch snapshot.

- **Data root:** the iCloud container by default; a configurable folder for development and tests (`~/Library/Application Support/Mina/dev`) with the same layout, so the app is fully usable before the container is set up.
- **Notes editor** (tasks, knowledge, meeting notes): a text editor that shows Markdown styled in place — headings, bold, links, checklists that can be ticked — while the text stays plain Markdown (TextKit 2). No WYSIWYG, no separate preview mode. Formatted text pasted from another app (an e-mail in Outlook, a web page: HTML or RTF on the pasteboard) comes in as Markdown: bold, italic, strikethrough, links, bulleted and numbered lists (also nested, also Word-style lists from Outlook) and headings by size; the rest as plain text (on the Mac; the iPhone pastes plain text).

## 5. Agents and sessions

### 5.1 Agent providers *(planned)*

*As built, Claude Code is the only agent: it is found by `ClaudeLocator`, its flags are read from `claude --help` (`ClaudeCapabilities`), and sessions and runs start it directly. The protocol below is the target once a second agent comes.*

Mina drives **locally installed agent CLIs** as child processes and never handles AI credentials.

```swift
protocol AgentProvider: Sendable {
    var id: AgentProviderID { get }                 // .claudeCode, later others
    func detect() async -> AgentInstallation?       // binary path, version, login state
    func capabilities() async -> AgentCapabilities  // flags: resume, remote control, MCP config, output format
    func interactiveCommand(_ request: SessionRequest) -> ProcessSpec   // for a PTY
    func runHeadless(_ request: RunRequest) -> AsyncThrowingStream<RunEvent, Error>
}
```

- V1: `ClaudeCodeProvider`. Capabilities are detected at runtime (`--version`, `--help`) instead of hardcoded flags.
- A session gets: the worktree of its context's working repository, read access to further repositories (`--add-dir`), a session name from its task (`--name`), the Mina MCP server plus only the MCP servers its context names, the hooks (§5.2) and optionally Remote Control. *(Planned: the limit to the context's MCP servers; as built, a session sees all of the user's MCP servers plus Mina's.)*
- Claude is started by its resolved path, with an environment cleaned of variables from a Claude Code or tmux session Mina itself was started from.

### 5.2 Status: hooks and the session hub

- Mina passes a settings file (`--settings`) with hooks that append each event as one JSON line to the session's event log in Application Support: a plain shell command, no helper binary (`mina hook` is the CLI equivalent). This works whether or not the app runs.
- One `SessionHub` reads the logs' ends (from where they stood at launch) and derives the status with `SessionStateMachine` (running, needs you, idle, done, failed). No other component interprets hook events. Edge cases to handle from the start: subagent events, restarted processes, lines cut off by a crash.
- The terminal bell is a second signal for *needs you* when hooks are missing.

### 5.3 Worktrees (as in Sylvra)

- One worktree per task that changes code: `~/Library/Application Support/Mina/worktrees/<owner>-<repo>/mina-<task-slug>-<task-id>`, on a branch `mina/<task-slug>-<task-id>`: both read as Mina's, also in `git worktree list` of the user's clone. A folder is found by its ID (also one named only `<task-id>`, from before), so a renamed task keeps its worktree.
- **Owning clone**: the user's own clone if a locator finds one (configured folders such as `~/Dev`, a few levels deep, whose `origin` is the repository); otherwise a blobless cache clone in Application Support.
- **No registry**: the folders are the inventory. Mina sets a worktree folder's date each time it hands it to a session or run, also when a session resumes; that is its *last used*. Its clone comes from its `.git` file. Each worktree notes the data folder it was used for (`mina-data-root` in its folder under the clone's `.git/worktrees/`, never in the checkout): instances on other data folders (`--data-root`, the development folder) share the worktrees folder and leave each other's alone; worktrees from before that note belong to the normal (iCloud) instance.
- **Cleanup** (`WorktreeCleaner`): a worktree is due when its task is ticked off (at once, also from a notification), done (at launch and once a day), deleted (only when every file of the container was read: an unreadable task file is not a deleted task), when its branch was merged, or after 14 days unused. *Merged* is read from git alone, without a network call, so it shows only after a fetch with `--prune` in the clone (the user's, or an agent's): the upstream is gone, or the branch has commits of its own and merging it into `origin`'s default branch changes nothing (also a squash merge). Never removed: worktrees with uncommitted changes, or with commits on no other branch and no remote whose work is not in the default branch (a pull request closed without merge, commits after the merge); worktrees a session or run of Mina works in, or any process of the user (`lsof`: a session continued in an external terminal), or used since they were listed. Files git ignores (build output, a local `.env`) go with the worktree. Removal is `git worktree remove` in the clone (without `--force`: git checks once more for changes and locks), then `git branch -D` of its `mina/…` branch. A task started again continues on its branch, found by its ID (also on `origin` after a cleanup, and under an earlier title); a session resumed after its worktree went gets it back at the same path (Claude Code finds conversations by their folder; the owner, a task or an automation, comes from the folder's name; detached if the branch is checked out in a newer worktree of the task). *Settings → Sessions → Worktrees* lists them with size and state, to show in Finder or remove one by hand, and *Clean Up Now*. Only paths inside Mina's storage folder are ever deleted.
- Git calls from the app and from agents can collide on the index lock: background git calls use `--no-optional-locks`, and every git call has a timeout.

### 5.4 Terminal

SwiftTerm, as in Sylvra, made for Claude Code: kitty keyboard protocol (⇧⏎ is a new line), both Option keys type the layout's characters (Swiss and German layouts) with Option as Meta on request, 10,000 lines of scrollback, find, clickable URLs, image paste and drop as a file path. Sessions are owned by a model outside the SwiftUI hierarchy, so they survive navigating between tasks.

## 6. Agent access: MCP server and CLI (`AgentAccess`)

- **One command table** for the CLI and the MCP server; each command is implemented once, on top of `MinaStore`.
- **One MCP server per process**, not per session: the app serves interactive sessions, the helper serves its runs. Transport: streamable HTTP on the loopback interface; `mina mcp` over stdio for sessions started outside Mina: it takes the session's id from `CLAUDE_CODE_SESSION_ID` and its folder from its working directory, and `session_link` / `task_start` move its scope to a task (the host's status file of that task records the session as `external`).
- **Scoping**: a token per session, in its MCP configuration, decides which task and context it can read and write. A session Mina started for a task reads only that task, its contexts and their knowledge, and ticks off only that task. A caller that started without a task (a session outside Mina through `mina mcp`, an automation without a task) reads all of Mina (`CommandScope.readsAll`, kept when it links itself to a task) and may tick off any task with `task_done`, which the user asked for. A meeting note is never an open to-do for agents (`PlanningRules.isToDo`, the rule the app uses): `plan_read` shows it with its meeting, `task_find` and `task_list` mark it, and `task_done` leaves the note of a recurring meeting to the user, since ticking it off in the app moves it to the next meeting. Writes follow the store's rules: proposed steps, notes and links go into the host's status file of the session's task, knowledge only as proposals, new tasks as new files ([`file_formats.md`](file_formats.md) §1).
- **Idempotent `task_add`**: with a `source` key (for example `teams:<team>/<channel>/<message>`), adding a task whose source already exists returns the existing one; checked by the store against its index, not by the model.
- **Automation state**: `automation_state_get` / `automation_state_set` read and write a small key-value state of the running automation (for example a cursor), stored by its host ([`file_formats.md`](file_formats.md) §9); the state is also passed into the run's prompt.
- Tools (V1): `context_index`, `context_read`, `knowledge_search`, `task_add`, `automation_state_get`, `automation_state_set`, `task_note`, `task_link`, `task_estimate`, `knowledge_propose`, `ask_user`, `plan_read` (the open tasks of today, the week or any period of days with their dates and estimates, the tasks done in it, and its meetings with their notes; for the AI briefing). Later: `mina_overview`, `task_find`, `task_start`, `session_link`, and the tools to read all of Mina, `task_read`, `task_list`, `automation_list`, `automation_read`, plus `task_done`.

## 7. Automations and the background helper

- `MinaHelper` is a small executable inside `Mina.app`, registered as a launch agent with `SMAppService` (visible and switchable in *Login Items*).
- launchd starts it on schedule and on wake; it runs due automations headless (`claude -p --output-format stream-json`), writes state, log and result into the run's files, posts a notification when the app is closed, and exits.
- Details: [`session_host.md`](session_host.md) §3.

## 8. Hosts and pickup

- Each Mac writes only its own host file and the status files of its runs into the container.
- A Mac picks up a task only if it is marked to run (`run: true`) and its context names this host and allows running. It claims the task by writing the status file; there is no `any host` until a safe claim rule exists (iCloud has no atomic locks).
- *Last seen* is updated every few minutes, not every second: every write costs iCloud traffic and battery.

## 9. Activity and transparency (`FeatureActivity`)

- *(planned)* Every long-running operation (session, automation run, clone, worktree preparation, index rebuild) is a **job** registered with an `ActivityCenter` (`@Observable`): progress, cancellation, result.
- A **menu bar extra** lists running sessions and runs with *Stop* and *Stop all* ([`session_host.md`](session_host.md) §2.1).
- *(planned)* A **command log** lists every process Mina started (git, agent CLIs, helper runs) and every MCP call, newest first, filterable, failures in red. In memory only; tokens never appear, file contents only as their size.
- Notifications (UserNotifications) when a job finishes while the app is not active, configurable per job type; posted through the scheduler of §15.

## 10. Persistence

| Data | Storage |
|---|---|
| Tasks, lists, contexts, knowledge, automations, host files, run status | iCloud container, Markdown |
| Theme | iCloud container (the iOS app follows it) |
| Settings of this Mac | `UserDefaults` |
| Index snapshot, session registry, hook logs, run logs | `~/Library/Application Support/Mina/` |
| Worktrees, cache clones | `~/Library/Application Support/Mina/` (configurable) |
| Secrets | Keychain |

## 11. Security and privacy

- No telemetry, no third-party analytics.
- Secrets only in the Keychain; never logged. Logs never contain task contents or knowledge pages.
- All processes start with argument arrays; no shell strings built from task titles, paths or branch names.
- The MCP server listens on the loopback interface only and answers only requests with a valid session token.
- Anyone who can write the iCloud container could otherwise trigger runs: a Mac runs only tasks whose context allows running on it, with the tools that context allows.

## 12. Quality: linting and CI

Taken over from Sylvra:

- **SwiftLint** (`.swiftlint.yml`) for rules, **`swift format`** (`.swift-format`) for formatting; `scripts/lint.sh`, `scripts/format.sh`, `scripts/test.sh` (package tests, Mac and iOS app build).
- **GitHub Actions** (PR validation only, lean): trigger on pull requests to `main`, docs and specs ignored; a cheap Linux lint job first, the macOS build and test job only after it passed (package tests, Mac app, iOS app for the simulator); `concurrency` with cancel-in-progress; no artifacts. Work committed directly on `main` is validated locally.
- Tests never call real agents, never touch the real iCloud container, and use fakes for `Process`, PTY and the file system.

## 13. Release and distribution

- **Identifiers**: bundle ID `com.marcduerst.mina` (macOS and iOS), iCloud container `iCloud.com.marcduerst.mina`, the same scheme as Sylvra.

- **macOS**: Developer ID signed and notarized DMG, built locally (`scripts/release.sh`), published as a GitHub Release (`scripts/publish.sh`); the app updates itself from GitHub Releases (`FeatureUpdates`, as in Sylvra, no Sparkle). Not sandboxed: Mina starts git, agent CLIs and shells. No Mac App Store.
- **The `mina` CLI** is built for arm64 and x86_64 and copied into `Contents/Helpers` by `scripts/release.sh` only; debug builds from Xcode do not contain it (sessions do not need it: their hooks are plain shell commands).
- **iOS**: TestFlight and App Store; the iOS app is sandboxed and only reads and writes the container.
- **Verified in M0 (2026-12-12):** a Developer ID build outside the Mac App Store uses the iCloud container shared with the iOS app. Xcode's automatic signing creates the development profile and, on export with the `developer-id` method and `-allowProvisioningUpdates`, a *Mac Team Direct Provisioning Profile* with the container in the production environment; no manual steps in the developer portal beyond registering the Mac once. The release script must export with these options (Sylvra's needs neither).

## 14. Performance targets

- Lists and tasks visible < 300 ms after launch (from the index snapshot).
- ⌘K results < 50 ms over thousands of tasks and pages.
- A change of a file in the container shows in the UI < 1 s after the file arrives.
- Idle in the menu bar: well under 100 MB and no measurable CPU; no process per session for MCP.
- The main thread never blocks on I/O, git, agents or the terminal.

## 15. Reminders, notifications and calendar (`FeaturePlanning`)

- **Notifications are scheduled, not polled.** From the index, the app schedules local notifications (`UNCalendarNotificationTrigger`) for reminders, start times, due heads-ups and meetings with a note; the system delivers them also when Mina is not running. They are rescheduled whenever the index changes (a file arrives, the user edits a task) and at launch.
- At most **64 pending requests** per app (a system limit): Mina schedules the nearest ones and tops up as they fire.
- Scheduled by the **main app's bundle**, so the user sees one app in *Notifications* settings. The helper has no bundle of its own (no Info.plist), so its notifications count as Mina's; while Mina runs, the helper stays silent and the app notifies when it sees the finished run file. Whether macOS lets the helper post with Mina's permission is to verify with a signed build.
- **Claude usage**: the Claude adapter of `AgentProvider` reads the `rate_limit_event` lines of every stream-json run (`five_hour`, `seven_day`, model-specific weekly windows) into an `AgentUsage` value (`MinaCore`); an `@Observable` usage model merges them (a window missing from a newer report is kept until it resets). No polling: a tiny probe (`claude -p`, smallest model, one turn, no session persistence, in an isolated folder) runs only when the rings appear or the popover opens and the values are older than a few minutes. No credentials are read. Taken over from Sylvra's `FeatureAIReview` (`ClaudeUsage`, `ClaudeUsageModel`, `UsageRingsView`); the rings go into `DesignSystem` or `FeatureActivity`. The same data tells the scheduler that the limit is reached ([`session_host.md`](session_host.md) §3.1).
- Event notifications (a session needs the user, finished or failed; an automation run finished or failed) are posted when the event happens, by the process that observes it. Each kind can be switched off.
- Actions *Done*, *Snooze*, *Open*, *Reply*: *Done* and *Snooze* write the task file in the background (the app is launched without a window if needed). Other devices withdraw pending and delivered notifications of a task once its change syncs. Each device can switch notifications off for itself.
- iOS: the same scheduler on launch, foreground and background refresh; best effort, because iCloud cannot wake the app when a file changes. The Mac is the dependable side.
- **Calendar**: EventKit with **full access** to events (there is no read-only level), one long-lived `EKEventStore`, `EKEventStoreChanged` instead of polling and a full reconcile at launch. EventKit sees what Apple Calendar sees: iCloud, Exchange/Microsoft 365, Google and subscribed calendars, not calendars that live only inside the Outlook app. Declined and cancelled meetings and all-day events do not count as busy time. **Subscribed (ICS) calendars** are supported as *my calendars* (for example a work calendar published from Outlook): read-only, refreshed by Calendar on its own schedule, usually without attendee status; meeting notes link to their external identifier, which should be the ICS `UID` (to verify in M2b with the real subscription, including recurring meetings). Which calendars are shown is a setting of each device.
- **Fresh calendar data without polling**: EventKit sees only what its accounts fetched, and accounts such as Exchange fetch on their own schedule. Mina asks them (`refreshSourcesIfNecessary`) when it becomes active (at most once a minute), when the Mac wakes, when a new day begins, and with *Refresh Calendar* (⌘R; a button beside *Meetings* on *Today* and in the week's header). What they fetch arrives as `EKEventStoreChanged`.
- **The note from Claude follows the calendar**: when today's meetings that are not over yet change (added, removed, moved, renamed, declined), the app runs the note's automation again a minute later (one run for several changes), if Claude wrote today's note already and *Write it again when today's meetings change* is on (Settings › Briefing, default on; it costs Claude usage). Only the app does this, not the helper. Mina's own briefing is worked out on every change anyway.
- **My calendars**: the user picks them per device; each maps to a group. Shared and delegated calendars of other people are off by default; declined meetings never count.
- **Meeting notes** are tasks with a `meeting` key ([`file_formats.md`](file_formats.md) §4.2). The **meeting note window** is an `NSPanel` (floating, `fullScreenAuxiliary`, joins all spaces) hosting a SwiftUI view; a timer for the next meeting start (not polling) opens it when that setting is on.
- **Recurring tasks** are advanced in the same file when ticked off ([`file_formats.md`](file_formats.md) §4.1); the next date is computed with `Calendar` in the user's time zone.
- Needs `NSCalendarsFullAccessUsageDescription` and the calendars entitlement (`com.apple.security.personal-information.calendars`) with Hardened Runtime.

## 16. Open questions

- **Time Sensitive** notifications (to break through a Focus for due heads-ups): is the entitlement available for Developer ID builds? To check in the developer portal.
