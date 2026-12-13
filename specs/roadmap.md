# Mina — Roadmap

Working plan for V1. Each milestone is a vertical slice that ends in a runnable app and a commit on `main`. Ideas that are agreed but not scheduled live in [`backlog.md`](backlog.md).

Status: ✅ done · 🚧 in progress · ⏳ open

| # | Milestone | Status |
|---|---|---|
| C | Concept: project idea, UX and themes, session host, architecture, file formats | ✅ |
| M0 | Project skeleton: Xcode project, `MinaKit` with slices, lint, CI, scripts, iCloud container entitlement verified for a Developer ID build | ✅ |
| M1 | Walking skeleton: Mac and iOS app read and write lists in the iCloud container; a Mac picks up a task marked to run and writes its status | ✅ (iOS side in M8, pickup in M6) |
| M2 | Tasks: sidebar, lists and groups, smart views (*Today*, *Scheduled*, *Inbox*), task detail with start, due, reminders, estimate and recurrence, quick capture, ⌘K, styled Markdown editor | ✅ |
| M2b | Planning: notifications (reminders, start, due heads-up, actions), my calendars and their groups, meetings in *Today* (columns) and *Scheduled*, the *Week* calendar, planned versus free time, meeting notes and minutes with the floating window and the menu bar | 🚧 notifications, calendars, Today with meetings, meeting notes, Week calendar (Mac) done; meetings in Scheduled follow |
| M3 | Contexts and knowledge: named contexts, references (repositories, topics, notes, documents, host), topics and pages, index | ✅ |
| M4 | Sessions: worktrees, terminal, hooks and the session hub, *Needs you*, menu bar list, resume, continue in an external terminal, Claude usage rings, Remote Control, detachable terminal, trust handling | ✅ |
| M5 | Agent access: MCP server (shared, scoped), `mina` CLI, knowledge proposals, `ask_user` | ✅ |
| M6 | Hosts: host files, pickup rules, *Hosts* view | ✅ |
| M7 | Automations: background helper, schedule trigger, runs, results for review, continue as session, AI briefing template | ✅ |
| M8 | iOS app: capture and edit tasks, lists and knowledge, status of runs, theme | 🚧 in TestFlight (dark only); open: checks on a device with iCloud, background refresh |
| M9 | Polish and release: animations, themes, performance targets, Developer ID release, self-update | 🚧 release build and self-update done; polish in progress |

## Decisions taken autonomously

Decisions made while building without the product owner present. Revisit when convenient.

- **M1 scope:** the iOS app's reading and writing moves to M8 (it shares `MinaStore`), and picking up tasks marked to run moves to M6 (it needs contexts and hosts). M1 delivers the Mac side: data root, store, index, file watching, host file, lists and tasks in the UI.
- **`MarkdownDocument` is not `Sendable`:** Yams' `Node` is not; documents stay inside the `ContainerStore` actor, the `Snapshot` it hands out is `Sendable`.
- **Text values are quoted when needed** (`'true'`, `'09:00'`, `"Idea: …"`), dates are written plain (`2026-12-18`), so other tools read them as dates.
- **Unreadable files** show in the sidebar ("1 file can't be read") with the reason; Mina never rewrites them.
- **Moving a task** to another list moves its file to that folder under the same name (the name is still never changed).
- **M2 layout:** three columns (sidebar, task list, detail) as in Mail; the detail is a grouped form whose date, reminder and repeat rows offer *Add* until set.
- **Today and Scheduled live in `FeatureTasks`** for now (architecture §3 lists smart views there); `FeaturePlanning` adds meetings and notifications in M2b and is composed next to them in the app.
- **Notes editor:** a plain `TextEditor` in M2, replaced in M9 by the Markdown editor that styles in place (see *Markdown editor* below).
- **Quick capture shortcut:** ⌃⌥Space (not configurable yet), plus the menu bar item; dates in plain words via `NSDataDetector`, shifted to the given clock so tests are deterministic.
- **Theme** is read from `mina.md` and set in Settings (radio group); the UI uses the palette for sidebar, list and detail backgrounds and the tint.
- **Meeting notes go into a list whose name contains "Meeting"** in the calendar's group (else any such list, else the Inbox) until a setting per group exists; a note is a series note when the meeting occurs more than once in the next three weeks.
- **First run of the calendar:** every calendar that is not a subscription counts as *mine* until the user picks in Settings.
- **Note edits are written after 0.6 s of no typing**, not on every key (the watcher would reload on every keystroke otherwise).
- **`--demo-calendar`** uses a fake calendar with a demo day of meetings and a fake notification scheduler.
- **Contexts and Knowledge are sidebar entries** under *More*; list and group settings (name, contexts) open from the context menu of a list or a group header; the personal context is picked in Settings.
- **Hosts a context can name:** only this Mac until M6 adds the others from their host files.
- **Memory entries show with the AI accent** (sessions write them, product rule 9); the first repository added becomes the working one.
- **Hooks without a helper binary:** each session gets `--settings` with hooks that append the event JSON as one line to the session's log (`{ tr -d '\n'; printf '\n'; } >> log`); the app watches the logs with FSEvents. `mina hook` exists in the CLI for later; the CLI ships in the app bundle with M5.
- **Sessions start in a worktree** of the working repository of the task's contexts (else the first repository, else the home folder); Claude's trust dialog is avoided by trusting the worktree first (see *Trust* below).
- **Terminal from Sylvra:** SwiftTerm view, Nerd Font preference, keyboard behaviour, and Sylvra's ANSI palette tuned for every theme's terminal background (contrast-tested); external terminal hand-over via `claude --resume`.
- **Usage rings** from Sylvra sit at the bottom of the sidebar; quitting with running sessions asks first.
- **Check helpers:** `--start-session=<task id>`, `MINA_CLAUDE_PATH` (a stand-in for claude) and `MINA_CLAUDE_ARGS` (for example `--model haiku`); screenshots bring Mina to the front, since macOS stops redrawing occluded windows.
- **MCP over loopback HTTP with the official SDK (0.12):** its HTTP transports take requests but do not listen, so Mina runs a small HTTP/1.1 server (NWListener, 127.0.0.1) and gives each session token its own SDK server and stateless transport (request ids of sessions never mix). JSON responses only, no SSE; requests without a valid token get 401.
- **Sessions get Mina's server through `--mcp-config`** (a 0600 temp file with the token). They still see the user's other MCP servers: limiting them to the context's `run.mcp` needs those servers' configurations and is still open (it did not come with M6).
- **Agent content shows above the terminal** ("From Claude", AI accent): accept proposed steps (they move into the task's body) or the estimate, read and dismiss notes, open the linked pull request. Knowledge proposals are stored in `hosts/<id>/proposals/`; their review screen follows.
- **Pickup starts an interactive session** in the app (visible in the menu bar like any other), claimed by writing the status file; a task with a status on any host is never picked up again by itself.
- **Heartbeat every 5 minutes** (`last-seen`); a host counts as online if seen in the last 15 minutes.
- **Session registry and hook logs per data root** (`Application Support/Mina/sessions/<hash>`): a session of one container never writes into another.
- **The start does not wait for notification permission**: asking for it could block the launch until the user answered.
- **Automations** first ran in the app only (now the helper runs them while it is on; the app schedules them while it is off): one timer to the next due run (no polling), a missed run within six hours is caught up at launch; runs are `claude -p --output-format stream-json` in the task's worktree with its context's allowed tools and time limit, an MCP token scoped to task and automation, and a note that nobody can answer.
- **Results** are kept in the run file and shown in the automation's detail and, for the briefing automation, as a third column on Today; a notification says when a result waits. Inbox entries only after two failures in a row (an automation every 30 minutes would flood the Inbox otherwise).
- **Briefing template** in Settings: a task with the prompt and a weekday 7:45 automation marked as the briefing.
- **Trust:** Mina writes `hasTrustDialogAccepted` for each of its worktrees into `~/.claude.json` before starting a session or run (backup `~/.claude.json.mina-backup`, left alone if the file is not JSON). Checked with a real session: no dialog, hooks fire at once.
- **Helper as a launch agent every minute**, not a resident process and not a calendar plist per automation (the plist sits in the signed bundle and cannot change): an idle pass costs about 20 ms and 19 MB and exits; launchd coalesces missed intervals into one start after wake.
- **The helper has no bundle and no Info.plist** (signed with the identifier `com.marcduerst.mina.helper`, with the calendar entitlement only); it reads the container by the plain path in `helper.json` (no iCloud API, so no container entitlement). It stays silent while Mina runs, and the app notifies for runs it sees finish. Verified: the helper runs and writes results. Not yet verified, with a signed build: whether macOS attributes its notifications and its calendar access (EventKit for `plan_read`) to Mina.
- **The helper is registered only on the normal data root**: an instance started with `--data-root` (screenshots, tests) never points it elsewhere. Setting *Run automations while Mina is closed*, on by default.
- **Release build** taken over from Sylvra (`scripts/release.sh`, `scripts/dmg/`): Developer ID export, the `mina` CLI in `Contents/Helpers`, the helper and launch agent from the Xcode build, a DMG in Terracotta colours whose icon comes from the built app. Notarization uses `mina-notary` and falls back to Sylvra's profile (same Apple ID and team).
- **Markdown editor:** an NSTextView that styles the plain Markdown in place (no separate preview, no rich text stored): headings, bold, italic, code, fenced blocks, quotes and links; syntax characters dimmed; `- [ ]` toggles with a click; Enter continues lists and ends them on an empty item; ⌘B / ⌘I. Used for task notes, knowledge pages, meeting notes and context notes; the context's line lists stay plain.
- **Knowledge proposals** are reviewed under *Knowledge → Proposals from agents* (count on the sidebar entry): the text is editable before accepting; *page* adds a page, *change* replaces the page of the same title (or adds one), *memory* adds a dated memory entry; accepting or dismissing deletes the proposal file, also one from another host (proposal files are written once by their host and decided by the user, so there is no second writer to conflict with).
- **Remote Control** is the `remote-control` key on task, list, group and `mina.md` (default off), resolved with its origin; the start button's arrow starts a session the other way. The flag is used only when `claude --help` lists `--remote-control` (read once per launch); the session is named after the task.
- **Detachable terminal:** a session's terminal moves into a window of its own (one per session) and back when that window closes; the detail shows where it went. The terminal view sits in a container that takes it only once it is in a window.
- **iOS app** (`AppIOS/`, target MinaMobile, bundle ID `com.marcduerst.mina` like the Mac app): links only `MinaMobileKit` (core, store, design system, and the task, list, knowledge, planning, automations and context slices); process, FSEvents and hot key code is `#if os(macOS)`; the Markdown editor has an AppKit and a UIKit variant over the same styler. It reads the container on launch, on coming to the front and on pull to refresh (iCloud cannot wake it). `TaskSectionBuilder` (Today, Scheduled, lists) moved into FeatureTasks so both apps share it. The Icon Composer bundle is copied into `AppIOS/` (one file per target folder). `scripts/test.sh` and CI build the iOS app too. Launch argument `--open=today|scheduled|runs|knowledge|inbox|<list id>`.
- **iOS look** (second design pass): the home sits on the theme's sidebar colour like the Mac's sidebar (tiles for Today, Scheduled, Inbox; lists with the theme's dots and count badges; a pulsing indicator of runs); a glass capture bar floats at the bottom of every list and adds to the list in view; lists, task detail and pages use `surface` with rows on `elevated` cards; Today shows planned against free time, the briefing card (AI accent) and today's meetings; Runs puts sessions that wait for you first, with the agent's question in the AI accent. On iOS a task row keeps the title on its own line. The styled Markdown editor now also runs on iOS (`UITextView` with the same `MarkdownStyler`).
- **App Store Connect:** the app is listed as „Mina – Tasks & Agents“ (the name Mina is taken in the store; the home screen still says Mina). The iOS app declares no non-exempt encryption, so builds need no export compliance answer. First TestFlight build: 0.1.1 (2), uploaded with `xcodebuild -exportArchive` (method app-store-connect, destination upload).
- **Reminders on iOS** are planned on the iPhone itself with the Mac's planner (reminders, start, due heads-up, meetings with a note; the nearest ones), with Done and Snooze; planned again whenever the container is read (launch, coming to the front, pull to refresh, every change). A switch in the iPhone's settings (gear on the home) turns them off on that device, so the Mac and the iPhone need not both remind. No background refresh yet: iCloud cannot wake the app, so a change made on the Mac arrives with the next visit.
- **Automation schedules are cron** (`trigger.cron`, one expression or a list, local time): agents know the syntax and files stay readable. The builder shows days plus set times or a repeating interval within hours, the next five runs and the cron expression, editable for anything else (shown as a custom schedule). The earlier `trigger.schedule` form is still read and replaced on the next change.
- **Launch arguments** for screenshots and checks: `--data-root=<folder>`, `--select=<entry or list id>`; `scripts/demo-container.sh` writes a demo container.

## Decisions by the product owner (2026-12-12)

- Build autonomously across milestones; commit and push on green; report at the end (rules in `AGENTS.md`, *Working autonomously*).
- Order stays: tasks first (M1–M2b), then contexts, sessions, MCP, hosts, automations; the iOS app's code is built along and tested in the simulator.
- Notes are edited as Markdown styled in place; Sylvra code is copied and adapted; UI in English only.
- Work content may go into the personal iCloud; local contexts are not a priority.
- Development uses a configurable data folder until the iCloud container is set up with Xcode's automatic signing.

## Decisions by the product owner (2026-12-12, second interview)

- **Order:** first usable every day — trust fix, background helper, release build and self-update; then the styled Markdown editor, the review of knowledge proposals, Remote Control and the detachable terminal; then the iOS app.
- **iOS target and helper build phases:** added by the agent in `project.pbxproj` (checked with a build), not by hand in Xcode.
- **Claude's trust dialog:** Mina marks its own worktrees as trusted in Claude Code's configuration (`~/.claude.json`): only those paths, only that key, written atomically with a backup.
- **Remote Control:** can be set on every level with fallback — Settings (default off) → group → list → task — and overridden when starting a session.
- **Week calendar in V1** (asked for by the user, 2026-12-12; it was listed as later): Mac only for now. Dragging moves the planning date and keeps the distance between start and due.
- **Contexts on the iPhone:** the iOS task detail shows the task's effective contexts, adds and removes its own, and under *Run on its host* says which Mac starts it, or what is missing (no host, running not allowed). Hosts and running stay set on the Mac, in the context.
- **Starting a session from the iPhone:** the iPhone's task detail has a *Session* section in place of the *Run on its host* toggle: *Start on <Mac>* marks the task to run (`run: true`), and the Mac its context names picks it up (product rules 3 and 4; Mina has to be open there, the helper does not pick up tasks). The section then says it waits, shows the state that Mac wrote, or why no Mac can start it. A task a Mac already ran is not started again from the iPhone (its status claims it).
- **iCloud placeholders:** files iCloud has not downloaded yet (always possible on the iPhone, on a Mac that optimizes storage) are hidden `.<name>.icloud` stubs. The file system lists them by their real name and starts their download; the coordinated read waits for it. Before, they were skipped as hidden files, so contexts, groups and list settings made on the Mac could be missing on the iPhone.
- **iPhone launch and live updates:** on launch the iPhone first shows the files as they are on the device (read without coordination, from the iCloud path found last time), then reads them coordinated, which waits for iCloud. While the app is in front an `NSMetadataQuery` on the container downloads files that are not current and reloads when iCloud brings changes, so pull to refresh is no longer needed for that; it stops in the background. The time of the read is logged (category `mobile`).
- **Siri and Shortcuts (App Intents):** *Add Task* (text with the capture field's syntax, optional list), *Open Meeting Note* (the meeting on now or the next one today; writes the note if there is none), *Open Today*, *Show What Needs Me*, with Siri phrases (*"Add a task in Mina"*, *"Open my meeting note in Mina"*). They go through the app's one model, so the iPhone still only writes tasks.
- **Dictation in the capture bar:** a microphone in the empty capture field dictates a task (speech recognition on the device where it can, stops after a pause); the text stays in the field to be checked and added. Voice commands beyond capture are left to Siri and the intents.

- **Self-update:** ported from Sylvra (`FeatureUpdates`): GitHub releases of `mduu/mina` (`Mina-<version>.dmg`), checked at launch and then once a day (Settings can turn it off), installed in place only from an Applications folder after `codesign`/`spctl` and team checks. The card floats at the window's top trailing corner; after *Later* a line at the bottom of the sidebar brings it back.
