# AGENTS.md

Guidelines for AI coding agents (Claude Code, Codex, Copilot, …) working on this repository.

## Project

**Mina** is a native macOS app for tasks with structure, knowledge that agents can use, automations that run by themselves, and Claude Code sessions linked to their tasks. An iOS app follows as a remote client. It is the sibling of [Sylvra](https://github.com/mduu/sylvra) and follows its conventions. Read these before making non-trivial changes:

- `specs/projectidea.md` — vision, core features, non-goals and open questions
- `specs/architecture.md` — modules and dependency rules, the one core, agents and sessions, MCP, CI and release
- `specs/session_host.md` — how sessions and automation runs are hosted, shown and stopped
- `specs/ux_design.md` — layout, interaction principles, colour system, themes, app icon, HIG deviations
- `specs/design/themes.json` — every theme token, light and dark
- `specs/file_formats.md` — every file in the iCloud container, with examples
- `specs/roadmap.md` — milestones and decisions taken autonomously; `specs/backlog.md` — agreed ideas not scheduled yet

The project is being built, milestone by milestone (`specs/roadmap.md`). If a change contradicts the specs, point it out and update the spec in the same change (or ask first if it is a product decision).

## Language

- Everything in the repository is **English**: code, comments, commit messages, docs, UI strings (localizable via String Catalogs; the German translations live in the catalogs).

## Tech stack

- Swift 6 with strict concurrency checking; no warnings in new code.
- SwiftUI first; AppKit via `NSViewRepresentable` only where needed (terminal, performance-critical text).
- Observation (`@Observable`), `async/await`, actors. No Combine in new code.
- Swift Testing (`import Testing`) for unit tests.
- Minimal third-party dependencies. Do not add a dependency without stating why in the PR description. Accepted so far: [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) for the terminal (as in Sylvra), the official [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) for the MCP server and [Yams](https://github.com/jpsim/Yams) for YAML frontmatter.
- Light on resources: Mina's own memory, CPU and energy use are a feature. No polling where an event exists; no process per session that a shared one can replace.
- Platforms: macOS first; iOS/iPadOS later as a remote client over the iCloud container (it never runs agents).

## Code organization: feature slices

Code is organized **by topic**, as in Sylvra (vertical slice architecture, not a strict 1:1 implementation). See `specs/architecture.md` §3.

```
App/                          macOS app target: @main, scenes, menu bar extra, composition root, routing
AppIOS/                       iOS app target (MinaMobile): capture and edit tasks, lists, knowledge; state of runs
Helper/                       Thin main of the background helper (Xcode target MinaHelper, embedded in Mina.app)
Packages/MinaKit/Sources/
  MinaCore/                   Shared domain models and protocols (no UI, no I/O)
  MinaStore/                  The one core: file formats, in-memory index, file watching, write paths
  Platform/                   Shared infrastructure: ProcessRunner, PTY, GitRunner, Keychain, iCloud container access,
                              notifications, calendar (EventKit) …
  DesignSystem/               Themes and colour tokens, typography, animations, AI and user accents, shared components
  AgentAccess/                Command table and MCP server, shared by the app, the helper and the CLI
  Feature<Name>/              One slice per topic: Tasks, Lists, Planning, Context, Knowledge, Sessions, Automations,
                              Hosts, Activity, Updates (the settings window lives in `App/`: it composes several slices)
    Screens/ Views/ ViewModels/ Domain/ Services/ Adapters/
  AutomationEngine/           Automation runs, shared by the app and the background helper (due runs, the run, the helper pass)
  MinaCLI/                    The `mina` command line tool: CLI, `mina mcp`, `mina hook` (thin main)
```

Rules:
- Feature slices **never import each other**. Compose them in the `App` target or via protocols in `MinaCore`.
- Put code into a shared module only if at least two slices really need it. When in doubt, keep it in the slice.
- `MinaCore` depends on nothing; `Platform` and `DesignSystem` depend only on `MinaCore`; `MinaStore` on `MinaCore` and `Platform`.
- **One core:** only `MinaStore` reads, parses, indexes and writes the container's files. The app, the helper, the CLI and the MCP server all go through it; never a second implementation.
- `AutomationEngine` (with the helper's thin main in `Helper/`, an Xcode target embedded in `Mina.app`) and `MinaCLI` never depend on UI modules.

## SwiftUI conventions

- **Container / presentational** split:
  - `*Screen` — top-level destination; owns its `*ScreenModel`, loading and side effects.
  - `*Panel`, `*Inspector`, `*Sheet` — containers for screen regions; may own state and side effects.
  - `*View`, `*Row`, `*Badge` — **pure** presentational views: data in, closures out. No services, no side-effecting `Task {}`, no service lookups from the environment.
- `*ScreenModel` / `*Model` are `@Observable @MainActor`.
- Every presentational view has a SwiftUI preview with fixture data.
- Colours, fonts, spacing and animations come from `DesignSystem` — no hard-coded colours. Every colour is a theme token (`specs/design/themes.json`); views never assume a particular theme.
- **Explorable** (`specs/ux_design.md` §1): no new concept where an existing one fits; every action visible as a control or menu item (shortcuts and gestures only repeat it); tooltips on icons; empty states that explain in one sentence and offer the first action; inherited values show their origin.
- Follow Apple's Human Interface Guidelines. Any deviation must be listed with its reason in `specs/ux_design.md` §7.
- Animations must help understanding, be short and interruptible, and respect Reduce Motion.
- Support Auto / Light / Dark appearance in every theme on the Mac; the iOS app is dark only (`specs/ux_design.md` §7). Every text colour reaches at least 4.5:1 on its background.
- Accessibility: take the cheap wins (labels, keyboard navigation), but functionality and ease of use take priority.

## Build, lint and test

The setup follows Sylvra's:

```bash
scripts/test.sh        # package tests (swift test) + app build
scripts/lint.sh        # SwiftLint + swift format lint
scripts/format.sh      # swift format (in place)
scripts/screenshot.sh  # build, launch Mina and capture its window (docs/screenshots/<name>.png)
scripts/demo-data.py <dir>  # write a made-up container for screenshots (deletes <dir> first); then run Mina with --data-root=<dir> --demo-calendar [--appearance=dark]
scripts/frame-ios.py   # put iPhone simulator screenshots into a drawn iPhone frame, side by side
scripts/testflight.sh  # archive the iOS app and upload it to App Store Connect for TestFlight (new build number first)
```

- All feature code and its tests live in the `MinaKit` package; the app target (`App/`) only composes slices.
- New slice = new target in `Packages/MinaKit/Package.swift` (+ test target), never a folder in `App/`.
- The Xcode project uses synchronized folders: new files in `App/` are picked up automatically — never edit `project.pbxproj` by hand for that.

Run lint and the relevant tests before reporting a task as done. If you cannot run them, say so.

## Coding conventions

- Follow the Swift API Design Guidelines. Prefer value types; use `final class` only when reference semantics are needed.
- No force unwraps (`!`) or `try!` outside tests.
- All I/O (files, iCloud, git, agent processes, terminal, network) runs off the main actor.
- Spawn processes with argument arrays — never build shell command strings from user data (task titles, paths, branch names).
- AI agents are accessed only through an `AgentProvider` protocol — no provider-specific code outside its adapter. Agent CLI flags are detected at runtime (`--version`, `--help`), not hardcoded.
- Use `Logger` (OSLog) with a subsystem/category; never log tokens, task contents or knowledge pages.
- Public types and non-obvious logic get concise doc comments. No comments that restate the code.

## Product rules (must not be violated)

1. **Plain files are the single source of truth.** Tasks, lists, contexts, knowledge and automations are Markdown the user and their agents can read and edit with any tool. No hidden database that the files depend on.
2. **One writer per file in the iCloud container.** The user and the iOS app write tasks and lists; a Mac writes the status of its runs only into its own files. Commands from iOS are new files, never edits of existing ones.
3. **Only Macs run agents.** The iOS app captures, shows and (later) answers; it never starts an agent itself.
4. **A host runs only what is assigned to it.** A Mac picks up a task only if it is explicitly marked to run and its context names that host and allows running.
5. **Code never goes into iCloud.** Worktrees and build output stay local on the host.
6. **Don't touch the user's working copy unasked.** Sessions work in Mina-managed worktrees.
7. **Agents propose, the user decides.** What an agent writes into knowledge is a proposal until the user accepts it.
8. **Secrets only in the Keychain.** No tokens in `UserDefaults`, files or logs.
9. **AI content is always visually marked** with the AI accent; what the user writes carries the user accent.
10. **Nothing runs unseen.** Long-running work, every running session and automation is visible (also with the window closed, in the menu bar) and cancellable.

## Testing guidelines

- Unit-test parsers and transforms of the Markdown formats thoroughly, using fixture data in `Tests/Fixtures`.
- Abstract `Process`, PTY, file system, iCloud, EventKit, notifications and the clock behind protocols so services can be tested with fakes. Tests must not call real AI agents and never touch the real iCloud container.
- Add a regression test with every bug fix.

## CI

- PR validation runs on GitHub Actions (`.github/workflows/`) once there is code, as in Sylvra (`specs/architecture.md` §12). Keep it lean: no new workflows, triggers, matrix builds or artifact uploads without a clear reason.
- Releases are built locally, not on CI.

## Working autonomously

The product owner wants agents to build Mina on their own, as far along the roadmap as possible. Agreed rules:

- **Run on.** Build several milestones in a row; report at the end with what was built, what was decided on your own and what is blocked. Ask only for real product decisions.
- **Blocked?** Work around it (a fake, a feature flag, another milestone), keep going and collect the blocker with a proposal for the next report.
- **Check the UI for real.** Launching Mina and driving it with screenshots and clicks is allowed — Mina only, no other apps.
- **Subagents and workflows** may be used freely when they speed up the work (parallel slices, independent reviews).
- **Real Claude Code runs** for end-to-end checks: sparingly, short harmless prompts, the smallest model, in a throwaway repository. Unit tests keep using fakes.
- **Signing:** Xcode's automatic signing with the user's team. Until the iCloud container works, Mina reads a configurable data folder (in development `~/Library/Application Support/Mina/dev`), with the same file formats.
- **Builds:** signed and notarized test builds on iCloud Drive (`/new-version`) are allowed when useful; a GitHub release (`/publish-release`) only when the user asks.
- **iOS app:** build and test it in the simulator; TestFlight and App Store Connect are set up together with the user.
- **Dependencies:** packages by Apple (swift-markdown, swift-collections, swift-algorithms …) and very widely used ones may be added without asking; list each with its reason under *Tech stack*. Anything else: ask first.
- **Sylvra:** copy and adapt what fits (self-update, terminal setup, usage rings, design system structure, scripts); no shared package.
- **UI languages:** English and German, on the Mac and on iOS (String Catalogs in `App/` and `AppIOS/`, kept in step with `scripts/strings.py`). Every new UI string gets its German translation in the same change, in Swiss spelling (`ss`, never `ß`): the users are Swiss. Quick capture understands English and German dates on both; Siri phrases exist in both languages.

## Git workflow

- Small, focused commits with imperative messages (`Add task list parser`).
- Work happens on `main`. **Commit and push on your own** once a step is done and lint and the relevant tests are green; never push a red build.
- Decisions you take on your own while building go into `specs/roadmap.md` (*Decisions taken autonomously*), so they can be revisited.
- The repository is public: no names, internal systems or other details of the user's employer or colleagues.
- Do not commit secrets, `.DS_Store`, `xcuserdata` or build products.
