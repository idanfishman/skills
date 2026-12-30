#!/usr/bin/env bash
# Records the verifier's verdict on a pull request, as a comment that names the commit it checked. The
# merge-gate hook lets a pull request merge only when the last verdict says that its head commit works.
#
#   verdict.sh post PR REPORT       posts the verifier's report, when it states a verdict and a commit.
#   verdict.sh carry PR             posts the same verdict for the head commit, if the pull request's own code
#                                   is the same as when the verifier said it works. Exit 1: run the verifier.
#   verdict.sh last PR OWNER/REPO   prints the last verdict: the commit, then "works" or another verdict.
#
# Run post and carry in a checkout of the pull request's repository, with its remote as origin.
set -uo pipefail

die() {
  echo "$1" >&2
  exit 1
}
[[ ${1:-} =~ ^(post|carry|last)$ && ${2:-} =~ ^[0-9]+$ ]] ||
  die "usage: verdict.sh post PR REPORT | verdict.sh carry PR | verdict.sh last PR OWNER/REPO"
repo='repos/{owner}/{repo}'
pr=$2
# Reads the commit and the verdict from a report. The verdict ends at its full stop, so "works, except" is none.
parse='capture("(^|\n)\\*\\*Verdict:\\*\\* (?<verdict>works|doesn[\u0027\u2019]t work|couldn[\u0027\u2019]t verify)\\.[^\n]*\r?\n+\\*\\*Commit:\\*\\* `?(?<commit>[0-9a-f]{40})\\b")
  | "\(.commit) \(.verdict)"'

# The verdict's marker names the base branch. When the base changes, the pull request changes with it, so the
# verdict no longer counts.
marker() {
  gh api "$repo/pulls/$pr" --jq '"<!-- fishman-sdlc:verify into \(.base.ref) -->"' || die "Can't read the pull request."
}

last() {
  # Anyone can comment on a public repository, so only a verdict from someone who can work on it counts. The
  # report can quote a marker, so its last one counts. A cloud session adds a footer after it.
  local all marker
  marker=$(marker) || exit 1
  all=$(gh api "$repo/issues/$pr/comments?per_page=100" --paginate --jq ".[]
    | select(.author_association | IN(\"OWNER\", \"MEMBER\", \"COLLABORATOR\"))
    | .body | select([scan(\"<!-- fishman-sdlc:verify into \\\\S+ -->\")] | last == $(jq -n --arg m "$marker" '$m')) | $parse") || die "Can't read the comments of the pull request."
  tail -1 <<<"$all"
}

comment() { # the report comes on stdin
  local marker
  marker=$(marker) || exit 1
  { cat && printf '\n\n%s\n' "$marker"; } | gh api "$repo/issues/$pr/comments" -F body=@- --jq .html_url ||
    die "Can't post the verdict on the pull request."
}

post() {
  local verdict commit
  verdict=$(jq -Rsr "$parse" "$1")
  commit=${verdict%% *}
  [ -n "$commit" ] || die "The report needs these two lines, the verdict with its full stop:
**Verdict:** works. or doesn't work. or couldn't verify. Then the reason.
**Commit:** the full hash of the commit that was checked"
  gh api "$repo/commits/$commit" --silent || die "GitHub doesn't have commit $commit. Push it first."
  comment <"$1"
}

# carry merges the verified commit into the base that the head has now, and compares the result with the head.
# So a merge of the base branch or a rebase keeps the verdict, and so does a later change to docs, specs or
# tests. A path that can also hold product code, such as test/ or ab_test.py, counts as code.
carry() {
  local head base last from before
  head=$(gh api "$repo/pulls/$pr" --jq '"\(.base.ref) \(.head.sha)"') || die "Can't read the pull request."
  base=${head% *} head=${head##* }
  last=$(last) || exit 1
  [ -n "$last" ] || die "The verifier hasn't checked this pull request into $base. Run it."
  [ "${last#* }" = works ] || die "The verifier's last verdict, on ${last:0:7}, isn't that the change works. Run it again after the fix."
  last=${last%% *}
  [ "$last" != "$head" ] || return 0

  cd "$(git rev-parse --show-toplevel)" || die "Run this in a checkout of the repository."
  git fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" "refs/pull/$pr/head" ||
    die "Can't fetch the pull request from origin."
  git cat-file -e "$last^{commit}" 2>/dev/null || git fetch -q origin "$last" || die "Can't fetch $last. Run the verifier again."
  from=$(git merge-base "origin/$base" "$head") || die "The pull request shares no commit with $base."
  before=$(git merge-tree --write-tree "$from" "$last") || die "Can't merge ${last:0:7} into $base. Run the verifier again."
  git diff-tree -r --quiet --ignore-submodules=none "$before" "$head" -- . \
    ':(exclude)README.md' ':(exclude)CHANGELOG.md' ':(exclude,glob)docs/**/*.md' ':(exclude)openspec' \
    ':(exclude,glob)**/*.test.[jt]s' ':(exclude,glob)**/*.test.[jt]sx' ':(exclude,glob)**/*.spec.[jt]s' \
    ':(exclude,glob)**/*.spec.[jt]sx' ':(exclude,glob)**/*_test.go' ':(exclude,glob)**/__tests__/**' ||
    die "The code changed since ${last:0:7}, the last commit that the verifier said works. Run the verifier again."
  printf "**Verdict:** works. Carried over from %s: the pull request's own code is the same.\n**Commit:** %s" "$last" "$head" | comment
}

case $1 in
  post) [ -r "${3:-}" ] || die "Can't read the report: ${3:-no file given}." ; post "$3" ;;
  carry) carry ;;
  last) repo=repos/${3:?name the repository as OWNER/REPO} ; last ;;
esac
