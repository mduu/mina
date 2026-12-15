<p align="center">
  <img src="specs/design/app-icon-reference.png" alt="Mina app icon (reference)" width="160">
</p>

<h1 align="center">Mina</h1>

<p align="center"><em>Tasks, knowledge and agent sessions, grown into one calm place.</em></p>

Mina is a native macOS app for **tasks with structure**, **knowledge that agents can use**, **automations that run by themselves** and **Claude Code sessions that don't get lost**, with an iPhone app to capture and follow along. It is my personal tool, built around how I work, and the sibling of [Sylvra](https://github.com/mduu/sylvra), my review app. If it fits your way of working too, you're welcome to use it.

Mina is **not a project management tool** and needs no server: everything is plain Markdown in your iCloud Drive that you, your editor and your agents can read and write.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/mina-today-dark.png"><img src="docs/readme/mina-today.png" alt="Mina's Today: the meetings, the briefing on top of the tasks that are due, and the full briefing with what to do first, what to start early and a note from Claude" width="100%"></picture>
</p>

**Why "Mina"?** A short, warm name for a personal assistant: an old German short form of Wilhelmina (*the protector*), and in Japanese 皆 (*mina*) means *all, everyone*: everything in one place. Sylvra and Mina come from the same workshop.

## What it focuses on

### 1. Tasks with structure
- **Lists in groups** (for example *Work* and *Private*), the **Inbox** for whatever comes in and isn't sorted yet, and the smart views **Today**, **Scheduled** and **Week**. Drag lists and groups in the sidebar to order them.
- **A task is more than a title**: notes in Markdown, steps as checkboxes (`- [ ]`), start and due dates (with or without a time), reminders, an effort estimate, a flag, recurrence (*every 3 days*, *every second Monday*).
- **Quick capture** from anywhere with a global shortcut or the menu bar: *"Answer Alex tomorrow 9:00 @checkout"* lands in the right list with its date, in English or German.
- **Drag and drop**: tasks into another list or the Inbox, onto a day or a time in the week calendar.
- **A styled Markdown editor**: headings, bold, code and checklists are shown in place while the text stays plain Markdown. An e-mail pasted from Outlook (or a web page) keeps its lists, links and emphasis as Markdown, and long notes grow instead of scrolling in a small box.
- **⌘K** finds any task, list, page or command.

<p align="center">
  <img src="docs/readme/mina-list.png" alt="A list with its tasks; the task detail with Start Session and Review in Sylvra on top, its steps, dates and the contexts it inherits" width="90%">
</p>

### 2. Planning the day and the week
- **Today in columns**: your meetings from the calendar beside the tasks that are due or overdue; resize the columns as you like.
- **The briefing** on top of Today, written by Mina itself and up to date with every change: the day in figures, the next meeting, what to do first (with an icon for each kind of task, and a click to open it), big tasks due this week to start early, what comes up in the next days when today has room, and what waits in the Inbox to be sorted. When everything is done, it says so. Optionally, Claude adds a short note each morning.
- **Planned against free time**: the estimates of today's tasks against the time between your meetings, with a warning when the day is overbooked.
- **Week calendar**: meetings and tasks of the work week or the full week; drag a task onto a day or a time to plan it.
- **Meetings in detail**: time, place, video link, who is invited and who has accepted, the invitation's text.
- **Meeting notes**: talking points you prepare days ahead as checkboxes (ticked ones move down), a floating note window during the call (also over a full-screen video call), and minutes once you tick the note off. A series note follows the recurring meeting and keeps its open points. Notes belong to their meeting: they don't clutter the Inbox, Today or Scheduled.
- **A session for a meeting**: start Claude Code from a meeting with its notes and a context of your choice, to prepare it or to follow it up, in Mina or in your own terminal.
- **Notifications** for reminders, starts, due dates and meetings, with *Done* and *Snooze*.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/closeup-today-columns-dark.png"><img src="docs/readme/closeup-today-columns.png" alt="The briefing: the day in figures, the next meeting, what to do first, what to start early, the Inbox and a note from Claude" width="48%"></picture>
  <img src="docs/readme/closeup-all-done.png" alt="The briefing when everything on Today is done: a seal, what was ticked off, and what to start early or comes up next" width="48%"><br><br>
  <img src="docs/readme/mina-week.png" alt="The week calendar with meetings and tasks, and the details of a meeting" width="90%"><br><br>
  <img src="docs/readme/closeup-meeting.png" alt="A meeting's details: time, room, video link, attendees and their answers, the agenda" width="45%">
  <img src="docs/readme/closeup-meeting-notes.png" alt="Preparing a meeting: talking points as checkboxes, and a session started with the meeting's notes" width="45%">
</p>

### 3. Contexts: what a session needs to know
- **A context** bundles repositories, knowledge topics, notes, documents and the Mac it runs on, for example *Checkout team* or *Home*.
- **Inherited** from the settings (your personal context: who you are, your tools, your tone) through the group and the list down to the task, and each level shows where it comes from. A list or a task can drop what it doesn't need.
- **A session gets the whole context of its task**: the repositories become its worktree and folders, the notes and knowledge go into its prompt.

<p align="center">
  <img src="docs/readme/mina-contexts.png" alt="A context with its repositories, knowledge topic and notes" width="90%">
</p>

### 4. Claude Code sessions linked to their task
- **Start a session from a task**, with the button on top of the task: Mina makes a worktree of the context's repository (your working copy stays untouched), opens Claude Code in a built-in terminal and hands it the task, its steps and its context.
- **Needs you** first: sessions that wait for an answer or an approval are listed on top, in the menu bar and as a notification, with Claude's question.
- **From Claude**: what the agent proposes (steps, an estimate, notes, the pull request) shows in the task with the AI accent, until you accept it.
- **Resume, restart** (with the conversation or fresh), **continue in your own terminal** (Terminal, iTerm2, Ghostty, Warp …), **detach the terminal** into its own window, or answer from your phone with Claude Code's **Remote Control**.
- **Quick sessions** (⌥⌘N) without a task, in Mina or in your terminal; Mina names them after your first prompt.
- **Sessions started outside Mina** join in: connect Claude Code once in the settings, then `/mina-start` starts a session for a task, `/mina-link` links the running one to a task and `/mina-task` adds a task from within the session, with its context and list.
- **Sessions** in the sidebar: what runs where, in Mina, in a terminal, on another Mac or as an automation, and what ended today.
- **Review in Sylvra**: a task with a pull request opens it in [Sylvra](https://github.com/mduu/sylvra), selected and ready to review, or on GitHub.
- **Your Claude limits at a glance** at the foot of the sidebar: what is left of your 5-hour window and your week.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/readme/closeup-from-claude-dark.png"><img src="docs/readme/closeup-from-claude.png" alt="A task's contexts with their origin, and what Claude proposed: steps, an estimate, notes and the pull request" width="60%"></picture><br><br>
  <img src="docs/readme/closeup-sessions.png" alt="The Sessions overview: running sessions with their state and Mac, and the automation runs that ended today" width="60%">
</p>

### 5. Automations that run by themselves
- **A prompt on a schedule**: weekdays at 7:30, every 30 minutes during working hours, or any cron expression. The automation holds its prompt and its contexts; a context sets the Mac it runs on, the tools and the time limit.
- **Runs in the background**, also with the window closed, through a small helper; every run is visible in the menu bar and can be stopped.
- **Results for review**: new results are counted in the sidebar and listed in *Needs you* until you have read them; continue a run as a session when it needs more.
- **The note from Claude** in the briefing is an automation too: set up in the settings, it reads your Today and the calendar each morning and adds a few sentences on what matters most.

<p align="center">
  <img src="docs/readme/mina-automations.png" alt="An automation with its prompt, its contexts and the Mac it runs on, and its schedule" width="90%">
</p>

### 6. Knowledge that agents can use
- **Topics with pages** (for example a team's domains, systems and processes) and **memory entries**: decisions and insights with their date and the task they came from.
- **Sessions fetch what they need** through Mina's MCP server instead of reading everything up front.
- **Agents propose, you decide**: what an agent wants to add to the knowledge waits as a proposal. Edit it if needed, then accept or dismiss it.

<p align="center">
  <img src="docs/readme/closeup-proposal.png" alt="A memory entry proposed by an agent, with Accept and Dismiss" width="60%">
</p>

### 7. Several Macs, one place
- **Hosts**: each Mac runs only what is assigned to it, for example a work and a private MacBook. A task runs on a Mac only if you mark it to run, and an automation only if it is on; in both cases its context must name that Mac and allow running there.
- **Agent access**: an MCP server and the `mina` command line tool give agents their context on demand and let them write back, as proposals where it matters.
- **Plain files in iCloud Drive**: tasks, lists, contexts, knowledge and automations are Markdown files ([formats](specs/file_formats.md)); code and worktrees never go into iCloud.

### 8. On the iPhone
- **Capture in a second**: a capture bar on every screen, dictation with the microphone, and Siri: *"Add a task in Mina"*, *"Open my meeting note in Mina"*, in English and German.
- **Today on the go**: the same briefing as on the Mac, today's meetings with their details and notes, and the tasks of the day.
- **Edit tasks, lists and knowledge**, with the same contexts as on the Mac.
- **Runs on your Macs**: which sessions wait for you (with Claude's question), which are running, which are done; start a task's session on its Mac, or open it in the Claude app to answer.
- **Reminders** planned on the iPhone itself, with *Done* and *Snooze*.

<p align="center">
  <img src="docs/readme/mina-ios.png" alt="The iPhone app: home with Today, Scheduled and Inbox; Today with the briefing and meetings; the runs on your Macs; a task with its session" width="100%">
</p>

## Principles

- **Plain files.** Everything is Markdown you, your editor and your agents can read and edit. No hidden database.
- **One window, no modes.** Sidebar, list, detail.
- **Explorable.** Few concepts, every action visible, safe to try: you learn Mina by looking around, without a manual.
- **Agents propose, you decide.** AI content is always marked with its own accent.
- **Nothing runs unseen.** Every running session and automation is visible in the menu bar and can be stopped with one click.
- **Fast and light.** Native, instant, and easy on memory and battery.
- **Beautiful.** Three themes in light and dark (Terracotta, Amber, Gold).
- **In English and German**, on the Mac and on the iPhone.

## Status and install

Mina is in development: the Mac app and the iOS app (TestFlight) are built milestone by milestone ([roadmap](specs/roadmap.md)). There is no public release yet.

**Requirements:** a Mac with Apple silicon and macOS 27 or later, iCloud Drive; for sessions and automations [Claude Code](https://docs.claude.com/en/docs/claude-code), installed and logged in. The iPhone app needs iOS 27.

**Build it yourself:** open `Mina.xcodeproj` in Xcode and run the *Mina* scheme. To look around with made-up data:

```bash
scripts/demo-data.py /tmp/mina-demo
open -a Mina --args --data-root=/tmp/mina-demo --demo-calendar
```

## Design

The design lives in [`specs/`](specs/):

- [Project idea](specs/projectidea.md): vision, core features and non-goals.
- [Architecture](specs/architecture.md): modules, the one core, sessions, MCP, CI and release.
- [File formats](specs/file_formats.md): every file in the iCloud container, with examples.
- [Session host](specs/session_host.md): how sessions and automations run, and how they stay visible.
- [UX design](specs/ux_design.md): layout, colour system, themes and app icon, with an [interactive theme preview](specs/design/themes.html).
- [Roadmap](specs/roadmap.md) and [backlog](specs/backlog.md).

## Contributing

Issues are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md). Agents and humans follow [AGENTS.md](AGENTS.md).

## License

[MIT](LICENSE)
