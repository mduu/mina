# Mina — Project Idea

> *Mina* — a short, warm name for a personal assistant: an old German short form of Wilhelmina (*the protector*), and in Japanese 皆 (*mina*) means *all, everyone* — everything in one place. It sounds the same in German and English. A sibling of [Sylvra](https://github.com/mduu/sylvra) and Lima, from the same workshop.
> **Mood:** one calm place where work grows and nothing gets lost.

## 1. Vision

Mina is a native macOS app for **tasks with structure**, **knowledge that agents can use**, **automations that run by themselves** and **Claude Code sessions that stay linked to their task**. An iOS app follows as a remote client.

Taken together, Mina is a **digital personal assistant**, for anyone who organises their work, with a focus on the software industry, where much work is technical, software gets written and many tools and agents are at hand: it knows what is due, what should start today and which meetings are coming; it reminds me at the right time, briefs me on the day and the week, and does part of the work with agents that know my tools and my context.

With coding agents, a growing share of the work is done by sessions that run in parallel, wait for an answer, finish while nobody looks, or get lost in a list of chats. Mina puts that work back where it belongs: next to the task it serves. A task knows its session, its worktree and its pull request; the sessions that need me come first; recurring work runs on a schedule and waits for review; and agents fetch the knowledge they need instead of being fed everything.

Everything is **plain Markdown** in the personal iCloud container — readable and editable by me, my editor and my agents, available on every device, without a server.

Mina should be a tool one **enjoys** opening every day: as quick as Apple Reminders for capturing, as calm and beautiful as Sylvra for working.

## 2. Problem

- **Sessions get lost.** Agent sessions live in chat lists and terminal tabs, detached from the task they belong to. Which one waits for me, which one is done, which one belongs to what — I have to remember.
- **Tasks and agent work live apart.** The to-do is in one app, the session in another, the pull request in a third. Nothing links them.
- **Recurring work is manual.** Summaries, dependency checks and clean-ups that an agent could do on a schedule are started by hand, or forgotten.
- **Agents lack context, or get too much.** Knowledge about domains, systems and past decisions is either missing from a session or pasted in whole and blows the context.
- **Existing agent workspaces are hard to learn.** Several modes, panels in panels, tool strips and a large feature set make them powerful but hard to understand without a manual.
- **Capturing on the go is awkward.** An idea on the phone ends up in a different app than the one where the work happens.
- **The day is planned in three places.** Due dates in the task app, meetings in the calendar, effort in my head. What fits into today, and what must start now to be ready by Friday, I work out myself.

## 3. Target user

The primary user is **me**: a senior engineer in the software industry who

- works with Claude Code every day, often with several sessions in parallel,
- uses two Macs (for example a work and a private MacBook) and an iPhone,
- keeps tasks in lists with subtasks, start and due dates, Reminders-style,
- has a calendar full of meetings (work and private calendars),
- wants recurring work done by agents, with the result waiting for review,
- cares about a calm, keyboard-friendly, beautiful tool.

Mina is **tailored to one person's way of working**, not a general-purpose tool. Features for teams or other users come later, if at all.

## 4. Product principles

1. **Plain files.** Markdown is the single source of truth. No hidden database the files depend on.
2. **Tasks first.** Mina is a task app with structure; sessions, automations and knowledge hang off lists and tasks.
3. **One window, no modes.** Sidebar, list, detail. A new area is a sidebar entry, never a mode.
4. **Understandable without a manual, explorable.** One learns Mina by looking around and trying: few concepts, reused everywhere; every action visible; empty views that say what belongs there; nothing breaks when trying. Someone who has never seen Mina finds the waiting session and captures a task within 30 seconds.
5. **Fast and light.** The UI reads from an in-memory index; nothing blocks the main thread; no noticeable loading. Mina itself costs little memory, CPU and battery on every device — one of the main reasons for a native app.
6. **Agents propose, I decide.** What an agent writes into knowledge is a proposal; an automation's result waits for review; I tick tasks off.
7. **Only Macs run agents, and only what is assigned to them.** A host runs a task only if it is marked to run and its context names that host and allows running.
8. **Don't touch my working copy unasked.** Sessions work in Mina-managed worktrees, which never go into iCloud.
9. **Calm and beautiful.** Native SwiftUI, restrained colour, short animations that explain. AI content is always marked.
10. **Nothing runs unseen.** Every running session and automation is visible at a glance, also with the window closed, and can be stopped with one click.
11. **Small on purpose.** No plugins, marketplace or workflow engine at the start. A feature earns its place by daily use.

## 5. Core features (V1)

### 5.1 Tasks and lists
- Lists as the top-level order, optionally in **groups** (for example *Work*, *Private*), like the groups in Reminders. A list is a folder; **each task is a small Markdown file of its own**, so the Mac and the iPhone never write the same file at once.
- Groups, lists and tasks can each have **contexts** (§5.2): a list inherits its group's, a task its list's, and each level can add or remove.
- A task has a title, notes, a start date, a due date, reminders, an effort estimate (§5.9), tags, steps as checkboxes and a **stable ID** that survives renames. A step that needs its own session or due date becomes a task of its own with one click.
- Smart views as in Reminders: *Today*, *Scheduled*, *Flagged*, *Done*; plus *Needs you* and *Inbox*. *Today* and *Scheduled* are planning views (§5.9).
- **Quick capture** with a global shortcut and a menu bar item.
- **Command palette** (⌘K) finds tasks, lists, sessions, knowledge and context.

### 5.2 Context
Everything a session should know, work on and run on is the **context** of its list or task. Starting a task gives its session the whole context, without copying anything into a prompt by hand.

- A context is **defined once, by name** (for example *Team*, *Mina*, *Household*), and applied to lists and tasks. Changing it changes every list and task that uses it.
- A context holds **references** and a **host**:
  - **Repositories**: a GitHub repository (remote URL) or a local repository on disk. Each host maps a GitHub repository to its own clone, or clones it on demand; a local repository exists only on the host it lives on.
  - **Knowledge topics** from the central knowledge (§5.5).
  - **Notes**: text written for this context, in Markdown.
  - **Documents**: files picked with the file picker (specs, PDFs, exports). Mina only **references** them; they stay where they are, on that Mac.
  - **Host**: the Mac its sessions and automations run on (§5.6), whether tasks may run there at all, and which tools they may use. A task still runs only when it is explicitly **marked to run**.
- A context can be **local to its host**: its lists, tasks and notes stay on that Mac and are not synced; the iPhone sees only their titles and status. Decided: work content such as contexts, notes and links to tools may go into the personal iCloud; local contexts are an option for the rare sensitive case, not a priority.
- A **personal context** (for example *Me*) is set once in Mina's settings and applies to every list and task: who I am, my role, my tools and accesses (CLIs, MCP servers, dashboards), the tone I write in. It is the personal part of every session's system prompt. A list or task can remove it like any inherited context.
- **Contexts on every level**, inherited downwards: personal context (settings) → **group** → **list** → **task**. Each level can add contexts (a task also single references) and remove inherited ones, and shows what it inherits and from where. A group's contexts give it most of a workspace: the group *Work* brings the work tools, tone and host to all its lists, *Private* the private ones.
- The **host** follows the same order: the lowest level that names one wins. If two contexts on the same level name different hosts, Mina shows the conflict and asks which one applies.
- One repository is the **working repository**: the session runs in a worktree of it. Further repositories are available to read (or get worktrees of their own, if the task changes them).
- A session sees an **index** of its context (repositories, topics with their page index, notes, documents) and reads what it needs through the Mina MCP server (§5.8), instead of loading everything up front.
- References that live only on one Mac (a local repository, a document on disk) are marked with that host. The iOS app shows them by name but cannot open them.

### 5.3 Sessions
- A Claude Code session is started from a task, with its context (§5.2), in a Mina-managed **git worktree** of the working repository.
- **Every session has a task.** One concept, no exceptions: a quick session started without a task creates one in the *Inbox* (title from the first prompt, editable), which can be moved to a list later.
- **Sessions started outside Mina** (an ad-hoc question in a new terminal tab) join through Mina's MCP server and three skills, which *Settings › Sessions* adds to Claude Code for all projects: `/mina-start` adds a task for what the session is about (with a context and list by name) and links the session to it, `/mina-link` links it to an existing task, `/mina-task` keeps a conclusion of the session as a new task with its notes and context. A linked session shows with its task and can be resumed in Mina's terminal or the external one. Mina does not collect every Claude Code session: only those linked to a task.
- The task shows its sessions, worktree and pull request; a session shows its task.
- **Session status** — running, needs you, idle, done — comes from Claude Code hooks that Mina passes to the session, observed by one component.
- *Needs you* is the first sidebar entry, with a count.
- The terminal lives in the task's detail and can be detached into its own window.
- **Remote Control**: Mina can start a session with Claude Code's Remote Control, named after its task. Whether it does is set on every level with fallback — Settings (default off) → group → list → task — and can be overridden when starting a session. It then also shows up in claude.ai/code and the Claude apps, where it can be followed and answered.
- **Continue in an external terminal** (for example Ghostty): Mina opens the terminal in the session's worktree and resumes the session there (`claude --resume <id>`, with the same hooks). The session then ends in Mina; Mina keeps showing its status. *Optional:* a live view in Mina and the external terminal at the same time, if the session host allows it ([`session_host.md`](session_host.md)).
- **Claude usage at a glance**, as in Sylvra: concentric rings at the bottom of the sidebar show how much of the plan's limits is left — the 5-hour window (Pro and Max plans) and the weekly limits; a window the plan does not have is not shown. A click opens the details: each limit with its reset time, a warning when one runs low.
- **Transparent**: a menu bar item lists every running session and automation run with its task and runtime, and stops each one, or all, with one click. Quitting Mina lists what still runs and asks what to do with it.

### 5.4 Automations
An automation is **a trigger that runs a prompt**: when the trigger fires, an agent runs the automation's prompt with its contexts on the Mac they name, and the result waits for review. It needs no task: a task that existed only for its automation would lie around in a list.

- **Triggers**: in V1 a **schedule** (for example every weekday at 8:00). Other triggers can follow later (§6) without changing the model.
- The automation holds its prompt; its **contexts** (added to the personal ones, as for a task) bring the rest: the Mac it runs on (a context that names a host and allows running there), the allowed tools, the time limit and the knowledge.
- A small **background helper** inside `Mina.app`, started by launchd, runs automations also when the app is not running; missed runs catch up on wake. macOS lists it under *Login Items*, where it can be switched off.
- Runs are **headless** (`claude -p`), without a terminal; the tools come from the context and the task's MCP servers. The result lands as a file and an *Inbox* entry for review, from which tasks can be created with a click.
- **Visible in Mina**: the *Automations* sidebar entry lists every automation with its trigger, last and next run and last result. An automation's detail lists its runs with state, duration, result and full log, and can start or stop a run by hand. A running run shows in the menu bar like a session.
- **Continue as a session**: a run is a normal Claude Code session; it can be resumed interactively in Mina to ask follow-up questions.
- With the app closed, the helper sends a notification when a run finishes or fails; Mina shows every run when it opens again, and the iOS app shows their state.
- Two failures in a row create an *Inbox* entry and a notification.
- Example: every 30 minutes during work hours, check the *Alerts* channel in Microsoft Teams for new messages; for each new alert, create a task and analyse the root cause with the monitoring tools and the repositories of the context; the findings wait in the task for review.
- **Chat and other services through MCP**: Mina has no Teams, Graph or other service code of its own. An automation reaches Teams (or any other service) through an MCP server in its context — for example Anthropic's Microsoft 365 connector or a local Microsoft 365 MCP server, whichever the tenant allows — and creates tasks through Mina's MCP server. Mina makes this reliable without the model having to remember anything:
  - **No duplicates**: a task created from an outside item carries its **source** (for example the Teams message's link and key); adding a task with a source that already exists returns the existing task.
  - **Where it left off**: each automation has a small **state** (for example the time of the last message seen), kept by its host and handed to the next run.
  - A task links back to its message (the message's web link opens Teams).

### 5.5 Knowledge
- Knowledge is kept **centrally, by topic** — a domain my team owns, a system, a project — not inside a list. A topic is a folder of small Markdown pages (domains, systems, glossary, contacts) plus a **memory** of decisions and insights from sessions, with date and source.
- A topic is added to the **context** of lists and tasks (§5.2); the same topic can serve many lists.
- Mina generates a one-line-per-page index; a session sees the index of the topics in its context and reads only the page it needs. It can still search all knowledge.
- Sessions access knowledge through the Mina MCP server (§5.8).
- What an agent writes is a **proposal** until I accept it. Pages stay small (for example under 20 KB).

### 5.6 Hosts
- Every Mac running Mina is a host with its own file: name, available agents, repositories, tools, maximum parallel sessions, last seen.
- The host comes from the context of the list or task (§5.2).
- A Mac picks up only tasks assigned to it — no race between Macs.
- A *Hosts* view shows which host is online and what runs where.

### 5.7 Sync and the iOS app
- The personal **iCloud container** is the only shared storage; no Mina server.
- **One writer per file**: I and the iOS app write tasks and lists; a Mac writes the status of its runs only into its own files.
- The **iOS app** (V1) captures and edits tasks, lists and knowledge and shows the status of runs. It never runs an agent.

### 5.8 Agent access: MCP server and CLI
Agents reach back into Mina through an **MCP server**, planned from the start. It is how a session reads its context on demand, and how agents write into Mina without breaking its rules (one writer per file, knowledge only as a proposal).

- **Small tool set** in V1: read the context index and its items, search knowledge, propose steps and notes for the session's task, link a pull request, add a new task, propose knowledge, ask the user a question (it shows up in *Needs you*; for automations without a terminal the only clean way to ask).
- **One server for all sessions**, inside the process that started them: the app for interactive sessions, the background helper for automation runs. Sessions connect over HTTP on the loopback interface. No MCP process per session.
- **Scoped per session**: each session gets its own token, passed in its MCP configuration. The token decides which task and context the session can read and write; without a token, nothing.
- **CLI**: the same commands as a small `mina` executable, sharing one command table with the MCP server. It also offers `mina mcp` over stdio for sessions started outside Mina (for example in an external terminal while the app is closed).
- **MCP servers**: sessions and runs get the MCP servers configured in Claude Code on their Mac, plus Mina's own. A per-context list of servers was dropped: it added a setting without a clear need.
- Agents do not control Mina's user interface.

### 5.9 Dates, reminders and planning
Mina plans the day with me: what starts, what is due, which meetings take my time, and what fits.

- **Two dates, as in Things**: a **start** date (*when do I want to see it*) and a **due** date (*when must it be done*), each with an optional time. A task with a start in the future leaves *Today* and waits in *Scheduled*; its list keeps it in a collapsed *Starts later* section, so it is never hidden.
- **Reminders** (*remind me on…*): a point in time at which Mina notifies me about a task, independent of its start and due. None, one or several per task, each at a fixed time (*Tuesday 14:00*) or relative to the start or due date (*one day before due*). Example: due Friday, remind Wednesday 9:00 to ask for the review.
- **Recurring tasks**: every day, week, month or year, optionally on given weekdays and until a date; repeating from the due date (*every Monday*) or from completion (*two weeks after I last did it*). Ticking one off moves it to its next date and unticks its steps.
- **Effort estimate**: how long a task takes, done together by me and Claude (for example `2h`). Agents can propose an estimate; I accept it.
- **Calendar**: Mina reads the meetings of the calendars on the Mac (Apple Calendar: iCloud, Exchange/Microsoft 365, Google, subscribed calendars) and shows them next to the tasks. Read-only in V1.
  - **My calendars**: in the settings I pick which calendars are mine; calendars of other people (shared or delegated) and subscriptions such as holidays are not, unless I pick them (a subscribed work calendar published from Outlook can be one of mine). Only meetings of my calendars count, and only those I have not declined, where the calendar says so.
  - Each of my calendars belongs to a **group** (for example *Work*, *Private*). The same groups order my lists, so one filter — *Work*, *Private*, *All* — applies to tasks and meetings alike in *Today*, *Scheduled* and the briefing.
- **Meeting notes**: notes and talking points I prepare for a meeting, sometimes days ahead and added to again and again.
  - A meeting note is **a task linked to a meeting** (one concept, as with sessions): its notes are Markdown with checklists, its due date is the meeting's start. It is not work to do on its own: it is reached through its meeting (in *Today*, *Week* and *Scheduled* the meeting shows that it has a note), not listed among the tasks of *Today* and *Scheduled*, and not in the *Inbox* (which holds what is not sorted yet; a note is sorted by its meeting); a list it was put in (for example *Meetings*) shows it. Once the meeting has begun it is never overdue; ticking it off is optional. A checklist item becomes a task of its own with one click.
  - **Quick to write**: from the meeting in *Today* or *Scheduled* (one click creates the note), from quick capture (*note for…* with the next meetings to pick from), from ⌘K, from the menu bar.
  - **At hand during the meeting**: the menu bar shows the current and next meeting; one click or a global shortcut opens its note in a small floating window, which stays above other windows (also above a video call) until closed. Optionally the note opens by itself when the meeting starts.
  - **Minutes**: ticking off a meeting note after the meeting keeps it as that meeting's minutes, as it was. Minutes are kept (not deleted with done tasks) and listed with the meeting.
  - **Recurring meetings** (for example a weekly one-on-one): the note follows the series. After a meeting, ticking it off keeps the minutes of that occurrence and carries the open points to the next one; the note window shows the minutes of earlier occurrences.
- **Notifications** on the Mac (and later the iPhone), also with Mina closed, each kind switchable in the settings:
  - a task's reminder; *time to start* when a start time is reached; a heads-up the day before a due date;
  - a meeting with a note is about to start;
  - a session needs me (a question or approval), a session finished, a session failed;
  - an automation run finished (result waits for review) or failed.
  - Actions where they fit: *Done*, *Snooze*, *Open*, *Reply*. Every device notifies; done or snoozed on one, the others withdraw it once synced. Each device can turn notifications off for itself.
- ***Today*** is the daily briefing. On the Mac it has **columns**: the day's meetings as a timeline with their notes; the tasks (overdue, due today, started today); the briefing on top. The briefing shows the sum of the estimates next to the free time between the meetings. On the iPhone the columns stack.
- ***Scheduled*** groups by *This week*, *Next week* and *Later*, with the meetings of each day, and warns when a week holds more estimated work than free time.
- **The briefing** is part of Mina, not an automation: Mina works it out itself from the tasks, the calendar and the sessions, at once and again with every change, on the Mac and the iPhone. A greeting with the day in figures (meetings left, open, done today, planned against free time), the next meeting, what to do first (questions of sessions, overdue, due at a time, due today, flagged), big tasks due this week to start early, what comes up in the next days when today has room, and the undated tasks waiting in the Inbox. Each entry carries an icon of its kind (a review, a call, an e-mail, writing, buying, a session, a repetition, steps) and opens its task. When nothing is left, an all-done view. It changes no task.
- **Note from Claude** (optional): a short AI note in the briefing, written each weekday morning by the one automation marked `briefing` (§5.4), set up in the settings (on, time, prompt). It shows with the AI accent; it changes no task.
- **Week** calendar: meetings and tasks with a start time as blocks on an hour grid, other tasks as chips on their day, each day with planned against free time; dragging a task onto a day or a time moves it there.
- Not in V1 (§6): writing to calendars.

## 6. Later (V2 and beyond)

- **Answer sessions from the iPhone**: follow a session, answer questions, approve, stop. Claude Code's Remote Control already covers much of this in the Claude app; Mina's own iOS app adds it only where it brings more (for example the link to the task). Commands are new files in the container, never edits.
- **Apple Watch**: *Needs you* as notification and complication; capture a task by dictation.
- **Live status channel** over CloudKit (Apple's private database with push), if iCloud file sync is too slow for following sessions.
- **Deeper Teams integration**: mentions and chats as *Inbox* tasks, answering from a task. Needs Graph permissions that usually need the tenant admin's consent.
- **More triggers** for automations: for example a task moved into a list, a new file in a folder (also a fallback for Teams: a Power Automate flow writes each new channel message as a file into a synced OneDrive folder, without polling), the Mac waking up, or a change on GitHub found by polling. Triggers stay local; Mina has no server to receive webhooks.
- **Multi-step workflows** (wait for a deploy, ask a question, create child tasks) — only when single-task automations are no longer enough.
- **Other agents** (for example Gemini CLI or Codex) behind the same agent provider protocol.
- **Focus blocks in the calendar** (parked until it is clearer what is needed): reserve time for tasks that must be done by a fixed time, as blockers in a calendar, so others see the time as busy. Open: the work calendar is a read-only subscription today, so blockers would need a writable work calendar (Exchange account or Graph). Not wanted: mirroring every task into Apple Calendar, and Apple Reminders as a carrier (it would notify a second time).
- **Meeting notes created by automations**: a calendar trigger creates the note for matching meetings (for example every review), or an agent prepares it from the context.
- **Microsoft Graph** for the work calendar, if the Exchange account in Apple Calendar does not sync (see §10).
- **Workspaces** that filter the whole app, only if groups with contexts (§5.2) are not enough.

## 7. Non-goals

- No server, no account system, no telemetry.
- No team or multi-user features; Mina is one person's tool.
- No plugin system, marketplace or workflow engine at the start.
- No IDE and no Git client: code is written by agents in worktrees and read in the IDE; Mina links to pull requests, it does not review them (that is Sylvra's job).
- No agent execution on iPhone, iPad or Watch.
- No code, worktrees or build output in iCloud.
- No Windows, Linux or Android versions; no web app.
- No replacement for Apple Reminders as a system service: Mina has its own app and files.

## 8. Success criteria

- Capturing a task: **under 5 seconds** from anywhere, on the Mac and the iPhone.
- Finding the session that waits for me: **one glance** at the sidebar.
- The note of the meeting that is starting: **one click** in the menu bar, or none if it opens by itself.
- No lost session: every session Mina starts is linked to its task, worktree and (if any) pull request.
- An automation runs unattended and its result is waiting for review the next morning.
- The UI responds instantly with hundreds of tasks and dozens of knowledge pages.
- Mina's own share stays small: idle in the menu bar it uses well under 100 MB and no measurable CPU; the MCP server adds no process per session.
- Someone who has never seen Mina finds the waiting session and captures a task within **30 seconds**.

## 9. Assumptions and constraints

- macOS first, latest major version as the minimum target; the iOS app follows.
- Claude Code is installed and authenticated on every host; Mina never handles AI provider credentials.
- The personal iCloud Drive is available on every device. Sync takes seconds to minutes, without guarantee — enough for capture and status.
- A host must be awake to run its tasks; a Mac that is always on (for example a Mac mini) makes this reliable.
- When the Claude usage limit is reached, only agent work pauses; everything else keeps working ([`session_host.md`](session_host.md) §3.1).
- An Apple Developer account is available for signing, iCloud containers and TestFlight.

## 10. Open questions

- **Teams access in the tenant**: which way to Teams does the work tenant allow — Anthropic's Microsoft 365 connector (a Global Administrator approves it once), a local Microsoft 365 MCP server (needs consent for its app registration), or a Power Automate flow? Microsoft asks apps that poll Teams to do so at most once a day and to use change notifications otherwise; an automation checking one channel every 30 minutes goes beyond that, with a small risk of throttling.
- **Work calendar on the Mac**: today the work calendar (Microsoft 365) is in Apple Calendar as a **subscribed ICS calendar** (published from Outlook), so EventKit sees it and the shutdown of Exchange Web Services does not affect it. Limits of a subscription: read-only; it updates only as often as Outlook publishes and Calendar refreshes (often with a delay of up to hours, so a meeting added at short notice may be missing); attendee status is usually not included, so declined meetings cannot be told apart unless Outlook leaves them out; details depend on what is published (free/busy only or full details). Enough for V1; if the delay or the missing details hurt, Microsoft Graph (may need the tenant admin's consent) or an Exchange account in Apple Calendar would follow.
- **Session host**: decided for V1 in [`session_host.md`](session_host.md) — sessions run in the app, which stays in the menu bar when its window is closed; automations run in a background helper. A host outside the app may follow.
