#!/usr/bin/env bash
# Records the verifier's verdict on the commit it checked, as the commit status `verifier`. The merge-gate
# hook lets a pull request merge only when its head commit has that status and it says success.
#
#   verdict.sh post PR REPORT   posts the report on the pull request and sets the status from its verdict.
#   verdict.sh carry PR         sets success on the head commit if the pull request's own code is the same as
#                               when the verifier last said it works. Exit 1: run the verifier again.
#
# Run it in a checkout of the pull request's repository, with the pull request's remote as origin.
set -uo pipefail

die() {
  echo "$1" >&2
  exit 1
}
[[ ${1:-} =~ ^(post|carry)$ && ${2:-} =~ ^[0-9]+$ ]] || die "usage: verdict.sh post PR REPORT | verdict.sh carry PR"
repo='repos/{owner}/{repo}'
pr=$2

set_status() { # COMMIT STATE DESCRIPTION [URL]
  gh api "$repo/statuses/$1" --silent -f context=verifier -f state="$2" -f description="${3:0:140}" \
    ${4:+-f} ${4:+"target_url=$4"} || die "Can't set the verifier status on $1."
  echo "verifier: $2 on ${1:0:7}. $3"
}

post() {
  local report=$1 verdict commit state url
  verdict=$(sed -n 's/^\*\*Verdict:\*\* //p' "$report" | head -1)
  verdict=${verdict//’/\'}
  case $verdict in
    works.*) state=success ;;
    "doesn't work."*) state=failure ;;
    "couldn't verify."*) state=error ;;
    *) die "The report needs a line that starts with **Verdict:** works. or **Verdict:** doesn't work. or **Verdict:** couldn't verify. with the full stop, and then the reason." ;;
  esac
  # shellcheck disable=SC2016 # the backquotes are Markdown
  commit=$(sed -nE 's/^\*\*Commit:\*\* `?([0-9a-f]{40})`?$/\1/p' "$report" | head -1)
  [ -n "$commit" ] || die "The report needs a line with the full hash of the commit that was checked: **Commit:** HASH"
  gh api "$repo/commits/$commit" --silent || die "GitHub doesn't have commit $commit. Push it first."
  url=$({ cat "$report" && printf '\n\n<!-- fishman-sdlc:verify -->\n'; } |
    gh api "$repo/issues/$pr/comments" -F body=@- --jq .html_url) || die "Can't post the report on the pull request."
  set_status "$commit" "$state" "$verdict" "$url"
}

# code COMMIT: an id of what the pull request changes at COMMIT, without docs, specs and tests. Empty means
# that it changes nothing else. patch-id leaves out line numbers, so a merge of the base branch keeps the id.
code() {
  local from
  from=$(git merge-base "origin/$base" "$1") || return 1
  git diff-tree -p --full-index "$from" "$1" -- . \
    ':(exclude)docs' ':(exclude)openspec' ':(exclude,glob)*.md' \
    ':(exclude,glob)**/*.test.*' ':(exclude,glob)**/*.spec.*' ':(exclude,glob)**/*_test.*' \
    ':(exclude,glob)**/test/**' ':(exclude,glob)**/tests/**' ':(exclude,glob)**/__tests__/**' |
    git patch-id --verbatim | cut -d' ' -f1
}

carry() {
  local head now last state before
  head=$(gh api "$repo/pulls/$pr" --jq '"\(.base.ref) \(.head.sha)"') || die "Can't read the pull request."
  base=${head% *} head=${head##* }
  cd "$(git rev-parse --show-toplevel)" || die "Run this in a checkout of the repository."
  git fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" "refs/pull/$pr/head" ||
    die "Can't fetch the pull request from origin."
  now=$(code "$head") || die "Can't compare the pull request with $base. Run the verifier again."
  if [ -z "$now" ]; then
    set_status "$head" success "Nothing to verify: the pull request changes only docs, specs and tests."
    return
  fi

  last=$(gh api "$repo/issues/$pr/comments?per_page=100" --paginate --jq '.[].body
    | select(contains("<!-- fishman-sdlc:verify -->")) | capture("\\*\\*Commit:\\*\\* `?(?<sha>[0-9a-f]{40})").sha') ||
    die "Can't read the comments of the pull request."
  last=$(tail -1 <<<"$last")
  [ -n "$last" ] || die "The verifier hasn't checked this pull request. Run it."
  state=$(gh api "$repo/commits/$last/status?per_page=100" --paginate \
    --jq '.statuses[] | select(.context == "verifier") | .state') || die "Can't read the statuses of $last."
  [ "$state" = success ] || die "The verifier's last verdict, on ${last:0:7}, isn't that the change works. Run it again after the fix."
  git cat-file -e "$last^{commit}" 2>/dev/null || git fetch -q origin "$last" || die "Can't fetch $last. Run the verifier again."
  before=$(code "$last") || die "Can't compare $last with $base. Run the verifier again."
  [ "$now" = "$before" ] || die "The code changed since ${last:0:7}, the last commit that the verifier said works. Run the verifier again."
  set_status "$head" success "Works, carried over from ${last:0:7}: the pull request's own code is the same."
}

case $1 in
  post) [ -r "${3:-}" ] || die "Can't read the report: ${3:-no file given}." ; post "$3" ;;
  carry) carry ;;
esac
