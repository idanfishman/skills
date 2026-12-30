#!/usr/bin/env bash
# Blocks Claude from merging a pull request that isn't ready, or that has the `critical` label, because
# that merge is the owner's call. Ready means that every check on the head commit passed, and that the
# verifier said this commit works. hooks.json runs it before gh calls and GitHub MCP calls. Exit 2 blocks
# the call and hands stderr back to Claude. If the hook can't read the labels or the checks, it blocks.
#
# It reads the command line, so it stops a mistake, not a deliberate bypass such as a script or `bash -c`.
set -uo pipefail

block() {
  echo "Blocked: $1" >&2
  exit 2
}
command -v jq >/dev/null || block "the merge-gate hook needs jq. Ask the owner to install it."
hooks=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
input=$(cat)
tool=$(jq -er '.tool_name' <<<"$input") || block "the merge-gate hook can't read this call."
cd "$(jq -r '.cwd // "."' <<<"$input")" || block "the merge-gate hook can't open the session's folder."

# check repos/OWNER/REPO/pulls/NUMBER: blocks if the pull request has a critical label in any case, or if
# a check on its head commit has not passed, or if the verifier hasn't passed that commit. A pull request
# with no checks has not passed. GitHub keeps checks in two places, check runs and the older commit
# statuses, so it reads both.
check() {
  local pr=$1 out head commit runs states verdict script repo=${1%/pulls/*}
  out=$(gh api "$pr" --jq '.head.sha, .labels[].name' 2>&1) ||
    block "the merge-gate hook can't read this pull request: ${out%%$'\n'*}"
  if tail -n +2 <<<"$out" | grep -qix critical; then
    block "this pull request has the critical label. Merging it is the owner's call, so hand over its URL."
  fi
  head=$(head -1 <<<"$out")
  commit="${pr%/pulls/*}/commits/$head"
  runs=$(gh api "$commit/check-runs?per_page=100" --paginate \
    --jq '.check_runs[] | .conclusion // "pending"' 2>&1) ||
    block "the merge-gate hook can't read the checks of this pull request: ${runs%%$'\n'*}"
  states=$(gh api "$commit/status?per_page=100" --paginate --jq '.statuses[].state' 2>&1) ||
    block "the merge-gate hook can't read the commit statuses of this pull request: ${states%%$'\n'*}"
  # shellcheck disable=SC2086 # unquoted, so an empty list adds no blank line
  if [ -z "$runs$states" ] || printf '%s\n' $runs $states | grep -qvxE 'success|skipped|neutral'; then
    block "not every check on this pull request passed. Wait with gh pr checks --watch, fix what failed, then merge."
  fi
  script="$(dirname "$hooks")/skills/push/verdict.sh"
  repo=${repo#repos/}
  verdict=$(bash "$script" last "${pr##*/}" "$repo" 2>&1) ||
    block "the merge-gate hook can't read the verifier's verdict: ${verdict%%$'\n'*}"
  case $verdict in
    "$head works") ;;
    "$head "*) block "the verifier doesn't say that this commit works. Fix what it found, push, and run it again. If it couldn't verify the change, the merge is the owner's call, so hand over the URL." ;;
    *) block "the verifier hasn't checked this commit. In a checkout of $repo, run: bash $script carry ${pr##*/}. If that fails, run the verifier as /fishman-sdlc:push does." ;;
  esac
}

if [[ $tool == mcp__* ]]; then
  # Turning on auto-merge also merges, later and without another call.
  case $tool in
    *__merge_pull_request | *__enable_pr_auto_merge)
      check "$(jq -r '.tool_input | "repos/\(.owner)/\(.repo)/pulls/\(.pullNumber)"' <<<"$input")"
      ;;
  esac
  exit 0
fi

cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
continuation=$'\\\n'
cmd=${cmd//"$continuation"/ }

# The hook runs in the session's folder, so after a cd it would look up the wrong repository's pull request.
start='(^|[;&|({]|then|do|else)[[:space:]]*'
moved=""
grep -qE "$start((cd|pushd|popd)([[:space:]]|\$)|export[[:space:]]+GH_REPO=)" <<<"$cmd" && moved=1
need_repo() {
  block "this command changes the repository before the merge, so the merge-gate hook can't tell which pull request it means. Name it: gh pr merge NUMBER --repo OWNER/REPO, or repos/OWNER/REPO/pulls/NUMBER with gh api."
}

# gh api: the REST routes that merge or turn on auto-merge name the pull request in their path.
pull='repos/[^/[:space:]"'\'']+/[^/[:space:]"'\'']+/pulls/[0-9]+'
while read -r pr; do
  [ -n "$pr" ] || continue
  [[ $moved && $pr == *[{}]* ]] && need_repo
  check "$pr"
done < <(grep -Eo "$pull/(merge|ccr/auto_merge)" <<<"$cmd" | grep -Eo "^$pull")

# gh pr merge, where a command starts, so a mention in a commit message doesn't count. gh pr view finds
# the pull request the same way, so it gets the same target and --repo, and gives its URL.
while read -r seg; do
  [ -n "$seg" ] || continue
  # xargs splits the words the way the shell does, so a quoted value stays one word.
  parsed=$(xargs printf '%s\n' <<<"${seg#*merge}" 2>/dev/null) ||
    block "the merge-gate hook can't parse this gh pr merge command."
  words=()
  while IFS= read -r w; do [ -n "$w" ] && words+=("$w"); done <<<"$parsed"
  target="" repo=""
  for ((i = 0; i < ${#words[@]}; i++)); do
    case ${words[i]} in
      -R | --repo) repo=${words[i + 1]:-} && i=$((i + 1)) ;;
      --repo=*) repo=${words[i]#--repo=} ;;
      # These flags take a value, and the value is not the target.
      -b | --body | -F | --body-file | -t | --subject | -A | --author-email | --match-head-commit) i=$((i + 1)) ;;
      -*) ;;
      *) target=${words[i]} ;;
    esac
  done
  [[ $moved && -z $repo && $target != https://* ]] && need_repo
  url=$(gh pr view ${target:+"$target"} ${repo:+--repo "$repo"} --json url --jq .url 2>&1) ||
    block "the merge-gate hook can't find this pull request: ${url%%$'\n'*}"
  check "$(sed -E 's|^https://[^/]+/([^/]+/[^/]+)/pull/([0-9]+)$|repos/\1/pulls/\2|' <<<"$url")"
done < <(grep -Eo "${start}gh[[:space:]]+pr[[:space:]]+merge[^;&|]*" <<<"$cmd")

exit 0
