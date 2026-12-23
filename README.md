<p align="center">
  <img src="specs/design/app-icon-reference.png" alt="Mina app icon" width="128">
</p>

<h1 align="center">Mina</h1>

Mina is a native macOS app for tasks, notes and Claude Code sessions. It keeps all its data as Markdown files in iCloud Drive. An iOS app reads and writes the same files.

With Mina, you can:

- Keep tasks in lists, and plan them together with the meetings in your calendar.
- Start a Claude Code session from a task. Mina makes a git worktree and gives the context of the task to the session.
- Run prompts on a schedule.
- Keep knowledge pages that agents can read through an MCP server.

Mina has no server and no telemetry. It is a personal tool, and it is not a project management tool for teams.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/mina-today-dark.png"><img src="docs/readme/mina-today.png" alt="The Today view: meetings, tasks that are due, and the briefing" width="100%"></picture>
</p>

## Status

Mina is in development. File formats and functions can change. The [roadmap](specs/roadmap.md) shows the status of each milestone.

- **macOS:** builds are on [GitHub Releases](https://github.com/mduu/mina/releases/latest).
- **iOS:** the app is in TestFlight tests. There is no public version.

## Requirements

- A Mac with Apple silicon and macOS 27 or later.
- iCloud Drive, to share the data between devices. You can also use a local folder.
- [Claude Code](https://docs.claude.com/en/docs/claude-code), installed and logged in. Only sessions and automations use it.
- iOS 27 or later for the iOS app.

## Install

1. Download the DMG from the [latest release](https://github.com/mduu/mina/releases/latest).
2. Open the DMG.
3. Move Mina to the Applications folder.

The DMG is signed and notarized. Mina can install later versions from GitHub Releases.

## How it works

### Files

Each task is one Markdown file with YAML frontmatter. This is an example:

```markdown
---
id: 7k3m9pqa
title: Clean up feed tracking
created: 2026-12-11T09:12:00+01:00
due: 2026-12-18
estimate: 2h
contexts: [k2v8w1rd]
---
Remove the old feed tracking events. Check first who still reads them.

- [x] Review the tickets
- [ ] Open the pull request
```

Lists, contexts, knowledge pages and automations use the same format. You can change the files with an editor or a script. Mina watches the folder and shows the changes.

To prevent sync conflicts, each Mac writes the status of its sessions and runs only to its own files. Worktrees, logs and other local data stay in `~/Library/Application Support/Mina/`. Refer to [file formats](specs/file_formats.md) for all files and keys.

### Tasks and planning

- A task can have notes, steps, a start date, a due date, reminders, an estimate and a repeat rule.
- **Today** shows the tasks that are due and the meetings of the day. It compares the task estimates with the free time between the meetings.
- **Week** shows tasks and meetings in a calendar. Drag a task to a day or a time to plan it.
- A meeting can have a note with points to discuss. You can start a session from a meeting.
- Mina reads meetings from the macOS calendar (EventKit).

### Contexts

A context tells a session what it must know. It contains repositories, knowledge topics, notes and documents. It can also set the Mac, the permitted tools and the time limit for a run.

You can set contexts in the settings, on a group, on a list or on a task. A task inherits the contexts of the levels above it. You can remove an inherited context from a list or a task.

<p align="center">
  <img src="docs/readme/mina-contexts.png" alt="A context with its repositories, knowledge topic and notes" width="80%">
</p>

### Claude Code sessions

When you start a session from a task, Mina does these steps:

1. It makes a git worktree on a new branch, if the context has a repository. It does not change your working copy.
2. It starts `claude` in a built-in terminal.
3. It gives the task, the steps and the context to the session.
4. It connects the session to the MCP server of Mina.

Mina uses Claude Code hooks to find the state of a session. If a session waits for you, Mina shows it in the menu bar and sends a notification.

You can resume a session, or continue it in a different terminal app. If you quit Mina, the sessions that run in Mina stop. You can resume them later.

You can also link a session that you started outside Mina. First, connect Claude Code in the settings of Mina. Then use these commands in a session:

| Command | Function |
|---|---|
| `/mina-start` | Adds a task and links the session to it. |
| `/mina-link` | Links the session to an existing task. |
| `/mina-task` | Adds a task. |

<p align="center">
  <img src="docs/readme/mina-list.png" alt="A list with its tasks, and the details of a task with the Start Session button" width="80%">
</p>

### Automations

An automation is a prompt with a cron schedule and contexts. A small helper app runs it with `claude -p`. `launchd` starts the helper, thus automations also run when Mina is closed.

Mina shows each run and its result. You can stop a run, or continue it as a session.

### Knowledge

Knowledge has topics. A topic contains pages and memory entries. A memory entry records a decision or a fact, with its date and its source.

An agent cannot change the knowledge directly through Mina. It sends a proposal, and you accept or reject it. Notes, steps and estimates that an agent adds to a task are also proposals.

### MCP server

The app gives its sessions an MCP server on the loopback interface. Each session has its own token. For other sessions, `mina mcp` gives the same tools over stdio.

A session that Mina starts for a task can read only that task, its contexts and their knowledge. It can tick off only that task. A session that started without a task can read all of Mina and tick off any task. Examples are a Claude Code session outside Mina with `mina mcp`, or an automation without a task. Thus you can ask such a session questions about your tasks, knowledge and automations.

A meeting note is not a to-do. The tools show it with its meeting, and the note of a past meeting needs nothing.

| Tools | Function |
|---|---|
| `context_index`, `context_read`, `knowledge_search` | Read the context and the knowledge. |
| `mina_overview`, `task_find`, `task_read`, `task_list`, `plan_read` | Find and read lists, contexts and tasks, and read the plan of a period with its meetings and their notes. |
| `automation_list`, `automation_read` | Read the automations and the results of their last runs. |
| `task_add`, `task_start`, `session_link` | Add a task, or link a session to a task. |
| `task_done` | Tick off a task that the user says is done, or reopen it. |
| `task_note`, `task_estimate`, `task_link` | Propose notes, steps and an estimate, or link a pull request. |
| `knowledge_propose` | Propose a page, a change or a memory entry. |
| `ask_user` | Ask the user a question. |
| `automation_state_get`, `automation_state_set` | Keep data between the runs of an automation. |

### More than one Mac

A context sets the Mac on which its work can run. A Mac does not run automations that are assigned to a different Mac.

### iOS app

With the iOS app, you can add and change tasks, lists and knowledge. You can also see the state of the sessions on your Macs. The iOS app does not run agents. It can only ask a Mac to start a session, and Mina must be open on that Mac.

## Build from source

You must have the latest version of Xcode. [SwiftLint](https://github.com/realm/SwiftLint) is necessary for the lint script.

1. Clone the repository.
2. Open `Mina.xcodeproj` in Xcode.
3. Run the *Mina* scheme.

Use these scripts during development:

```bash
scripts/test.sh     # run the package tests, build the macOS app and the iOS app
scripts/lint.sh     # run SwiftLint and the swift-format check
scripts/format.sh   # format the code
```

To try Mina with sample data, quit Mina first. Then run these commands:

```bash
scripts/demo-data.py /tmp/mina-demo
open -a Mina --args --data-root=/tmp/mina-demo --demo-calendar
```

**Caution:** `demo-data.py` deletes the target folder before it writes the sample data.

## Code structure

The code is in Swift 6 and SwiftUI. Most of it is in the local Swift package `Packages/MinaKit`.

| Path | Contents |
|---|---|
| `App/` | macOS app target |
| `AppIOS/` | iOS app target |
| `Helper/` | Background helper that runs the automations |
| `Packages/MinaKit/Sources/MinaCore` | Domain models and protocols |
| `Packages/MinaKit/Sources/MinaStore` | All code that reads, indexes and writes the data files |
| `Packages/MinaKit/Sources/AgentAccess` | MCP server and its tools |
| `Packages/MinaKit/Sources/Feature*` | One module for each feature. These modules do not import each other. |
| `Packages/MinaKit/Sources/MinaCLI` | `mina` command line tool |

The package has three direct dependencies: [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), the [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) and [Yams](https://github.com/jpsim/Yams).

## Documentation

- [Project idea](specs/projectidea.md): scope and non-goals
- [Architecture](specs/architecture.md): modules, sessions, MCP, CI and release
- [File formats](specs/file_formats.md): all data files, with examples
- [Session host](specs/session_host.md): how sessions and automations run
- [UX design](specs/ux_design.md): layout, colours and themes
- [Roadmap](specs/roadmap.md) and [backlog](specs/backlog.md)

## Contribute

You can open an issue for a bug or an idea. Only collaborators can open pull requests. Read [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md) first.

Mina has a related app, [Sylvra](https://github.com/mduu/sylvra), for code reviews.

## License

[MIT](LICENSE)
