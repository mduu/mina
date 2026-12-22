---
name: publish-release
description: Publish a Mina build as a GitHub Release (tag v<version>, upload the notarized DMG) with release notes written from the user's point of view. Only when the user explicitly asks to release/publish a build ("/publish-release", "release das", "auf GitHub veröffentlichen").
---

# Publish a release on GitHub

Taken over from Sylvra. Publishing is outward-facing: only on the user's explicit request. If `scripts/publish.sh` does not exist yet, say so and stop.

1. **Which build**: the version in `Mina.xcodeproj/project.pbxproj` at `HEAD`. A notarized `.build/release/Mina-<that version>.dmg` must exist (`xcrun stapler validate`); `publish.sh` refuses a DMG whose version differs from HEAD. If it is missing or for another version, build it first with the `new-version` step 3 (no bump unless HEAD has unreleased changes after the last bump — then ask).
2. **Preconditions** (the script checks them too): working tree committed, `main` pushed, no release `v<version>` yet, `gh auth status` logged in.
3. **Release notes**: write what changed **for the user**, not the list of commits (step below). Put them in a Markdown file in the scratchpad.
4. **Publish**: `scripts/publish.sh --notes <file>`, with `--draft` too when the user wants to review it on GitHub first. It tags `v<version>`, pushes the tag, creates the release with the install notes and *What's new since v<previous>* from the file, and prints the notes as GitHub stored them.
5. **Report** the release URL, the download link https://github.com/mduu/mina/releases/latest, and the **release notes exactly as printed by the script** (the stored text from GitHub, not your draft), in a fenced Markdown block so the user can check them at once.

## Writing the release notes

Source: `git log <previous tag>..HEAD` and, for every commit that may change what the user sees, its diff (`git show`). A commit message says what the code does; find out what the user notices.

- **Ask for each change: what can the user do now, or what works now, that did not before?** Describe that, with where to find it (the view, the button, the menu, the setting). Not how it is built.
- **Group** under `### New`, `### Improved` and `### Fixed`; leave out a group that is empty. Several commits of one feature become one point; one commit with two visible effects can become two.
- **Leave out** what the user does not notice: refactors, tests, specs, the README, scripts, CI, version bumps, changes only to the development setup. If nothing is left, write one line: *Internal changes only; nothing changes for you.*
- **Fixes**: say what works now (*Meetings that were deleted in your calendar now go away*), not the defect in the code.
- **Name costs and limits** the user must know: a setting that uses Claude usage, a step that only works while Mina is open, something that needs a new permission.
- **iOS**: mark changes that are only in the iOS app with *(iPhone)*; the DMG is the Mac app, the iPhone app comes through TestFlight.
- **Language**: English (the repository is public and in English), simple English after ASD-STE100 as in the README: short sentences, active voice, one idea per sentence, no marketing words (*powerful*, *seamless*, *beautiful*). Use the UI's own names for buttons and settings, in *italics*.
- Bullets of one or two sentences. No commit hashes, no file names, no internal module names.

Example:

```markdown
### New
- *Refresh Calendar* reads your calendar again and asks its servers for changes. It is next to *Meetings* on *Today*, in the header of *Week* and in the *View* menu (⌘R).
- When a meeting later today is added, moved, declined or cancelled, Claude writes the note in the briefing again. Each new note uses Claude usage. You can turn this off in *Settings › Briefing*.

### Fixed
- Meetings that you deleted in Outlook now go away in Mina. Before, they stayed until macOS synchronized the calendar by itself.
```
