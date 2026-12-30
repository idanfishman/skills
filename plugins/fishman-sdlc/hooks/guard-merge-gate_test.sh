#!/usr/bin/env bash
# Feeds guard-merge-gate.sh one PreToolUse payload per case and checks that it blocks (2) or allows (0).
set -uo pipefail

guard="$(dirname "$0")/guard-merge-gate.sh"
fail=0

check() {
  local want=$1 payload=$2 got
  bash "$guard" <<<"$payload" >/dev/null 2>&1
  got=$?
  if [ "$got" != "$want" ]; then
    echo "FAIL want $want got $got: $payload"
    fail=1
  fi
}
run() { jq -nc --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}'; }
mcp() { jq -nc --arg t "mcp__github__$1" --argjson n "$2" '{tool_name: $t, tool_input: {owner: "o", repo: "r", pullNumber: $n}}'; }

# A gh on PATH that stands in for the real one. It answers the calls that the hook and verdict.sh make:
#   gh pr view [TARGET] [--repo REPO]: the URL of pull request TARGET, or of pull request 1 without one.
#   gh api repos/OWNER/REPO/pulls/N: the head commit, which is N with zeros before it, then the labels. Or the
#   verdict's marker, with main as the base branch.
#   gh api repos/OWNER/REPO/commits/HEAD/check-runs: one check conclusion per line.
#   gh api repos/OWNER/REPO/commits/HEAD/status: one commit status per line.
#   gh api repos/OWNER/REPO/issues/N/comments: the comments of a pull request, through --jq.
# Pull request 2 has the Critical label, and so does each pull request in other/repo. gh can't read
# pull request 3. Pull request 4 has a failed check, 5 has a pending check, and 6 has no checks. gh
# can't read the checks of 7. 8 has a failed commit status, 9 has a pending one, 10 has a passed one
# and no check runs, and gh can't read the statuses of 11. The verifier says that 12 doesn't work, it
# hasn't checked 13, it checked an older commit of 14, and gh can't read the comments of 15. Each other pull
# request has a docs label, its checks passed, and the verifier says it works.
stub=$(mktemp -d)
trap 'rm -rf "$stub"' EXIT
cat >"$stub/gh" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = pr ]; then
  n=1 repo=o/r
  shift 2
  while [ $# -gt 0 ]; do
    case $1 in
      --repo | -R) repo=$2 && shift ;;
      --json | --jq) shift ;;
      */pull/*) repo=$(cut -d/ -f4-5 <<<"$1") n=${1##*/} ;;
      *) n=$1 ;;
    esac
    shift
  done
  echo "https://github.com/$repo/pull/$n"
  exit 0
fi
number() { n=${1#*/commits/} && n=$((10#${n%%/*})); }
[[ ${4:-} != *base.ref* ]] || exec jq -nr "{base: {ref: \"main\"}} | $4"
case $2 in
  */check-runs*)
    number "$2"
    case $n in
      4) printf 'success\nfailure\n' ;;
      5) printf 'success\npending\n' ;;
      6 | 10) ;;
      7) echo "HTTP 500: Server Error" >&2 && exit 1 ;;
      *) printf 'success\nskipped\n' ;;
    esac
    ;;
  */status*)
    number "$2"
    case $n in
      8) echo failure ;;
      9) echo pending ;;
      10) echo success ;;
      11) echo "HTTP 500: Server Error" >&2 && exit 1 ;;
    esac
    ;;
  */comments*)
    n=${2#*/issues/} n=${n%%/*} verdict=works. commit=$n
    case $n in
      12) verdict="doesn't work." ;;
      13) verdict="" ;;
      14) commit=1 ;;
      15) echo "HTTP 500: Server Error" >&2 && exit 1 ;;
    esac
    while [ "$1" != --jq ]; do shift; done
    printf '**Verdict:** %s\n**Commit:** %040d\n\n<!-- fishman-sdlc:verify into main -->' "$verdict" "$commit" |
      jq -Rs '[{body: ., author_association: "MEMBER"}]' | jq -r "$2"
    ;;
  */pulls/3) echo "HTTP 404: Not Found" >&2 && exit 1 ;;
  */pulls/2 | repos/other/repo/*) printf '%040d\nCritical\n' "${2##*/}" ;;
  *) printf '%040d\ndocs\n' "${2##*/}" ;;
esac
STUB
chmod +x "$stub/gh"
export PATH="$stub:$PATH"

# gh pr merge.
check 0 "$(run "gh pr merge 1 --squash")"
check 2 "$(run "gh pr merge 2 --squash")"
check 2 "$(run "gh pr merge 3 --squash")"
check 2 "$(run "gh pr merge https://github.com/o/r/pull/2 --auto")"
check 2 "$(run "gh pr merge -R other/repo 1")"
check 0 "$(run 'gh pr merge --squash --subject "Fix 3 bugs"')"
check 2 "$(run "git push && gh pr merge 2 --squash")"
check 2 "$(run "if gh pr checks 2; then gh pr merge 2 --squash; fi")"
check 0 "$(run 'git commit -m "Run gh pr merge 2 after CI"')"
check 2 "$(run $'gh pr merge 1 --squash \\\n  --repo other/repo')"
check 0 "$(run $'gh pr merge 1 \\\n  --squash')"

# After a cd, the hook can't tell which repository the merge is for, unless the command names it.
check 2 "$(run "cd ../other && gh pr merge 1 --squash")"
check 2 "$(run "(cd ../other; gh pr merge --squash)")"
check 2 "$(run $'cd ../other\ngh pr merge 1')"
check 2 "$(run "pushd ../other && gh pr merge 1")"
check 2 "$(run "export GH_REPO=other/repo; gh pr merge 1")"
check 2 "$(run "cd ../other && gh api -X PUT repos/{owner}/{repo}/pulls/1/merge")"
check 0 "$(run "cd ../other && gh pr merge 1 --repo o/r")"
check 0 "$(run "cd ../other && gh pr merge https://github.com/o/r/pull/1")"
check 0 "$(run "cd ../other && gh api -X PUT repos/o/r/pulls/1/merge")"
check 2 "$(run "cd ../other && gh pr merge 1 --repo other/repo")"
check 0 "$(run "cd ../other && gh pr view 1")"

# A pull request that isn't ready.
check 2 "$(run "gh pr merge 8 --squash")"
check 2 "$(run "gh pr merge 9 --squash")"
check 0 "$(run "gh pr merge 10 --squash")"
check 2 "$(run "gh pr merge 11 --squash")"
check 2 "$(run "gh pr merge 12 --squash")"
check 2 "$(run "gh pr merge 13 --squash")"
check 2 "$(run "gh pr merge 14 --squash")"
check 2 "$(run "gh pr merge 15 --squash")"
check 2 "$(run "gh pr merge 4 --squash")"
check 2 "$(run "gh pr merge 5 --squash")"
check 2 "$(run "gh pr merge 6 --auto")"
check 2 "$(run "gh pr merge 7 --squash")"

# gh api and the GitHub MCP tools.
check 0 "$(run "gh api -X PUT repos/o/r/pulls/1/merge")"
check 2 "$(run "gh api -X PUT repos/o/r/pulls/2/merge")"
check 2 "$(run "gh api -X PUT repos/o/r/pulls/2/ccr/auto_merge")"
check 0 "$(mcp merge_pull_request 1)"
check 2 "$(mcp merge_pull_request 2)"
check 2 "$(mcp enable_pr_auto_merge 2)"
check 2 "$(run "gh api -X PUT repos/o/r/pulls/4/merge")"
check 2 "$(mcp merge_pull_request 5)"
check 2 "$(mcp enable_pr_auto_merge 6)"

# Other work, and a hook that can't run.
check 0 "$(run "gh pr view 2")"
check 0 "$(jq -nc '{tool_name: "Edit", tool_input: {file_path: "x"}}')"
check 2 'not json'
PATH=/nonexistent "$BASH" "$guard" <<<"$(run "gh pr merge 2 --squash")" >/dev/null 2>&1
nojq=$?
[ "$nojq" = 2 ] || { echo "FAIL want 2 got $nojq: the hook without jq on PATH"; fail=1; }

[ "$fail" = 0 ] && echo "guard-merge-gate: all cases pass"
exit "$fail"
