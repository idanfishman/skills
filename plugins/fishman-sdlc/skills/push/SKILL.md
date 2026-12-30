---
name: push
description: Open a PR for verified work, have it checked independently on the PR, fix what's found, and merge it once CI passes, unless it is critical. Use when the user asks to push or ship the work.
---

Push the current work as a pull request. The steps below add an independent check, recorded on the PR.

1. Run `git fetch origin`, then rebase onto the default branch if this branch is behind it. Branch from the default branch, as `<type>/<change-id>` when the work implements an OpenSpec change. If the change needs an open PR's change, branch from that PR's branch and open yours against it (`gh pr create --base <its branch>`). If that PR lands first, GitHub retargets yours to the default branch. Then merge the default branch in, push it, and run steps 5 and 6 again before step 7.
2. Stage what belongs in this change and show what will be committed. If the gate that `CLAUDE.md` names hasn't passed on it, run it now. Tick an OpenSpec change's `tasks.md` boxes in the commits that do the work.
3. Write the message in Conventional Commits format. The subject is at most 50 characters, imperative, lowercase after the type, with no trailing period. Add a body only when the "why" is not obvious from the subject.
4. Push, then open the PR with `gh pr create`. The title mirrors the commit subject. The body says what changed and why, and carries `OpenSpec: <change-id>` when there is one.
5. Check it independently, on the PR:
   - Run the `verifier` subagent. Give it the PR number and the command that posts its report: `bash ${CLAUDE_SKILL_DIR}/verdict.sh post <PR number> <report file>`. The merge gate reads the verdict and the commit from that comment. Never write or edit such a comment yourself.
   - Run `/fishman-sdlc:review`, which posts the reviewer's findings as inline comments. It runs one reviewer. Add `reviewers=3` when `REVIEW.md` asks for it, when the change is large, or when a missed defect would be costly or hard to undo.
6. Fix what they found:
   - A round with no Important finding, and a verifier that says the change works, is the last round. Leave its nits as they are, answer their threads as below, list them in the PR body as follow-ups, and go to step 7.
   - If the verifier couldn't verify the change, get it what it says it needs and run it again. If this session can't, stop: the merge is the owner's. Report the PR URL and what nobody checked.
   - Fix each thing the verifier found broken, and every Important review finding, as a follow-up commit, and push it.
   - Before you fix an Important finding marked Read, write a test of the case it describes and see it fail. If the test reaches that case and passes, the finding is wrong: change no code, and answer its thread with the test and its result. If no test can reach the case, say why in the thread, then fix it. A finding about text needs no test. A round whose Important findings were all wrong counts as clean.
   - Fix only what the round found. Leave a hardening note, a scanner warning or another review's suggestion for the owner, in the PR body. If it is Important by `REVIEW.md`, treat it as a finding of this round, with its test.
   - Then repeat step 5 on the new head.
   - If it isn't clean after two rounds, stop and report. Name the belief about the cause that both fixes shared, test that belief, and say what the test showed.
   - Nits don't block. After the last round, leave a nit as is.
   - A review thread is yours only when it is unresolved and holds exactly one comment, which contains `<!-- fishman-sdlc:review -->`. Any reply makes it the owner's. Answer each of yours with one reply that ends in `<!-- fishman-sdlc:review -->`, and resolve it: fixed, naming the commit; wrong, with the test that shows it; or a nit left as is, saying why. An Important finding still open after two rounds stays unresolved, and so does every thread that isn't yours.
7. When the last round is clean, archive the OpenSpec change, if there is one, as the PR's final commit: `openspec archive <change-id> --yes`, then `openspec validate --all --strict`. Push it. If the head is no longer the commit that the verifier checked, run `bash ${CLAUDE_SKILL_DIR}/verdict.sh carry <PR number>`. It keeps the verdict when only docs, specs or tests changed, or when the new commits come from the base branch. If it fails, run steps 5 and 6 again. Then wait for CI with `gh pr checks --watch`. When every check passes, merge with `gh pr merge --squash --delete-branch`, and report the PR URL.
   - A PR labelled `critical` waits for the owner's review. The merge-gate hook refuses it, so report its URL and say it is critical.
   - The hook also refuses while a check fails or is pending, when the verifier hasn't said that this commit works, or when it can't read the labels or the checks. Do what its message says once, then report the message.
8. Never merge past a failing check, and never disable or bypass one.

If a `gh pr` command fails because GitHub's GraphQL API is blocked, as in Claude Code cloud sessions, use its REST route through `gh api`.

Ask before you force-push a branch that someone else may already have pulled.
