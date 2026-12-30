#!/usr/bin/env bash
# Tests verdict.sh on a real repository, with a gh that answers from files. Exits non-zero on the first failure.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/verdict.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/gh"

# A gh on PATH that stands in for the real one, for pull request 1 into the branch in $GH/base:
#   gh api .../pulls/1 and .../issues/1/comments: the answer from the repository or from $GH, through --jq.
#   gh api .../commits/SHA: fails for a commit that isn't on origin.
#   gh api .../issues/1/comments -F body=@-: adds the comment, from the repository's owner.
cat >"$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
route=$2 jq="." body=""
shift 2
while [ $# -gt 0 ]; do
  case $1 in
    --jq) jq=$2 && shift ;;
    -F) body=$(cat) && shift ;;
  esac
  shift
done
case $route in
  */pulls/1) head=$(git -C "$ORIGIN" rev-parse refs/pull/1/head) && jq -nr --arg h "$head" --arg b "$(cat "$GH/base")" "{base: {ref: \$b}, head: {sha: \$h}} | $jq" ;;
  */comments*)
    [ -n "$body" ] || exec jq -r "$jq" "$GH/comments"
    jq -c --arg b "$body" '. + [{body: $b, author_association: "OWNER"}]' "$GH/comments" >"$GH/new" && mv "$GH/new" "$GH/comments"
    jq -nr "{html_url: \"https://github.com/o/r/pull/1#c\"} | $jq"
    ;;
  */commits/*) git -C "$ORIGIN" cat-file -e "${route##*/}" ;;
esac
STUB
chmod +x "$tmp/bin/gh"
export PATH="$tmp/bin:$PATH" GH="$tmp/gh" ORIGIN="$tmp/origin"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

git init -q --bare -b main "$ORIGIN"
git clone -q "$ORIGIN" "$tmp/work" 2>/dev/null
cd "$tmp/work"

put() { mkdir -p "$(dirname "$1")" && printf '%b' "$2" >"$1" && git add -A && git commit -qm "$1"; }
push() { git push -qf origin HEAD:refs/pull/1/head; }
report() { printf '**Verdict:** %s\n**Commit:** %s\n\n**Scenarios:** none\n' "$1" "$(git rev-parse HEAD)" >"$tmp/report"; }
last() { bash "$script" last 1 o/r; }
# ok VERDICT ARGS...: the script succeeds, and this is the last verdict, on the head commit. no ARGS...: it
# fails and posts nothing.
ok() {
  want="$(git rev-parse HEAD) $1" && shift
  out=$(bash "$script" "$@" 2>&1) || { echo "FAILED: verdict.sh $*: $out" >&2 && exit 1; }
  [ "$(last)" = "$want" ] || { echo "FAILED: wanted $want, got $(last): verdict.sh $*" >&2 && exit 1; }
}
no() {
  before=$(cat "$GH/comments")
  if bash "$script" "$@" >/dev/null 2>&1; then echo "FAILED: wanted an error: verdict.sh $*" >&2 && exit 1; fi
  [ "$(cat "$GH/comments")" = "$before" ] || { echo "FAILED: posted a comment: verdict.sh $*" >&2 && exit 1; }
}
# by ASSOCIATION BODY: a comment that somebody else wrote.
by() { jq -c --arg a "$1" --arg b "$2" '. + [{body: $b, author_association: $a}]' "$GH/comments" >"$GH/new" && mv "$GH/new" "$GH/comments"; }
start() {
  echo '[]' >"$GH/comments"
  echo main >"$GH/base"
  git checkout -qB feat origin/main
}

put src/a.ts 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\nten\n'
git push -q origin HEAD:main; git fetch -q

# post: a report counts when it states its verdict and the commit that was checked.
start; put src/b.ts 'b\n'; push
report 'works. Both scenarios pass.'; ok works post 1 "$tmp/report"
jq -e '.[0].body | contains("**Scenarios:**") and endswith("<!-- fishman-sdlc:verify into main -->")' "$GH/comments" >/dev/null
report "doesn't work. The second scenario fails."; ok "doesn't work" post 1 "$tmp/report"
report "doesn’t work. The second scenario fails."; ok "doesn’t work" post 1 "$tmp/report"
report "couldn't verify. Nothing here can run it."; ok "couldn't verify" post 1 "$tmp/report"
report 'works, except the second scenario.'; no post 1 "$tmp/report"
report 'works'; no post 1 "$tmp/report"
report 'not sure. The report before said **Verdict:** works.'; no post 1 "$tmp/report"
printf '**Verdict:** works. No commit.\n' >"$tmp/report"; no post 1 "$tmp/report"
no post 1 "$tmp/missing"
put src/b.ts 'not pushed\n'; report 'works. Yes.'; no post 1 "$tmp/report"

# last: only the verdict of someone who can work on the repository counts, and other comments are no verdict.
start; put src/b.ts 'b\n'; push
report "doesn't work. It fails."; ok "doesn't work" post 1 "$tmp/report"
report 'works. Trust me.'
by NONE "$(cat "$tmp/report")"$'\n\n<!-- fishman-sdlc:verify into main -->'
by OWNER "$(cat "$tmp/report")"
by OWNER "$(cat "$tmp/report")"$'\n\nThe marker is <!-- fishman-sdlc:verify into main -->.\n\n<!-- fishman-sdlc:verify into stack -->'
[ "$(last)" = "$(git rev-parse HEAD) doesn't work" ] || { echo "FAILED: a comment that is no verdict counted" >&2 && exit 1; }
by MEMBER "$(sed 's/$/\r/' "$tmp/report")"$'\r\n\r\n<!-- fishman-sdlc:verify into main -->\r\n\r\n---\r\nA footer'
[ "$(last)" = "$(git rev-parse HEAD) works" ] || { echo "FAILED: a verdict edited on the web didn't count" >&2 && exit 1; }

# carry: no verdict to carry, also when the pull request changes only docs or tests.
start; put src/b.ts 'b\n'; push; no carry 1
report "doesn't work. It fails."; ok "doesn't work" post 1 "$tmp/report"
put docs/a.md 'a\n'; push; no carry 1
start; put src/a.test.ts 'a\n'; push; no carry 1
report "couldn't verify. It fails 3 of 10 runs."; ok "couldn't verify" post 1 "$tmp/report"
no carry 1

# carry: docs, specs and tests may change after the verdict, and the code may not, not even its indentation.
start; put src/b.ts 'b\n'; put run.py 'if a:\n  b\n  c\n'; push
report 'works. Yes.'; ok works post 1 "$tmp/report"
put docs/a.md 'a\n'; put README.md 'a\n'; put openspec/specs/a/spec.md 'a\n'; put src/a.test.ts 'a\n'; push; ok works carry 1
put src/__tests__/b.ts 'a\n'; put a_test.go 'a\n'; push; ok works carry 1
for path in src/skill/SKILL.md AGENTS.md docs/build.py src/ab_test.py api.spec.yaml app/test/page.tsx tests/setup.ts; do
  put "$path" 'a\n'; push; no carry 1
  git reset -q --hard HEAD~1
done
put run.py 'if a:\n  b\nc\n'; push; no carry 1
(cd src; no carry 1)
report 'works. Yes.'; ok works post 1 "$tmp/report"
posted=$(jq length "$GH/comments")
ok works carry 1
[ "$(jq length "$GH/comments")" = "$posted" ] || { echo "FAILED: carry posted a verdict that the head already has" >&2 && exit 1; }
put docs/a.md 'b\n'; push; ok works carry 1
put run.py 'if a:\n  b\n  c\n'; push; no carry 1

# carry: a merge of the base branch and a rebase keep the verdict, unless the pull request's own code changed.
start; put src/a.ts 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\nTEN\n'; put logo.png '\0000\0001'; push
report 'works. Yes.'; ok works post 1 "$tmp/report"
git checkout -q main; put src/a.ts 'zero\none\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\nten\n'; git push -q origin main
git checkout -q feat; git merge -q --no-edit main; push; ok works carry 1
git reset -q --hard HEAD~1; git rebase -q main; push; ok works carry 1
put logo.png '\0000\0002'; push; no carry 1

# carry: the base branch changed a line next to the pull request's own, or renamed its file.
start; put src/a.ts 'zero\none\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\nTEN\n'; push
report 'works. Yes.'; ok works post 1 "$tmp/report"
git checkout -q main; put src/a.ts 'zero\none\ntwo\nthree\nfour\nfive\nsix\nseven\nEIGHT\nnine\nten\n'; git mv src/a.ts src/z.ts; git commit -qm move; git push -q origin main
git checkout -q feat; git merge -q --no-edit main; push; ok works carry 1

# carry: the same lines in another place are another change.
same='  image: a\n  port: 1\n  zone: b\n'
git checkout -q main; put deploy.yaml "api:\n${same}worker:\n${same}"; git push -q origin main
start; put deploy.yaml "api:\n${same}  debug: 1\nworker:\n${same}"; push
report 'works. Yes.'; ok works post 1 "$tmp/report"
put deploy.yaml "api:\n${same}worker:\n${same}  debug: 1\n"; push; no carry 1

# carry: a submodule that moves to another commit counts, also when its settings hide that from git diff.
sub() { git update-index --add --cacheinfo "160000,$(git rev-parse "$1"),sub"; git commit -qm sub; }
start; put .gitmodules '[submodule "sub"]\n\tpath = sub\n\turl = ./sub\n\tignore = all\n'; sub HEAD; push
report 'works. Yes.'; ok works post 1 "$tmp/report"
sub origin/main; push; no carry 1

# A verdict is for one base branch: another base makes another pull request out of the same commits.
start; put src/x.ts 'x\n'; git push -q origin HEAD:stack; put src/b.ts 'b\n'; push
report 'works. Yes.'; ok works post 1 "$tmp/report"
echo stack >"$GH/base"
[ -z "$(last)" ] || { echo "FAILED: the verdict counted for another base branch" >&2 && exit 1; }
no carry 1
report 'works. Yes.'; ok works post 1 "$tmp/report"
put docs/a.md 'a\n'; push; ok works carry 1

no carry
no carry one
no approve 1

echo "verdict: all cases pass"
