# Mina — Backlog

Ideas that are agreed but not scheduled yet. The plan lives in [`roadmap.md`](roadmap.md); bigger directions in [`projectidea.md`](projectidea.md) §6.

## macOS and iOS integration

Make tasks and waiting sessions reachable without opening Mina (taken over from Sylvra's backlog).

- **Spotlight**: index tasks, lists and knowledge pages (`CSSearchableIndex`); opening a result selects it in Mina.
- **Shortcuts / App Intents**: "Add task", "Tasks for today", "Sessions that need me", "Run automation". Intents also feed Spotlight and Siri suggestions.
- **Widgets** (WidgetKit): *Today* and *Needs you* with deep links, from the app's index (a shared app-group cache), no extra work in the widget.
- **Share extension**: capture a task from a web page, a mail or a file on Mac and iOS.

## Planning

- Focus blocks: reserve time in the calendar for tasks with a fixed due time (parked; needs a writable work calendar, which a read-only ICS subscription is not). No mirroring of all tasks, no Apple Reminders as a carrier.
- Calendar trigger for automations: meeting notes created or prepared by an agent for matching meetings, once per occurrence.
- Microsoft Graph as a calendar source, if Exchange in Apple Calendar is not enough.
- Time Sensitive due heads-ups, if the entitlement is available for Developer ID.

## Sessions

- Live view of a session in Mina and an external terminal at the same time (needs a host outside the app, see [`session_host.md`](session_host.md) §6).
- Sessions that survive quitting, updating or crashing the app.

## Later

- More triggers for automations ([`projectidea.md`](projectidea.md) §6).
- Answering sessions from the iPhone and the Apple Watch.
