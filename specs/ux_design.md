# Mina — UX design

Layout, interaction principles, colour system, themes and app icon. Mina belongs to the same family as [Sylvra](https://github.com/mduu/sylvra): same craft, same colour system, its own base colours.

- Theme tokens (all values, light and dark): [`design/themes.json`](design/themes.json)
- Interactive preview of all themes: [`design/themes.html`](design/themes.html) (open it in a browser)
- App icon reference: [`design/app-icon-reference.png`](design/app-icon-reference.png)

## 1. Principles

- **One window, no modes.** Everything is reachable from one sidebar. A new area is a sidebar entry, never a mode of its own.
- **Understandable without a manual.** Someone who has never seen Mina finds the session that waits for them and captures a task within 30 seconds.
- **Explorable.** One learns Mina by looking around and trying, and understands its concepts without explanations:
  - **Few concepts, reused.** Task, list, group, context, knowledge, automation. Everything else is a task with something attached (a session, a meeting, a recurrence) and behaves like a task.
  - **Visible, not hidden.** Every action is a visible control or menu item first; gestures, shortcuts and context menus only repeat it. Every icon has a tooltip. What a thing inherits shows where it comes from (*from list Team*, *from context Me*).
  - **Empty states teach.** An empty view says in one sentence what belongs there and offers the one action to start (*No automations yet — an automation runs a task when its trigger fires. New automation…*).
  - **Grows with use.** A task starts as a title; dates, reminders, recurrence, contexts and the like are added from one *Add* menu and appear only once set.
  - **Safe to try.** Everything can be undone (⌘Z) or is confirmed first; nothing runs, sends or deletes as a side effect of looking around. Starting an agent is always an explicit action that says what it will do.
  - **Plain words.** Everyday terms, the same word for the same thing everywhere (in the UI, the files, the CLI and the specs).
- **One place per thing.** No second entry point to the same content; the command palette leads everywhere.
- **Fast.** The UI reads from an in-memory index; files are followed in the background; nothing blocks the main thread.
- **Calm and beautiful.** Restrained colour, generous spacing, short animations that help understanding. Work with Mina should be a pleasure.
- **Keyboard first.** Every frequent action has a shortcut.

## 2. Layout

One `NavigationSplitView` with sidebar, list and detail, like Reminders or Mail.

| Area | Content |
|---|---|
| Sidebar footer | The **Claude usage rings** (as in Sylvra): outside in the 5-hour window (only on plans that have one), the weekly limit across all models, and model-specific weekly limits when Claude Code reports them; the AI gradient above 20 % left, orange at 20 %, red under 10 %. A click opens a popover with one row per limit (reset time, % left, bar), a warning for the tightest one and a refresh button. |
| Sidebar | **Needs you** (sessions waiting for an answer and new automation results, with count; a result shows its first lines with *Open*, *Continue as Session* and *Read*, and counts as read once its automation is opened), **Sessions** (every session and automation run Mina knows of, in Mina, an external terminal, linked from a terminal or on another Mac, running ones first and what ended today, each with *Open* and, where Mina can, *Stop*), **Today**, **Scheduled** (tasks with a start or due date), **Inbox**; then the **lists**, optionally in **groups** (collapsible, like in Reminders); then **Knowledge**, **Automations** (counting new results), **Hosts** |
| List | The tasks of the selected entry: checkbox, title, status chip (running, needs you, automation), host |
| Detail | The selected task: title, chips (list, host, start, due, reminders, estimate), steps, AI summary, the session's terminal, reply field, actions |

- At most one optional inspector on the right. One toolbar per window. No nested panels, no tool strips, no tab groups.
- The session terminal lives in the task's detail and can be detached into its own window.
- **On the iPhone** a tab bar has *Tasks* (the date, the tiles for Today, Scheduled and Inbox, the lists by group, *New List* left and *New Group* right on one line), *Knowledge* and *Sessions* (what runs on the Macs, its badge counting what waits for you); each tab keeps its own navigation, and a notification or Siri opens the tab it belongs to.
- **On the iPhone** the task detail has a *Session* section instead of the terminal: *Start on <Mac>* marks the task to run, and the Mac its context names starts it; the section then shows that it waits, the state that Mac wrote, or why no Mac can start it (no host, running not allowed).
- **On the iPhone** the capture bar has a microphone while it is empty: dictating fills the field, adding stays a tap. Siri and Shortcuts offer *Add Task*, *Open Meeting Note*, *Open Today* and *Show What Needs Me*.
- **Quick capture:** a global shortcut and a menu bar item, like Reminders' quick entry. A menu beside the field picks the list (the Inbox by default), so the task lands with its list's context; `@` and the start of a list's name does the same while typing (`Buy paint @house`), also in the task fields of the lists and on the iPhone.
- **Command palette** (⌘K): finds tasks, lists, sessions, contexts and knowledge.
- **Menu bar item:** quick capture, the current and next meeting (a click opens its note), *Needs you*, and every running session and automation run with *Stop* and *Stop all*; it stays when the window is closed (see [`session_host.md`](session_host.md) §2.1).
- **Command log** (a window from the *Window* menu): every process Mina started and every MCP call, newest first, filterable, failures in red; tokens never shown, file contents only as their size. For transparency and debugging, as in Sylvra.

### 2.1 Today and Scheduled

- **Column widths and the window are remembered per screen combination** (as in Sylvra): the laptop alone, a 34" or 49" screen, two 27" screens each keep their own widths of the sidebar, the list column, *Today* and its meetings column, and the main window's frame; a new combination starts with the widths used last. Widths the split view sets while macOS rearranges windows are not taken as chosen. The title bar is opaque, in the theme's surface colour (the translucent one took a different shade over each column).
- **Today** is a briefing in **columns** on the Mac, resizable with splitters (stacked on the iPhone and in narrow windows):
  1. *Meetings*: the day as a timeline; each meeting shows whether it has a note, and a click shows it in the detail column (details and note); on the iPhone a tap opens the meeting's page with the same details and *Write a Note* / *Open the Note*.
  2. *Tasks*: *Overdue*, *Due today*, *Started today*.
  A meeting in the detail column also starts a **session on its note**: the note and the meeting's details (time, place, attendees by name, invitation) go into the prompt, a context can be added for it, and *Start Session* opens it in Mina's terminal or, with its arrow, in the external one.
  The **briefing** (Mina's own, `projectidea.md` §5.9) is a card on top of the tasks: the greeting and the date, the day in figures, the next meeting, the first two sessions that wait for an answer (the tasks of today are listed right below it, so the band does not name them again; the full briefing in the detail column does), the Inbox line and the note from Claude in two lines; the arrow shows everything (*Start early*, *Coming up*), × hides it on this Mac for the day. With nothing selected, the detail column shows it in full. Every entry opens its task or meeting. It follows every change at once. Only the note from Claude carries the AI accent (and only a note written that day shows: an older one describes a day that is over); on the Mac, *Write Again* beside it lets Claude write it anew for the day as it is now (moved tasks, a new meeting) by running its automation, *Write* when there is none yet today, both only while the note is turned on; once written, it is written again by itself a minute after today's coming meetings change (Settings › Briefing, *Write it again when today's meetings change*, on by default). *Meetings* has *Refresh Calendar* (⌘R) beside its title, also in the week's header and the *View* menu; the rest is Mina's, on a soft tint of the theme. When nothing is left on *Today*, a seal and *All done for today* take the place of the tasks. In the settings (*Briefing*, per Mac): show it, *Start early*, *Coming up*, and the note from Claude (on, time, prompt); the iPhone always shows the briefing with every part. It is no column of its own: a text read once in the morning should not narrow the column worked in all day.
  The sum of the estimates next to the free time between meetings until the end of the working day (for example *6½ h of 6½ h free*) is one of the briefing's figures, in the warning colour when it does not fit; when the briefing is hidden or turned off, a line above the tasks shows it (*5 h planned · 3½ h free*), hidden while no task of today has an estimate. The header holds the filter *Work · Private · All* (groups), which applies to all columns.
- **Scheduled** has sections *This week*, *Next week*, *Later*; within a week, one row per day with its meetings (compact, secondary text) above its tasks. Each week shows planned versus free time.
- **The task's actions on top** of its detail, in a bar of their own (what Mina does for a task is the point of it): *Start Session* as the prominent button, the arrow beside it for the other ways (with or without Remote Control, in the external terminal, resume the last conversation); *Resume in Mina* / *Open in …* for a session linked from a terminal; while a session runs, its state and question. **A task about a pull request** (a GitHub pull request link in its source, its title, its linked pull request or its notes) shows it in the same bar: *Review in Sylvra* opens it in Sylvra, when installed (Sylvra selects the pull request it is handed), *Open on GitHub* in the browser. When the task itself names the pull request (source or title, or its notes while no session opened one), it is a review: the pull request and its actions come first, *Review in Sylvra* is the prominent button and *Start Session* follows plain; a pull request that only a session opened stays behind the session's actions. The controls of a running session (window, continue in a terminal, restart, stop) stay above its terminal.
- **The task detail** grows its notes with their text (no small scrolling window; the form scrolls as a whole) and puts them below the fields; from 820 pt wide it has two columns, the title, steps and notes on the left and the fields on the right.
- **Dragging a task** onto the Inbox or a list in the sidebar moves it there. Within a list, dragging open tasks up or down puts them in that order (it is the list's own order, written as `order`; *Today*, *Scheduled* and the sections *Starts later* and *Completed* sort by date). In the sidebar, lists and groups are reordered like rows: a list goes into the group whose title is above where it is dropped (above every group: no group), a group goes with its lists before or after another group (dropped among a group's lists, to the nearer end of that group); *Move to Group*, *Move Up* and *Move Down* in the context menus do the same. On the iPhone, touch and hold a task in a list and drag it; a group's title is dragged onto another group's title, or moved with *Move Up* and *Move Down* in its menu.
- **Week** (below *Scheduled* in the sidebar): seven day columns (or five with *Work Week*; *Full Week* shows all) with *Work Week* / *Full Week* and *Previous*, *This Week*, *Next* in the calendar's header. Each day's header shows planned against free time (warning colour when it does not fit); below it all-day meetings and tasks without a time as chips (overdue ones on today, in the error colour); then an hour grid (7 to 20, wider when needed; the hours share the window's height and the grid scrolls only when an hour would get too small to read) with meetings and timed tasks as blocks, overlapping ones side by side, and a line at the current time. A meeting is tinted in its calendar's colour with a bar in the full colour, a camera when it takes place online (a Teams, Zoom or Meet link; also in *Today*'s timeline), dimmed once over and struck through when declined; a timed task has an outline in the theme's primary instead, so the two never look alike. A click on a task or a meeting shows it in the detail column (in *Today* too): a meeting with its details above its note (or *Write a Note*), and *Open in Window* for the floating window; the menu bar opens that window directly. The details: time, location, a link to join (Teams, Zoom, Meet), who is invited with their answers, and the invitation's text without the join block. Dropping a task on a day moves the date that places it there and the other date by as many days; dropping on the grid also sets the time, on a quarter hour.
- Meetings are read-only, in the secondary text colour with their calendar's colour as a small dot; they never look like tasks.
- A task's start and due show as chips: start in the secondary colour, due in the warning colour when it is today, in the error colour when it is overdue.
- **Meeting note window**: a small floating window with the note of one meeting (title, time, Markdown with checklists), above other windows and over full-screen apps such as a video call; it remembers its position and size. Opened from the menu bar (current and next meeting), a global shortcut (*note of the current or next meeting*), *Today*, or by itself when a meeting starts (setting). Typing into it is saved after a short pause (0.6 s). A checklist item becomes a task with ⌘⏎ … or a context-menu entry.
- **Notes for a meeting** are captured as fast as a task: quick capture accepts *note for…* and offers the next meetings; the text is appended to that meeting's note.
- **Markdown text** (task and meeting notes, knowledge) is edited styled in place: a click on `[ ]` ticks the step, a click on a link opens it in the browser (web and mail links only; on the Mac the text cursor goes into a link with the arrow keys).
- Setting dates by keyboard and natural language in quick capture and the detail (*tomorrow*, *fri 14:00*, *in 2 weeks*); a date picker as fallback: in the detail, *Add* (and the calendar button beside a set date) opens a calendar with *Today*, *Tomorrow* and *Next Week* beside it; one click on a day sets it (a set time of day stays).

### 2.2 Terminal

Made for Claude Code, as in Sylvra: 10,000 lines of scrollback; ⇧⏎ is a new line (kitty keyboard protocol); both ⌥ keys type the layout's characters (`~ @ [ ] { } |` on Swiss and German keyboards) while ⌥ with arrows, Backspace and Enter acts as Meta, with *Use left Option key as Meta* in the settings; ⌘F searches the terminal; plain URLs are clickable; pasting or dropping an image types its file path. A session that ended when Mina quit shows *This session ended when Mina quit* with *Resume* and *Close*. *Continue in…* hands the session to the external terminal (Terminal, iTerm2, Ghostty, Warp or any app by bundle identifier).

### 2.3 Keyboard

- Every frequent action has a shortcut and a menu item; ⌘K reaches everything else.
- No single-letter menu shortcuts in places where one types (task notes, reply field, terminal): they would fire while typing. Single keys work only while a list has the focus.

## 3. Colour system

The structure is Sylvra's: tinted surfaces, one bright primary colour, a single precious accent, neutrals from the system where possible. Only the base colour changes per theme. All colours come from `DesignSystem`; feature code never uses hard-coded colours.

### 3.1 Themes

Theme and appearance (Auto, Light, Dark) are two independent settings on the Mac. The iOS app takes the theme over through the iCloud container and is always dark (§7).

| Theme | Character | Primary (light / dark) | Sidebar (light / dark) | Accent (light / dark) | User accent (light / dark) |
|---|---|---|---|---|---|
| Terracotta | Burnt terracotta on ink, ochre gold accent | `#A63E1C` / `#F08A5D` | `#141B2E` / `#0B0E17` | `#D99A1C` / `#F2B84B` | `#A63E1C` → `#E07A4F` / `#F08A5D` → `#F2B84B` |
| Amber | Amber on night blue, coral accent | `#985000` / `#FFB02E` | `#16245A` / `#080E26` | `#D23A2A` / `#FF7A5C` | `#985000` → `#F0A020` / `#FFB02E` → `#FF7A5C` |
| Gold | Metallic gold on near-black and ivory, deep red accent | `#7A5810` / `#E7BE5C` | `#1A160E` / `#0E0C07` | `#A8341F` / `#E8704F` | `#7A5810` → `#D9A441` / `#E2B44F` → `#F7DC86` |

**Terracotta** is the default theme. Three themes, each carefully made, instead of many: earthy and calm (Terracotta), the blue hour (Amber: amber preserves what it holds, as Mina keeps what you need to remember), and gold (Gold).

**Gold needs a metallic gradient.** Flat ochre reads as mustard, not as gold. The Gold theme therefore defines a `fill` (`#B8862B` → `#F7DC86` → `#D9A441`, 135°) that replaces the flat colour of the selected sidebar row, the sidebar badges and the primary buttons, with dark text on it; on light surfaces its text colour is a dark bronze (`#7A5810`), since gold on white cannot be read.

**No pastel colours.** Colours are strong and saturated; light surfaces are warm whites, not tinted pastels.

### 3.2 Tokens

Every theme defines the same tokens for light and dark (full list with roles in `design/themes.json`):

- **Brand:** `primary`, `secondary`, `tint`, `accent`, `onPrimary`, `onAccent`
- **Surfaces:** `surface` (list), `elevated` (detail, cards), `selected`, `line`, `deep` (terminal), `term`
- **Text:** `text`, `text2`
- **Sidebar:** `sidebar`, `sbText`, `sbText2`, `sbSel`, `sbSelText`, `sbLine`, `sbDot1`, `sbDot2`, `sbBadge`, `sbBadgeText`
- **User accent:** `uaA`, `uaB`
- **Fill** (optional, per theme): `fill` with `gradient`, `angle` and `text` (Gold only)

A theme that does not set a sidebar or user accent token falls back to the matching general token (`text`, `selected`, `primary`, …).

### 3.3 Light appearance

- **Dark sidebar.** In light appearance the sidebar is deep (ink, night blue, espresso) with light text, not a pastel background with dark text. The selected row is a lighter shade of the same colour with white text, in Gold the metallic fill.
- **Sidebar badges** (such as the count of *Needs you*) are a light tint of the primary colour with dark text in light appearance, the primary colour itself in dark appearance; in Gold the metallic fill.
- **Strong, not pastel.** Surfaces carry a clear tint; separators and secondary text are dark enough to read.

### 3.4 Contrast

Every text colour reaches at least **4.5:1** on its background, checked by calculation for all themes in both appearances — including primary text on the selection, white text on primary buttons and text on badges. Colours that must be told apart also differ in lightness, not in hue alone.

### 3.5 AI and user accents

As in Sylvra, it is visible at a glance who said what.

- **AI accent** — everything an agent produced (summaries, results of sessions and automations, proposed knowledge) gets a thin border (1 pt, 75 % opacity, corner radius 12) in the gradient violet `#B399F2` → indigo `#6E78F0` → teal `#59C7C7`, top left to bottom right, and a faint background in the same gradient (16 % to 6 %). The same in every theme and reserved exclusively for AI content.
- **User accent** — what the user writes (reply fields, questions to an agent, notes in progress) gets a thin border (75 % opacity) in a two-colour gradient from the theme's own colours (`uaA` → `uaB`): in light appearance from primary to secondary, in dark appearance from the light primary to a related tone. Sylvra's green → turquoise is not used: it would sit too close to the AI gradient's teal.
- Blue, violet and teal stay reserved for the AI accent: no theme uses them as its primary colour (Amber's night blue is a surface, never a marker).

### 3.6 Status colours

Warning and critical are shared by all themes and muted, never neon: warning `#E8891C` / `#F5A23D`, critical `#D93A3A` / `#F06262` (light / dark), as in Sylvra.

## 4. App icon

- **One icon**, independent of the active theme. No theme variants, no recoloured Dock icon, no alternate icons on iOS. The system's light, dark, tinted and clear variants come from Icon Composer.
- **Material:** frosted glass and gold, as Sylvra; the background in Terracotta's ink (`#222C4A` → `#0A0E1A`) with a warm glow, gold `#E2B44F` → `#F7DC86` → `#FFF1BF`.
- **Motif: the AI assistant.** The profile of a woman with long hair, facing right, in frosted glass; a thick thread of polished gold runs through her hair like a line of thought and ends in a four-pointed golden spark in front of her forehead.: an assistant who thinks along.
  - Face and neck are a lighter, warmer glass than the hair, so the hair frames the face; a hint of the shoulder makes it a portrait, not a mannequin bust.
  - Small sizes: at 32 px head, hair, gold thread and spark read clearly; at 16 px a profile with long hair and a warm gold line remains, the spark becomes a point of light (`design/app-icon-small-sizes.png`).
  - Ruled out on the way: reminder knot, bookmark, dew on a leaf, brain, sunrise, bud, amber drop (too generic or not recognisable when small); a bun with a cut-off neck (looked like a mannequin); a bob.

![App icon reference](design/app-icon-reference.png)

- **The image is a reference, not the final icon.** It was generated with an image model (ChatGPT) from the prompts and refinements in this order: glass profile with gold thread and spark; thicker gold, simpler glass, figure inside the 80 % safe area; long hair with a hairline, a defined end and a shoulder hint.
- **From reference to icon:**
  1. The layers, aligned to the reference (1024 px, transparent): `design/icon-layers/glass.png` (hair, face, neck, shoulder), `gold.png` (thread and spark), `background.png` (ink with a warm glow). The glass is nearly opaque on purpose — Icon Composer adds translucency; the shoulder is cut hard at the bottom and still needs a soft fade.
  2. Redraw them as vector layers, like Sylvra's `leaf.svg` and `vein.svg`: hair, face and neck as glass shapes, thread and spark as gold.
  3. Build it in Icon Composer (`App/AppIcon.icon`): the glass layer with translucency, specular highlight and neutral shadow; the gold as its own layer with specular highlight and layer-colour shadow.

## 5. Typography and iconography

- SF Pro for the UI, SF Mono (configurable) for the terminal and code. Clear hierarchy, few sizes.
- SF Symbols with a consistent weight.

## 6. Motion and accessibility

- Follow Apple's Human Interface Guidelines; every deviation is listed with its reason in §7.
- Animations are used where they **help to understand** what happens, never as decoration: short, spring-based, interruptible, and they respect Reduce Motion. Examples:
  - Ticking off a task: the check shows at once, and a moment (0.35 s) later the row folds away vertically where the task leaves the view (into *Completed*, out of *Today*); a repeating task stays with its next date. With Reduce Motion it goes at once.
  - A session starts to wait for you: its row moves into *Needs you* and the count pops gently.
  - An agent's result arrives: its AI accent fades in.
  - A subtask is added by an agent: it unfolds in place, marked with the AI accent.
- Support Auto, Light and Dark appearance in every theme.
- Cheap wins: labels on icon-only buttons, full keyboard navigation, Dynamic Type for UI chrome, Increase Contrast where the system provides it.
- Both appearances are designed with equal care; dark is not just inverted light.

### 6.1 Work in progress

Work that runs is recognisable as work, quietly and **without endless animation**: a bolt in the chip of a task whose session or run works, a speech bubble in the warning colour where a session needs you, a ticked list as the menu bar icon while sessions run (with the number that need you). Nothing loops while a session lives: a spinner or pulse redraws the window (and the menu bar) many times a second, for hours, which showed as a busy WindowServer on a 120 Hz screen. Short transitions (ticking off, expanding) stay; every effect is SwiftUI's own and follows Reduce Motion.

## 7. Deviations from the Human Interface Guidelines

| Deviation | Why |
|---|---|
| Theme colours beyond the system accent colour | Recognisability and a calm mood of its own. Standard controls keep the system accent where possible. |
| Dark, saturated sidebar in light appearance | The sidebar stands clearly apart from the list; a pastel sidebar looked washed out (§3.3). |
| Multi-hue AI gradient | AI-generated content must be recognisable at a glance and never confused with what the user wrote (§3.5). |
| Sessions keep running when the window is closed; the app stays in the menu bar | Running agent work must not stop because a window was closed. Quitting stops it after a confirmation that lists it. |

- **The iOS app is dark only** (`UIUserInterfaceStyle = Dark`), in every theme. On the Mac the light appearance works because the dark sidebar frames the light content; on the iPhone there is no sidebar around a page, and the light pages looked bare. Drafts with a tinted ground, an ink band under the navigation bar and light cards on a deep ground were tried and rejected (2026-12-12). The Mac keeps Auto, Light and Dark.
