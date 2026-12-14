# Mina — Session host

How Mina runs interactive Claude Code sessions and automation runs, what the user sees of them, and how they end. Product context: [`projectidea.md`](projectidea.md) §5.3 and §5.4.

## 1. Decision

| Work | Runs in | Lives while |
|---|---|---|
| **Interactive session** (a task's terminal) | The Mina app, one pseudo-terminal (PTY) per session | The app runs. Closing the window keeps the app in the menu bar and the sessions running; quitting the app ends them after a confirmation. |
| **Automation run** (headless) | The Mina background helper, started by launchd | The run finishes, fails, hits its limit or is stopped. Independent of the app. |

*(planned)* Interactive sessions sit behind a `SessionHost` protocol, so a host outside the app (§6) can replace the in-app host later without changes to the features that use it. As built, `SessionHub` and the terminal store host them in the app.

**Why:** simple, transparent (Mina owns and shows every process), no external dependency, terminal behaviour without surprises. A conversation is never lost when the app ends: Claude Code stores it and Mina resumes it with `claude --resume`. Only the work in progress stops.

## 2. Requirements

### 2.1 Transparency (must)
- Every running session and automation run is listed in **one place in the menu bar**: task, host state (running, needs you, idle), runtime. The list is there also with the window closed.
- Each entry has **Stop**; the list has **Stop all**. Stop sends an interrupt first and terminates the process after a grace period (for example 5 s).
- **Quitting Mina** with sessions running shows them and offers: *Stop all and quit*, *Keep in menu bar*, *Cancel*. Never a silent kill, never a silent keep.
- No process outlives what is shown: when Mina starts, it finds sessions left over from a crash (by their recorded process IDs), shows them and offers to stop them or resume their conversations.
- Each process Mina starts is a child of the app or the helper and carries the task ID in its name, so it can be found in Activity Monitor.

### 2.2 Lifecycle (must)
- Start a session from a task, in the worktree of the context's working repository, with a connection to Mina's shared MCP server (scoped by a session token), only the MCP servers its context names, and the hooks that report status. *(Planned: limiting the MCP servers to those the context names.)*
- Status comes from Claude Code hooks: **running**, **needs you** (an open question or approval, or Claude finished its turn — `Stop` — and the next step is the user's), **idle** (started but not worked yet, or ended when Mina quit), **done**, **failed**. One component (`SessionHub` with `SessionStateMachine`) derives it; no other component interprets hook events.
- **Resume**: a session that ended (app quit, crash, stop) can be resumed from its task; Mina passes the stored Claude session ID.
- **Limits**: a maximum number of parallel sessions per host (from the host file); further starts queue visibly.
- **Cancel**: every start, queue entry and run can be cancelled.

### 2.3 Terminal (must)
- A full terminal in the task's detail, detachable into its own window; scrollback kept while the session runs.
- Input from the reply field goes into the session's PTY.

### 2.4 Remote access
- **Remote Control** (should): a session can be started with Claude Code's Remote Control (`--remote-control <name>`, named after the task). It is then visible in claude.ai/code and the Claude apps for as long as the session runs, which in V1 means as long as the app runs.
- **External terminal** (should): *Continue in Ghostty* ends the session in Mina and opens the external terminal in the worktree with `claude --resume <id>` and the same hooks and MCP server. Mina keeps showing the status and takes the session back on request.
- **Live view in Mina and an external terminal at once** (optional): needs a host that several clients can attach to (§6). Not in V1.
- **Answers from the iPhone**: through Remote Control in the Claude app. `mina hook` records the Remote Control session id Claude Code gives hooks (`CLAUDE_CODE_BRIDGE_SESSION_ID`), the Mac writes it into the task's status file (`remote-session`), and the iPhone's *Waiting for you* card offers *Open in Claude* (`https://claude.ai/code/<id>`). Whether that link opens the Claude app right in the session is not documented; to check on a device. Without the id the card says to answer on the Mac.

## 3. Automation runs

- The helper is a small executable inside `Mina.app`, registered as a launch agent with `SMAppService`. macOS lists it under *System Settings → General → Login Items*, where the user can switch it off.
- launchd starts it every minute (`StartInterval` 60, and once on wake, to catch up missed runs). A pass without due work reads only the automations and runs (about 20 ms) and exits. A due run (its latest scheduled time passed without a run since, at most six hours ago) runs `claude -p --output-format stream-json` with the automation's prompt and contexts, allowed tools and limits, the prompt after `--` (the tool and MCP options take several values), writes the run's state and result into the run's own file, and the helper exits.
- The app tells the helper where the data lives in `Application Support/Mina/helper.json`, written only when the app runs on its normal data root. While the helper is on, the app arms no timer of its own; *Run Now* still runs in the app. The app stops a helper's run by the agent's process id stored in the run file while it runs.
- The app shows runs from these files; while it runs, it also lists them in the menu bar and can stop them. With the app closed, the helper posts a notification when a run finishes or fails.
- A run can be continued as an interactive session in the app (`claude --resume <id>`).

### 3.1 When the Claude usage limit is reached

Mina itself uses no tokens; only sessions, automation runs and the AI briefing do. When the plan's usage limit (or the API credit) runs out:

- **Everything without an agent keeps working**: tasks, lists, dates, reminders, notifications, calendar, meeting notes, knowledge, contexts, the iOS app. *Today* shows its columns without the AI briefing (it shows when the last one was written).
- **An interactive session** stops at Claude Code's limit message in its terminal and keeps its state; it is marked *limit reached* (not *failed*), with the reset time if Claude Code names one. It can be resumed after the reset with one click (`claude --resume`).
- **An automation run** that hits the limit ends as *limit reached*, does not count as a failure (no *Inbox* entry after two of them), and is retried once after the reset time, or at the next schedule if that comes first.
- **No new runs** start on that host while the limit is known to be reached; tasks marked to run wait in a queue and the menu bar says *Claude limit reached until 15:00*. Starting a session by hand is still possible (Claude Code may refuse it).
- One notification per limit, not one per session.
- Detection: the `rate_limit_event` lines of Claude Code's stream-json output (as Sylvra reads them for its usage rings: per window `utilization`, `resets_at` and `status`; anything other than `allowed` or `allowed_warning` means blocked), plus the run's error result. Automation runs and the usage probe produce them; for interactive sessions it is to verify in M4 whether hooks report the limit, since Mina must not parse terminal text.

## 4. Security

- Processes are started with argument arrays, never shell strings built from task titles, paths or branch names.
- A host runs only tasks marked to run whose context names it and allows running (product rule 4); automation runs get only the tools their context allows.
- The MCP endpoint accepts only sessions Mina started (a per-session token in the session's `--mcp-config` file, mode 0600); hooks only append to the session's own log file.

## 5. Out of scope (V1)

- Sessions that survive quitting, updating or crashing the app.
- Live view in several terminals at once.
- Agents other than Claude Code (later behind the `AgentProvider` protocol).

## 6. Later: a host outside the app

If sessions must survive quitting, updating or crashing the app, the `SessionHost` protocol gets a second implementation. The transparency requirements (§2.1) apply unchanged.

| | Mina helper with its own PTYs | tmux |
|---|---|---|
| Survives quit, update, crash of the app | yes | yes |
| Live view in an external terminal | with an own `mina attach` command | yes (`tmux attach`) |
| Transparency | full: Mina owns the processes | weak: an invisible server that needs `tmux ls` |
| Dependency | none | Homebrew, own configuration |
| Terminal behaviour | like a normal terminal | tmux draws the screen itself: scrolling, selection, mouse and colours differ; own key bindings |
| Effort | large: PTYs, scrollback, reattach protocol | small to medium; the integration is known to be fragile |

Preference: the Mina helper, because transparency is a requirement and tmux's terminal behaviour would show through in the app.
