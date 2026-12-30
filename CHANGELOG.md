# Changelog

All notable changes to the plugins in the `fishman` marketplace are in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the plugins use [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.8.0] - 2026-12-30

### Added

- The merge gate needs the verifier's verdict: Claude can't merge a PR until the verifier's last report says that its head commit works. The verdict stays valid when only docs, OpenSpec files or tests changed after it, or when the base branch was merged in. When the verifier can't check a change, the merge is yours.

### Changed

- The reviewer marks each finding Proved, with the command it ran and the output, or Read. Before `/fishman-sdlc:push` fixes an Important finding marked Read, it writes a test that shows the defect. If the test passes, the code stays as it is, and the thread gets the test.
- When a PR isn't clean after two rounds, `/fishman-sdlc:push` also reports the belief that both fixes shared, and what a test of it showed.
- `/fishman-sdlc:push` runs three reviewers when the repository's `REVIEW.md` asks for it.

### Fixed

- On the OpenSpec board, "Continue planning" fills in `/opsx:propose continue <id>`, not `/opsx:continue`, which a default setup doesn't have. A complete Change offers `/fishman-sdlc:push`, which archives it.

## [1.7.2] - 2026-12-29

### Fixed

- The merge gate checks the right PR. If a command changes folder with `cd` or exports `GH_REPO`, Claude must name the repository to merge. Before, the gate could check a PR with the same number in another repository.
- The merge gate reads a `--repo` that follows a line break in the command.
- The merge gate counts commit statuses as checks. Before, it allowed a merge when a commit status had failed or was pending.

## [1.7.1] - 2026-12-21

### Changed

- The `verifier` subagent runs on Sonnet at high effort, not medium. It exercises each scenario of a change more thoroughly before `/fishman-sdlc:push` merges it.

## [1.7.0] - 2026-12-08

### Changed

- `/fishman-sdlc:review` runs one reviewer on a PR's first review, not three. An optional `reviewers=<n>` sets how many run. Three reviewers on a small change cost more than they find.
- `/fishman-sdlc:push` asks for `reviewers=3` when the change is large, or when a missed defect would be costly or hard to undo. Otherwise it takes the default of one.

## [1.6.2] - 2026-12-06

### Changed

- The OpenSpec board groups Changes under a header for each stage again, and each Change is one line: its title and its task count. A long title ends in an ellipsis instead of wrapping. A dot before the title marks a Change Claude edited in this session. The bar from 1.6.1 is gone; the count says the same.

## [1.6.1] - 2026-12-06

### Changed

- The OpenSpec board shows each Change on one line: its title, a bar, its task count and its stage. Active Changes come first, in stage order. Archived Changes fold into one line that counts the ones with unfinished tasks; press Show, or pick the Archived filter, to list them.

## [1.6.0] - 2026-12-02

### Changed

- `/fishman-sdlc:review` runs three reviewers on a PR's first review, in parallel, and posts what they found as one review. One run finds a different part of the defects each time: on one repository, two runs on the same commit shared at most one Important finding, and three runs together found every known one. A later review runs one reviewer on the commits since the last review.
- `/fishman-sdlc:push` ends the loop after a round with no Important finding and a verifier that says the change works. Its nits stay as follow-ups in the PR body. Before, fixing them started another round.
- `/fishman-sdlc:push` keeps a fix round to what the review found. A hardening note, a scanner warning or another review's suggestion goes to you in the PR body. Claude fixes it in the round only when it is Important by `REVIEW.md`, and then with a test.

## [1.5.0] - 2026-11-29

### Added

- `fishman` adds `go-pro`. Run `/fishman:go-pro` on a task, and Claude rewrites your prompt the way a top professional in the field would ask for it: deeper, not bigger. It writes the new prompt to the `context-engineering` standard, shows it to you, and doesn't start it until you say so.

## [1.4.1] - 2026-11-20

### Added

- The OpenSpec board has a **Copy** button beside the file path. It copies the document you read. The pane does not let you select text.

### Changed

- The OpenSpec board shows a task document as Markdown, like the other documents. Checkboxes show as ☐ and ☑, and code in backticks shows as code.
- The Tasks view groups the open tasks by Change. Click a Change's title to open it. Checked tasks stay hidden until you show them.
- **← Back** takes you back to where you came from. While a Change is open, the pane's close button also goes back. On the list, it closes the pane.

### Removed

- The board's "Apply next task" button.

### Fixed

- **Open file** opens the document in your default app. Before, it did nothing in the desktop app.

## [1.4.0] - 2026-11-17

### Added

![The OpenSpec board: the Changes view, the proposal of the Google sign-in Change, and a Change that skips specs](https://github.com/idanfishman/skills/raw/v1.4.0/.github/assets/openspec-board.webp)

- `fishman-sdlc` adds an OpenSpec board: a pane beside the chat that shows your OpenSpec Changes, their tasks and their planning documents. It opens by itself in a repository with an `openspec/` folder, and `/openspec` opens it again. See [its README](https://github.com/idanfishman/skills/tree/v1.4.0/plugins/fishman-sdlc#the-openspec-board).
  - Each Change sits in a column the board sets from its files, from Planning to Archived, and shows its checked tasks, such as `4 / 5`. An archived Change keeps its count, so its open tasks stay visible.
  - Search, filter and sort the Changes. Search matches a title or a folder name. Filter to the Changes not archived, with open tasks or archived. Sort by name, recent edits, tasks done or open tasks.
  - A Tasks view lists every task as Open or Completed, filtered by Change.
  - The board follows each Change's OpenSpec schema, a custom one too. It asks the `openspec` CLI which documents the schema has and where its tasks are. Without the CLI, it reads every Change as the default `spec-driven` schema.
  - The board is read-only. Its buttons put an `/opsx:*` command in the prompt box, and nothing runs until you send it.
  - It refreshes when Claude edits a file in `openspec/`, and every 5 seconds for other edits.

## [1.3.2] - 2026-11-14

### Changed

- Claude can now start `/fishman-sdlc:push` itself when you ask it to push or ship the work. Before, only you could start it, by typing the command. The merge gate still stops Claude from merging a critical PR or a PR that is not ready.

## [1.3.1] - 2026-11-14

### Changed

- The `fishman-sdlc` merge gate also stops Claude from merging a PR that is not ready. Ready means that every check on the PR's head commit passed. A PR with no checks is not ready. The hook also blocks when it can't read the checks.

## [1.3.0] - 2026-11-14

### Added

- The `fishman-typescript` plugin is a TypeScript style guide. The Google TypeScript Style Guide is the standard, and Ultracite on Biome enforces it. Turn it on per repository, as [its README](https://github.com/idanfishman/skills/tree/v1.3.0/plugins/fishman-typescript) says.
  - A hook loads the guide at session start, but only in a repository with a `tsconfig.json`.
  - `STYLEGUIDE.md` lists every rule, with an id and the tool that holds it. A reviewer, such as the `reviewer` agent of `fishman-sdlc`, cites these ids. It reports only the rules that no tool holds.
  - `biome.jsonc` extends Ultracite and changes its settings where they differ from Google, such as single quotes. Copy it to your repository root.
  - The guide departs from Google in four places. There is no `enum` and no parameter property, because Node strips types. File names are kebab-case, as the shadcn/ui CLI writes them. A default export is allowed only where a tool reads one. Where Biome bans what Google allows, such as `forEach` or `!`, the lint gate wins, and the escape is a `biome-ignore` comment with a reason.

## [1.2.0] - 2026-11-14

### Added

- The `fishman-sdlc` plugin runs an AI-native SDLC. Claude does the work up to the merge, and you hold the merge gate. Turn it on per repository, as [its README](https://github.com/idanfishman/skills/tree/v1.2.0/plugins/fishman-sdlc) says.
  - `/fishman-sdlc:push` opens the PR and runs a verifier and a reviewer on it. It fixes what they find, for up to 2 rounds. Then it merges when every check passes. A PR with the `critical` label waits for you.
  - `/fishman-sdlc:review` runs the reviewer and posts its findings as inline PR comments. It never approves.
  - The `reviewer` agent checks the diff against the repository's `REVIEW.md` and the intent of the change. The `verifier` agent runs the gate and tries each scenario of the change as its actor. Both agents only report.
  - A hook stops Claude from merging a PR that has the `critical` label, through `gh` or the GitHub MCP tools.

### Changed

- The marketplace now has two plugins. The `fishman` plugin keeps the writing skills, with no change to them.

## [1.1.0] - 2026-11-13

### Added

- The `context-engineering` skill writes and reviews context that Claude reads: `SKILL.md`, `CLAUDE.md`, agent system prompts, tool descriptions, and procedures or docs for agents. It keeps only what changes what Claude does. It puts each part where Claude loads it when needed. It writes the wording to the `no-fluff` standard. Run it as `/fishman:context-engineering [file]`. Give it a file path to review and rewrite that file, with a list of what it cut, moved or changed. Claude also loads it when you create or edit one of these files. The skill is based on the Anthropic post [The new rules of context engineering for Claude 5 generation models](https://claude.dev/blog/the-new-rules-of-context-engineering-for-claude-5-generation-models/).

## [1.0.0] - 2026-11-13

### Added

- The `no-fluff` skill writes or rewrites text to a clear-writing standard based on ASD-STE100 Simplified Technical English. Run it as `/fishman:no-fluff [text or file]`. Give it a file path to rewrite that file, or a description to write new text. Claude also loads it when you ask for plain, simple or clear language.
- The `come-again` skill tells Claude to explain its last answer again in `no-fluff` style. Claude first gives 2–3 sentences of context, then the answer. Run it as `/fishman:come-again [part]` to explain only one part. Claude loads it only when you run the command.

[unreleased]: https://github.com/idanfishman/skills/compare/v1.8.0...HEAD
[1.8.0]: https://github.com/idanfishman/skills/compare/v1.7.2...v1.8.0
[1.7.2]: https://github.com/idanfishman/skills/compare/v1.7.1...v1.7.2
[1.7.1]: https://github.com/idanfishman/skills/compare/v1.7.0...v1.7.1
[1.7.0]: https://github.com/idanfishman/skills/compare/v1.6.2...v1.7.0
[1.6.2]: https://github.com/idanfishman/skills/compare/v1.6.1...v1.6.2
[1.6.1]: https://github.com/idanfishman/skills/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/idanfishman/skills/compare/v1.5.0...v1.6.0
[1.5.0]: https://github.com/idanfishman/skills/compare/v1.4.1...v1.5.0
[1.4.1]: https://github.com/idanfishman/skills/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/idanfishman/skills/compare/v1.3.2...v1.4.0
[1.3.2]: https://github.com/idanfishman/skills/compare/v1.3.1...v1.3.2
[1.3.1]: https://github.com/idanfishman/skills/compare/v1.3.0...v1.3.1
[1.3.0]: https://github.com/idanfishman/skills/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/idanfishman/skills/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/idanfishman/skills/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/idanfishman/skills/releases/tag/v1.0.0
