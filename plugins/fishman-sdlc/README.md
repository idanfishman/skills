# fishman-sdlc

An AI-native SDLC (software development life cycle) for Claude Code. Claude does the work up to the merge gate. An independent verifier and reviewer check each PR, and you hold the gate. It follows Anthropic's [AI-native SDLC playbook](https://claude.com/resources/articles/the-ai-native-sdlc-playbook): skills advise, hooks enforce, and CI and review verify.

## The loop

```mermaid
flowchart TD
    plan["Plan and design<br/>/opsx:propose writes the proposal and the specs"]
    gate1{{"Gate 1<br/>You approve the proposal and the specs"}}
    build["Build and test<br/>Claude builds the change and runs the gate"]
    push["Ship<br/>/fishman-sdlc:push opens the PR"]
    check["Check<br/>The verifier and the reviewer post on the PR,<br/>and the verdict names the commit it checked"]
    found{"Something broken,<br/>or an Important finding?"}
    fix["Fix<br/>Claude shows the defect with a test,<br/>then pushes a fix"]
    stop["Claude stops and<br/>reports to you"]
    ci["Claude archives the OpenSpec change,<br/>and CI runs every check"]
    critical{"Does the PR carry<br/>the critical label?"}
    merge["Claude merges"]
    gate2{{"Gate 2<br/>You review and merge"}}

    plan --> gate1 --> build --> push --> check --> found
    found -- "yes, in round 1 or 2" --> fix --> check
    found -- "yes, after round 2" --> stop
    found -- no --> ci --> critical
    critical -- no --> merge
    critical -- yes --> gate2

    classDef you fill:#fde68a,stroke:#b45309,color:#1f2937
    class gate1,gate2,stop you
```

The yellow steps are yours. Without OpenSpec, there is no gate 1, and the PR body states the intent.

When to use each part:

- Run `/fishman-sdlc:push` when the change is built and the gate passes. It takes the change from there to the merge.
- Run `/fishman-sdlc:review` on its own to review any PR, for example one that a person wrote. It posts findings and never approves.
- The merge gate needs no command. It acts in every session where the plugin is on, whatever starts the merge.

## The parts

| Part | Kind | What it does |
| --- | --- | --- |
| `/fishman-sdlc:push` | Skill | Opens the PR and runs the verifier and the reviewer on it. It fixes what they find, for up to 2 rounds, and an Important finding that nobody ran gets a failing test first. Then it merges once every check passes. A critical PR waits for you. |
| `/fishman-sdlc:review` | Skill | Runs the reviewer and posts its findings as inline PR comments: one reviewer on a PR's first review, or `reviewers=<n>`, merged, then one on each round's fix commits. It never approves. |
| `reviewer` | Agent: Opus, high effort | Reviews the diff against the repository's `REVIEW.md` and the change's intent, from a fresh context. It marks each finding about behavior Proved, with what it ran, or Read. It reports and never edits. |
| `verifier` | Agent: Sonnet, high effort | Runs the gate and exercises each scenario of the change, as its actor. Its verdict is for one commit, and the merge gate reads it. It reports and never fixes. |
| Merge gate | `PreToolUse` hook | Stops Claude from merging a PR that has the `critical` label, whose checks have not all passed, or whose head commit the verifier hasn't passed. |
| OpenSpec board | Mod: a pane beside the chat | Shows the repository's OpenSpec Changes, their tasks and their planning documents. It opens by itself in a repository with an `openspec/` folder. `/openspec` opens it again. |

The short `/push` also works when no other command has that name. Claude Code has a built-in `/review`, so use `/fishman-sdlc:review`.

## Set up a repository

1. Turn on the plugin for the repository:

   ```sh
   claude plugin install fishman-sdlc --marketplace idanfishman/skills --scope project
   ```

   For a team, put the marketplace in the repository's `.claude/settings.json` too, so each clone gets it. Pin `ref` to a release tag, so a new release reaches the repository only when you move the pin:

   ```json
   {
     "extraKnownMarketplaces": {
       "fishman": { "source": { "source": "github", "repo": "idanfishman/skills", "ref": "v1.2.0" } }
     },
     "enabledPlugins": { "fishman-sdlc@fishman": true }
   }
   ```

2. In `CLAUDE.md`, name the gate: one command that runs every check and fails on error. "Done" includes its output.
3. Add a `REVIEW.md`. It names the review passes in order, what counts as Important, the nit cap, and what not to report. It can also name the paths that need three reviewers. Without one, the reviewer runs a bugs pass and a security pass.
4. Create a `critical` label, and have CI add it to each PR that touches a path that needs your review, for example with [actions/labeler](https://github.com/actions/labeler). Without the label, Claude merges each PR whose checks pass.
5. Optional: use [OpenSpec](https://github.com/Fission-AI/OpenSpec) for the intent of each change, with `openspec init --tools claude`. Without it, the PR body states the intent.

## The merge gate

The hook stops Claude from merging a PR in three cases:

- The PR has the `critical` label.
- The PR is not ready. Ready means that every check on the PR's head commit finished as success, skipped or neutral. Check runs and commit statuses both count. A PR with no checks is not ready.
- The verifier hasn't said that the PR's head commit works. The verdict is the verifier's last report on the PR.

It checks `gh pr merge`, the merge and auto-merge routes of `gh api`, and the GitHub MCP merge tools. Auto-merge gets the same rule, because without required checks GitHub can merge at once. The hook looks once, when auto-merge is turned on. It doesn't see a commit that someone pushes after that. If the hook can't read the PR's labels, checks or comments, it blocks. It needs `jq`.

The hook looks up the PR from the session's folder. If the command changes folder with `cd`, or exports `GH_REPO`, it must name the repository, with `--repo` or the PR's URL. Otherwise the hook blocks and tells Claude to name it.

The hook stops a mistake, not an adversary. It reads the command line, so a deliberate bypass can route around it, such as a script or `bash -c`. Where your GitHub plan allows it, add branch protection as the hard boundary.

### The verifier's verdict

The verdict is a comment on the PR that names the commit it checked and the PR's base branch. After a change of base, the PR needs a new one. Back on the old base, the old verdict counts again. It counts only from the repository's owner, a member or a collaborator, because anyone can comment on a public PR. `skills/push/verdict.sh` writes it and reads it:

- `verdict.sh post` posts the verifier's report, and refuses one without a verdict or a commit. The verdict is "works", "doesn't work" or "couldn't verify". When the verifier can't check a change, the merge is yours.
- `verdict.sh carry` keeps the verdict for a later commit when the PR's own code is still the same. That is so after a merge of the base branch or a rebase without conflicts, or a commit that changes only docs, OpenSpec files and tests. Docs are the root `README.md` and `CHANGELOG.md` and the Markdown in the root `docs/`. Tests are `*.test` and `*.spec` files that end in `.js`, `.jsx`, `.ts` or `.tsx`, `*_test.go`, and `__tests__/`. Any other file counts as code. It needs Git 2.38 or later.

## The OpenSpec board

![The OpenSpec board: the Changes view, the proposal of the Google sign-in Change, and a Change that skips specs](../../.github/assets/openspec-board.webp)

The board reads `openspec/changes/` and its archive. It is read-only: files stay the source of truth.

- **Changes** puts each Change in one column: Planning, Ready to implement, Implementation started, Tasks complete or Archived. The board sets the column from the files. OpenSpec itself has no such status. A Change is in Planning until its schema's planning documents all exist and its task document has tasks.
- Each Change shows its checked tasks, such as `4 / 5`, and a bar. A Change with no task document shows "Tasks not defined", not 0%. An archived Change keeps its count, and its open tasks show as unfinished. Checked tasks and archiving do not mean that tests passed or that code shipped.
- Search the Changes by title or folder name. Filter them to the ones not archived, the ones with open tasks or the archived ones. Sort them by name, by the most recent edit, by the most tasks done or by the most open tasks.
- **Tasks** lists the open tasks of each Change. You can show the checked tasks too, filter by Change and hide archived Changes.
- Pick a Change to read its documents. **Copy** copies the document, and **Open file** opens it in your default app. The buttons below a document put the Change's next command in the prompt box. Nothing runs until you send it.
- **← Back**, or the pane's close button, goes back to where you came from. On the list, the close button closes the pane.
- The board refreshes at once when Claude edits a file in `openspec/`, and every 5 seconds for edits from other tools. "Claude edited" marks a Change whose files Claude edited in this session.

### Custom schemas

The board follows the schema of each Change, as OpenSpec resolves it: from the Change's `.openspec.yaml`, from `openspec/config.yaml`, or the default `spec-driven`. It asks the `openspec` CLI with `openspec status --change <name> --json`, so a schema in `openspec/schemas/` brings its own documents to the board. The tasks come from the document that the schema's apply step requires.

- The CLI does not read archived Changes. The board reads an archived Change's schema name from its `.openspec.yaml` or `config.yaml`, and matches its files to that schema's documents, as the CLI gave them for an active Change.
- Without the `openspec` CLI on the path, the board says so. It reads `spec-driven` Changes from their files, `skip_specs` included. For another schema, each Markdown file in the Change becomes a document, and the one with checkboxes holds the tasks.

The board is a mod, which uses the early-access Claude Code plugin API. It draws with the elements every surface has, so it works in the terminal and in the desktop app.
