# Mina — File formats

Every file Mina keeps in the iCloud container, with an example. Product rules behind it: plain Markdown is the single source of truth, one writer per file, code never goes into iCloud ([`projectidea.md`](projectidea.md), [`architecture.md`](architecture.md) §4).

## 1. Principles

- **Markdown with YAML frontmatter**, UTF-8, LF line endings: the common format for metadata in Markdown, understood by editors, GitHub and agents. The frontmatter holds what Mina needs to find and sort; the body holds what people write.
- **Parsed with a library** ([Yams](https://github.com/jpsim/Yams)), never with an own YAML parser.
- **Stable IDs**: every task, list, context, topic, automation and host has an `id` of 8 lowercase characters (Crockford base32, for example `7k3m9pqa`). Links between files use IDs, never titles or paths.
- **File names are set once** at creation, from the title plus the ID (`clean-up-feed-tracking-7k3m9pqa.md`), and never renamed afterwards: renaming in iCloud risks conflicts. The `title` in the frontmatter is authoritative.
- **One writer per file**: tasks, lists, contexts, knowledge and automations are written by the user (in the Mac or iOS app, or any editor). Everything a host writes lives under `hosts/<host-id>/`. Any device may create a new file.
- **Agents propose**: what an agent adds to a task (notes, steps, links) or to knowledge lands in its host's files and shows in the task with the AI accent until the user accepts it into the task's own file.
- **Valid YAML**: a value containing `: ` (colon and space) or starting with a special character must be quoted (`summary: "The domain: payments"`); Mina quotes such values itself. A file that is not valid YAML is shown as unreadable and never rewritten.
- **Round-trip safe**: Mina keeps unknown frontmatter keys and their order, and never changes the body unless the user edits it. It writes the frontmatter in one canonical form: comments inside the frontmatter are not kept. Files edited by hand or by other tools stay valid.
- **Nothing generated in the container**: indexes (for example the knowledge index) are built in memory and served through the app, the CLI and the MCP server.

## 2. Layout

```
<container>/Documents/          (~/.mina points here)
├── mina.md                    Format version, theme
├── inbox/                      Built-in list without settings
│   └── <task>.md
├── groups/<group>.md           A group of lists, with its contexts
├── lists/
│   └── <list-slug>/            A list is a folder
│       ├── _list.md            The list's settings
│       └── <task>.md           One file per task
├── contexts/<context>.md
├── knowledge/
│   └── <topic-slug>/
│       ├── _topic.md
│       ├── <page>.md
│       └── memory/<date>-<slug>.md
├── automations/<automation>.md
└── hosts/<host-id>/            Written only by that host
    ├── host.md
    ├── status/<task-id>.md     State of the task on this host
    ├── runs/<run-id>.md        One file per automation run, with its result
    ├── automations/<id>.md     State of an automation run by this host (cursor)
    └── proposals/<id>.md       Knowledge proposed by agents
```

**Local contexts** *(planned; the key is kept, but nothing is local yet and the app offers no switch)* (`local: true`) keep their files out of iCloud: the host stores them in `~/Library/Application Support/Mina/local/` with the same layout (`lists/`, `contexts/`, `knowledge/`). `MinaStore` indexes both roots as one. For the iOS app, the host's status files of these tasks carry the task's `title`.

## 3. `mina.md`

```markdown
---
format: 1
theme: terracotta
done-retention-months: 4
minutes-retention-months: 0
run-retention-days: 30
contexts: [m9e2t4hb]
notifications:
  due-ahead: 1d
  day-time: "09:00"
---
```

`done-retention-months`: how long done tasks are kept (§10); `minutes-retention-months` the same for meeting minutes (`0`: keep). `run-retention-days`: how long each Mac keeps the files of its automation runs (default 30, `0`: keep); each Mac deletes only its own (in the app once a day, in the helper on its passes), never a run still running and never the latest run of an automation. `remote-control`: whether sessions start with Remote Control unless a group, list or task says otherwise (absent: off). `contexts`: the personal context(s) every list and task inherits (the top of the inheritance: settings → group → list → task). `notifications.due-ahead`: the heads-up before a due date (`0` turns it off); `day-time`: the time used for start dates, due dates and relative reminders that have no time. Which devices notify, which notification kinds are on, which calendars are *mine* and to which group each belongs are settings of each device (`UserDefaults`), not of the container: calendar IDs differ per device. `format` is the version of these formats. A migration carries the version it upgrades to and the version after which it is removed; migrations never run on every launch.

## 4. Task

`lists/team/clean-up-feed-tracking-7k3m9pqa.md`

```markdown
---
id: 7k3m9pqa
title: Clean up feed tracking
created: 2026-12-11T09:12:00+01:00
start: 2026-12-15
due: 2026-12-18
remind: [-1d, 2026-12-16T14:00:00+01:00]
estimate: 2h
flagged: true
tags: [cleanup]
order: a3
contexts: [k2v8w1rd]
run: true
---
Remove the old feed tracking events. Check first who still reads them.

- [x] Review the tickets
- [ ] Open the pull request
```

| Key | Meaning |
|---|---|
| `id`, `title`, `created` | Required. |
| `start` | When the task should show up: date or date and time. Before it, the task is not in *Today*; its list shows it in a collapsed *Starts later* section, and it waits in *Scheduled*. A start time also notifies (*time to start*). |
| `due` | When it must be done: date (`2026-12-18`) or date and time (`2026-12-18T14:00:00+01:00`). Tasks with `start` or `due` appear in *Scheduled*. |
| `remind` | Reminders: each entry is a date and time, or an offset relative to `due` (`-1d`, `-2h`) or to `start` (`start-30m`). Offsets of date-only dates count from `day-time`. |
| `estimate` | Effort for me and Claude together: a duration (`30m`, `2h`, `1d` = one working day of 8 hours). |
| `flagged`, `tags` | As in Reminders. |
| `order` | Position in the list as a fractional index (`a3` sorts between `a2` and `a4`; moving a task rewrites only its own file). |
| `contexts` | Contexts added to the list's ones. `contexts-removed` lists inherited contexts this task does not use. |
| `remote-control` | `true`/`false`: start this task's sessions with Claude Code's Remote Control. Absent: inherit from the list, its group and `mina.md`. |
| `references` | Single references of the task's own, same shape as in a context (§6). |
| `run` | `true`: the task may be picked up and run by the host of its context (if that context allows running). The user sets it; a host never does. |
| `done` | Time it was ticked off. Absent: open. |
| `repeat` | Makes the task recurring (§4.1). |
| `source` | Where the task came from, if from outside: `key` (unique, for example `teams:<team>/<channel>/<message>`) and `url` (opens the item, for example the Teams message). Mina never creates a second task with the same `key`. |
| `meeting` | Links the task to a meeting: it is that meeting's note (§4.2). |

**Body**: the notes. Top-level checkbox items (`- [ ]`, `- [x]`) are the task's **steps**. When a task runs, its title, notes and steps are the prompt.

### 4.1 Recurring tasks

```yaml
repeat:
  every: 1w            # 1d, 2w, 1m, 1y …
  on: [mon, thu]       # optional: weekdays (weekly), or days of the month (monthly: [1, 15])
  from: due            # due: next date from the due date; done: from the time it was ticked off
  until: 2027-06-30    # optional
last-done: 2026-12-08T17:20:00+01:00
```

Ticking off a recurring task does not set `done`: it moves `start` and `due` (and absolute reminders) to the next occurrence, keeping their distance, unticks the steps and sets `last-done`. A recurring task without `start` and `due` counts from the day it is ticked off. The rule is plain YAML instead of an iCalendar `RRULE` string, so people and agents can read and write it; it maps onto the same model.

### 4.2 Meeting notes

```yaml
meeting:
  event: 7B1C3F0E-2A44-4D1B-9C3E-5D8A0F6B1E22   # the event's external identifier
  at: 2026-12-15T10:00:00+01:00                  # start of this occurrence
  title: Weekly sync                             # to find it again if the identifier changes
  series: true                                   # follow the recurring meeting
```

- `due` is set to the meeting's start (for an all-day meeting its day, without a time); `start` is open (notes are often begun days ahead).
- The event is found by its external identifier (`calendarItemExternalIdentifier`), the one EventKit keeps across devices; occurrences of a series share it, so `at` tells them apart. If the identifier is not found (some accounts change it), Mina matches by `title` and `at` and asks when in doubt.
- A meeting note is created in the list set for its calendar's group (a setting, for example *Meetings* in the group *Work*), or in the *Inbox*. A list in a local context keeps work notes off iCloud.
- **One-off meeting**: after the meeting the note shows as *past meeting*, not as overdue, until it is ticked off. Ticked off, it is that meeting's **minutes**.
- **Series** (`series: true`): ticking it off after a meeting writes the **minutes** of that occurrence as a new, done task file (same `meeting` with that `at`, `series` absent, the whole note as it was), then moves `at` and `due` of the series note to the next occurrence and keeps only its open checklist items.
- **Minutes are kept**: done tasks with `meeting` are not deleted by the retention of done tasks (§10), only by `minutes-retention-months` in `mina.md` (default `0`: keep).

## 5. List settings: `_list.md`

`lists/team/_list.md`

```markdown
---
id: q4n2c7xe
title: Team
group: w3b6n8qd
order: a1
contexts: [k2v8w1rd]
contexts-removed: []
---
Work for the team. Optional description.
```

The folder name is set once from the title; the `title` here is authoritative. `group` is the ID of its group (absent: no group). `contexts` are added to the group's, `contexts-removed` lists the group's contexts this list does not use. `inbox/` is a built-in list without `_list.md`. `remote-control` (optional, on lists and groups) sets Remote Control for their tasks' sessions, as on tasks.

### 5.1 Group

`groups/work-w3b6n8qd.md`

```markdown
---
id: w3b6n8qd
title: Work
order: a1
contexts: [t5h1q9zc]
---
```

A group orders lists in the sidebar and passes its contexts to them. Groups are files, not folders, so moving a list to another group changes one key instead of renaming a folder in iCloud.

## 6. Context

`contexts/team-k2v8w1rd.md`

```markdown
---
id: k2v8w1rd
name: Team
host: h7pc3m2a
local: false
run:
  allowed: true
  tools: [Read, Grep, Glob, Edit, "Bash(git *)", "Bash(gh pr *)"]
  limit-minutes: 30
repositories:
  - github: example/feed-service
    working: true
  - github: example/shared-contracts
  - path: ~/Dev/Git/scratch
knowledge: [b9t4m6qz]
documents:
  - path: ~/Documents/Specs/feed-ranking.pdf
---
We own the feed and its ranking. Pull requests need one review from the team.
```

| Key | Meaning |
|---|---|
| `host` | The host its tasks run on (`hosts/<id>/host.md`). |
| `local` | `true`: the context and every list that uses it stay on that host (§2). |
| `run.allowed` | Tasks of this context may run on its host at all. |
| `run.tools` | Tools an automation run may use without asking, in Claude Code's permission rule syntax, on top of what the user's Claude Code settings on that Mac allow. Mina's own MCP tools are always allowed. Interactive sessions ask in their terminal instead. |
| `run.mcp` | Not used: sessions and runs get every MCP server configured in Claude Code on the host, and Mina's own. Mina keeps the key when it is there. |
| `run.limit-minutes` | Time limit for automation runs. |
| `repositories` | `github: owner/repo` (each host maps it to its own clone) or `path:` (only on this context's host). `working: true` marks the repository the session's worktree is made from; at most one. |
| `knowledge` | Topic IDs. |
| `documents` | Paths on the context's host; only referenced, never copied. |

**Body**: the context's notes, given to every session of the context.

## 7. Knowledge

`knowledge/payments/_topic.md`

```markdown
---
id: b9t4m6qz
title: Payments
summary: "The payment domain my team owns: checkout, refunds, providers."
tags: [domain]
---
```

`knowledge/payments/refunds.md`

```markdown
---
title: Refunds
summary: How refunds flow from the shop to the payment provider and back.
tags: [process]
related: [providers]
updated: 2026-12-02
---
A refund starts in the shop's back office …
```

`knowledge/payments/memory/2026-12-09-refund-retries.md`

```markdown
---
date: 2026-12-09
source: 7k3m9pqa
summary: Refund retries are capped at three; more caused duplicate payouts.
---
Found while fixing the retry job …
```

- A page stays under 20 KB. `summary` is one line; the knowledge index is one line per page built from it.
- Memory entries record a decision or insight with its date and source (a task ID).

## 8. Automation

`automations/morning-alerts-r5j8d2nw.md`

```markdown
---
id: r5j8d2nw
title: Morning alerts
contexts: [s4c8r2tc]
trigger:
  cron: "0 8 * * 1-5"
enabled: true
---
Check the alerts channel for new alerts since the last run and add a task for each one that needs me.
```

**Body**: the prompt. `contexts` (and `contexts-removed` for personal contexts it leaves out) work as for a task: they add host, tools, limits and knowledge, and the context that names a host and allows running decides which Mac runs it. Files written before automations had their own prompt have a `task` instead, whose title, notes and contexts were the prompt; the Mac app moves them into the automation, removes `task` and ticks the task off (the Logbook keeps it). `trigger.cron` is a cron expression in local time (`minute hour day-of-month month day-of-week`, with lists, ranges, steps and weekday names; `0` and `7` are Sunday), or a list of them: it runs at every time any of them names (`[0 8-18 * * *, 30 8-17 * * *]` is every 30 minutes from 8:00 to 18:00). Mina's schedule builder writes it; anything the builder cannot show (days of the month, months) stays valid and is shown as a custom schedule. Files written before cron use `trigger.schedule` (`days`, `at`, or `every` `from` … `until`); Mina reads them and writes `cron` on the next change. `enabled` (default `true`) pauses it; `briefing: true` marks the one automation whose latest result shows on *Today* (only a result of the same day). Other triggers later add keys under `trigger`.

The **note from Claude** in the briefing is an automation like any other, set up in the settings' *Briefing* tab (not listed with the other automations): its prompt asks for a note of at most three sentences and it gets the Mina MCP tools to read *Today*, *Scheduled* and the calendar. Its latest run's result is shown in the briefing on top of *Today*, as long as it ran that day. The briefing itself is not stored: Mina works it out from the files. An automation still carrying the old briefing template (which asked for the whole briefing) gets the note's prompt; a prompt the user changed stays.

## 9. Host files

Everything under `hosts/<host-id>/` is written only by that host.

`hosts/h7pc3m2a/host.md`

```markdown
---
id: h7pc3m2a
name: Work MacBook
last-seen: 2026-12-11T10:42:00+01:00
agents:
  - claude-code 2.1.345
max-sessions: 4
mcp: [monitoring, chat]
---
```

`mcp` lists the names of MCP servers available on this host; their configuration stays in the user's Claude Code settings and never enters the container.

`hosts/h7pc3m2a/status/7k3m9pqa.md`

```markdown
---
task: 7k3m9pqa
state: needs-you
updated: 2026-12-11T10:40:12+01:00
session: 3f1c9a2e-0d4b-4c55-9a51-1f0e7b2c8d10
remote-session: session_01AbCdEf
pull-request: https://github.com/example/feed-service/pull/412
question: Remove the two events the checkout still reads?
failures: 0
proposed-estimate: 3h
---
## Proposed steps

- [ ] Ask the checkout team before removing `feed_impression`

## Notes

The checkout still reads `feed_impression` and `feed_click`.
```

`remote-session` is the Remote Control session id while the session is connected (Claude Code gives it to hooks as `CLAUDE_CODE_BRIDGE_SESSION_ID`); the iPhone opens `https://claude.ai/code/<id>` to answer in the Claude app.

| `state` | Meaning |
|---|---|
| `claimed` | The host took the task; the session starts. |
| `running` | The session works. |
| `needs-you` | A question or approval is open (`question`), or Claude finished its turn and the next step is the user's. |
| `idle` | Started but not worked yet, or ended when Mina quit and can be resumed. |
| `done` | Finished; the task waits for review. |
| `failed` | `reason` says why; after two failures in a row an *Inbox* entry. |
| `limited` | The Claude usage limit was reached; `resumes` holds the reset time if known. Not a failure. |

The body holds what agents added (AI content): proposed steps, notes. `proposed-estimate` is an agent's estimate, shown with the AI accent until the user accepts it into the task's `estimate`. For tasks of local contexts the file also carries `title`.

A session started outside Mina and linked to the task (`/mina-start`, `/mina-link`) adds `external: true` and `directory` (the folder it runs in, to resume it there).

`hosts/h7pc3m2a/runs/2026-12-11-0800-r5j8d2nw.md`: one file per automation run, frontmatter `automation`, `task` (only for automations that still run a task), `started`, `finished`, `state`, `session`, `directory` (the folder the agent worked in, so the run can be continued as a session there) and `pid` (only while it runs, so the app can stop a run the helper started); the body is the result for review. Runs older than `run-retention-days` (`mina.md`) are deleted by their host.

`hosts/h7pc3m2a/automations/r5j8d2nw.md`: the automation's state on this host — frontmatter with free keys the automation sets through the MCP server (for example `cursor: 2026-12-12T09:41:00Z`), and `updated`. Only the host that runs the automation writes it.

`hosts/h7pc3m2a/proposals/<id>.md`: a knowledge page or memory entry an agent proposes, with `topic`, `kind` (`page`, `change`, `memory`), `source` and the proposed text. Accepting it writes the knowledge file; accepting or dismissing deletes the proposal, also in another host's folder — the one exception under `hosts/`: a proposal is written once by its host and only decided by the user.

## 10. Deleting

- **Delete** works for every task, open or done: after a confirmation the file is removed for good. ⌘Z undoes it while the app runs.
- **Clear completed** per list, as in Reminders: deletes all done tasks of the list after a confirmation that names their number.
- **Retention** *(planned; the setting is read but nothing is deleted yet)*: done tasks are deleted automatically once they have been done for longer than the retention period (`done-retention-months` in `mina.md`, set in Mina's settings, **default 4 months**; `0` turns it off). Done tasks are rarely of interest after a few months; this keeps the container small.
  - A Mac running Mina deletes them at launch and once a day. Deleting is idempotent, so two Macs doing it at once do no harm; the iOS app does not delete.
  - Never deleted automatically: a task an automation runs, a task with a running session, and meeting minutes (they have their own `minutes-retention-months`, default `0` = keep; §4.2).
  - Automation runs (`hosts/<id>/runs/`) have their own period, `run-retention-days` (§3), and are deleted already: each host deletes its own, never a running one and never an automation's latest; with an unreadable `mina.md` nothing is deleted.
- Until then, done tasks stay in their list folder.
- Each host removes its own status and run files of deleted tasks; worktrees follow the cleanup rules in [`architecture.md`](architecture.md) §5.3. Deleting a list or context asks what happens to its tasks.

## 11. Open questions

- **Requests from iOS** (V2): `requests/<id>.md` as new files the host processes.
