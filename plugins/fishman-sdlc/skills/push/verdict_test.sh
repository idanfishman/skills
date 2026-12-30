#!/usr/bin/env bash
# Tests verdict.sh on a real repository, with a gh that answers from files. Exits non-zero on the first failure.
set -euo pipefail

script="$(cd "$(dirname "$0")" && pwd)/verdict.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/gh"

# A gh on PATH that stands in for the real one, for pull request 1 into main:
#   gh api .../pulls/1, .../issues/1/comments, .../commits/SHA/status: the answer from $GH, through --jq.
#   gh api .../commits/SHA: fails for a commit that isn't on origin.
#   gh api .../issues/1/comments -F body=@-: adds the comment. gh api .../statuses/SHA -f ...: sets the status.
cat >"$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
route=$2 jq="." body="" state="" description=""
shift 2
while [ $# -gt 0 ]; do
  case $1 in
    --jq) jq=$2 && shift ;;
    -F) body=$(cat) && shift ;;
    -f) case $2 in state=*) state=${2#state=} ;; description=*) description=${2#description=} ;; esac && shift ;;
  esac
  shift
done
case $route in
  */pulls/1) head=$(git -C "$ORIGIN" rev-parse refs/pull/1/head) && jq -nr --arg h "$head" "{base: {ref: \"main\"}, head: {sha: \$h}} | $jq" ;;
  */comments*)
    [ -z "$body" ] || { jq -c --arg b "$body" '. + [{body: $b}]' "$GH/comments" >"$GH/new" && mv "$GH/new" "$GH/comments"; }
    if [ -n "$body" ]; then echo '{"html_url": "https://github.com/o/r/pull/1#c"}' | jq -r "$jq"; else jq -r "$jq" "$GH/comments"; fi
    ;;
  */status*/*) sha=${route##*/} && echo "$state verifier" >"$GH/$sha" && echo "$description" >"$GH/$sha.description" ;;
  */status*)
    sha=${route#*/commits/} && sha=${sha%%/*}
    read -r state context < <(cat "$GH/$sha" 2>/dev/null || echo "success ci")
    jq -nr --arg s "$state" --arg c "$context" "{statuses: [{state: \$s, context: \$c}]} | $jq"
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
state() { cat "$GH/$(git rev-parse HEAD)" 2>/dev/null || echo none; }
# ok WANTED-STATUS ARGS...: the script succeeds, and the head commit has this status. no ARGS...: it fails and sets none.
ok() {
  want="$1 verifier" && shift
  out=$(bash "$script" "$@" 2>&1) || { echo "FAILED: verdict.sh $*: $out" >&2 && exit 1; }
  [ "$(state)" = "$want" ] || { echo "FAILED: wanted $want, got $(state): verdict.sh $*" >&2 && exit 1; }
}
no() {
  before=$(state)
  if bash "$script" "$@" >/dev/null 2>&1; then echo "FAILED: wanted an error: verdict.sh $*" >&2 && exit 1; fi
  [ "$(state)" = "$before" ] || { echo "FAILED: set a status: verdict.sh $*" >&2 && exit 1; }
}
start() {
  echo '[]' >"$GH/comments"
  git checkout -qB feat origin/main
}

put src/a.ts 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\nten\n'
git push -q origin HEAD:main && git fetch -q

# post: the status comes from the report's own verdict, on the commit that the report names.
start && put src/b.ts 'b\n' && push
report 'works. Both scenarios pass.' && ok success post 1 "$tmp/report"
grep -q 'works. Both scenarios pass.' "$GH/$(git rev-parse HEAD).description"
jq -e '.[0].body | contains("**Scenarios:**") and endswith("<!-- fishman-sdlc:verify -->")' "$GH/comments" >/dev/null
report "doesn't work. The second scenario fails." && ok failure post 1 "$tmp/report"
report "doesn’t work. The second scenario fails." && ok failure post 1 "$tmp/report"
report "couldn't verify. Nothing here can run it." && ok error post 1 "$tmp/report"
report 'works, except the second scenario.' && no post 1 "$tmp/report"
report 'works' && no post 1 "$tmp/report"
printf '**Verdict:** works. No commit.\n' >"$tmp/report" && no post 1 "$tmp/report"
no post 1 "$tmp/missing"
put src/b.ts 'not pushed\n' && report 'works. Yes.' && no post 1 "$tmp/report"

# carry: nothing to verify, or no verdict to carry.
start && put docs/a.md 'a\n' && put README.md 'a\n' && put src/a.test.ts 'a\n' && push && ok success carry 1
start && put src/skill/SKILL.md 'a\n' && push && no carry 1
start && put src/b.ts 'b\n' && push && no carry 1
report "doesn't work. It fails." && ok failure post 1 "$tmp/report"
put docs/a.md 'a\n' && push && no carry 1

# carry: docs, specs and tests may change after the verdict, and the code may not, not even its indentation.
start && put src/b.ts 'b\n' && put run.py 'if a:\n  b\n  c\n' && push
report 'works. Yes.' && ok success post 1 "$tmp/report"
put docs/a.md 'a\n' && put openspec/specs/a/spec.md 'a\n' && put src/__tests__/b.ts 'a\n' && push && ok success carry 1
put run.py 'if a:\n  b\nc\n' && push && no carry 1
(cd src && no carry 1)
report 'works. Yes.' && ok success post 1 "$tmp/report"
put docs/a.md 'b\n' && push && ok success carry 1
put run.py 'if a:\n  b\n  c\n' && push && no carry 1

# carry: a merge of the base branch and a rebase keep the verdict, unless the pull request's own code changed.
start && put src/a.ts 'one\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\nTEN\n' && put logo.png '\0000\0001' && push
report 'works. Yes.' && ok success post 1 "$tmp/report"
git checkout -q main && put src/a.ts 'zero\none\ntwo\nthree\nfour\nfive\nsix\nseven\neight\nnine\nten\n' && git push -q origin main
git checkout -q feat && git merge -q --no-edit main && push && ok success carry 1
git reset -q --hard HEAD~1 && git rebase -q main && push && ok success carry 1
put logo.png '\0000\0002' && push && no carry 1

no carry
no carry one
no approve 1

echo "verdict: all cases pass"
