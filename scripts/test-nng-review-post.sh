#!/usr/bin/env bash
# Offline TAP tests for scripts/nng-review-post.sh. `gh` is a PATH stub that
# plays the GitHub API from fixtures and logs every call and request body;
# nothing reaches GitHub. Needs bash and jq. Run: bash scripts/test-nng-review-post.sh
# shellcheck disable=SC2319 # r=$? deliberately reads the [[ ]] test just above it
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/scripts/nng-review-post.sh"
HEAD_SHA=0123456789abcdef0123456789abcdef01234567
OTHER_SHA=fedcba9876543210fedcba9876543210fedcba98
TOKEN=ghs_TestAppToken0123456789abcdefABCDEF
TRIGGER_ID=900
TRIGGER_AT=2026-12-14T10:00:00Z

work=""
fails=0
n=0
rc=0
r=0
cleanup() { [[ -z $work ]] || rm -rf "$work"; }
trap cleanup EXIT

report() {
  n=$((n + 1))
  if [[ $2 -eq 0 ]]; then
    echo "ok $n - $1"
  else
    echo "not ok $n - $1"
    [[ -z ${3:-} ]] || printf '  # %s\n' "$3" | head -n 12
    fails=$((fails + 1))
  fi
}

work=$(mktemp -d "${TMPDIR:-/tmp}/test-nng-review-post.XXXXXX")
mkdir -p "$work/bin"

# gh api [-X M] [--paginate] [--input -] PATH: logs "METHOD PATH" to
# calls.log and stdin bodies to body-<n>.json; serves fixtures from $STUB_DIR.
cat >"$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
log=${STUB_LOG:?}
[[ $1 == api ]] || exit 2
shift
method=GET path="" input=0
while [[ $# -gt 0 ]]; do
  case $1 in
    -X) method=$2; shift ;;
    --paginate) ;;
    --input) [[ $2 == - ]] && input=1; shift ;;
    *) path=$1 ;;
  esac
  shift
done
printf '%s %s\n' "$method" "$path" >>"$log/calls.log"
k=$(wc -l <"$log/calls.log" | tr -d ' ')
[[ $input -eq 0 ]] || cat >"$log/body-$k.json"
printf '%s\n' "${GH_TOKEN:-}" >>"$log/tokens.log"
fail() { printf '{"message":"%s"}' "$1"; printf 'gh: %s (HTTP %s)\n' "$1" "$2" >&2; exit 1; }
case "$method $path" in
  "GET repos/nigelng/demo/issues/7/comments?per_page=100")
    cat "${STUB_DIR:?}"/page-*.json 2>/dev/null ;;
  "GET repos/nigelng/demo/pulls/7")
    [[ ${STUB_PR_FAIL:-} != 1 ]] || fail "Not Found" 404
    jq -n --arg s "${STUB_STATE:-open}" --argjson m "${STUB_MERGED:-false}" --arg h "${STUB_HEAD:?}" \
      '{state: $s, merged: $m, head: {sha: $h}}' ;;
  "POST repos/nigelng/demo/pulls/7/reviews")
    [[ ${STUB_REVIEW_FAIL:-} != 1 ]] || fail "Validation Failed" 422
    echo '{"id":1,"html_url":"https://github.com/nigelng/demo/pull/7#pullrequestreview-1"}' ;;
  "DELETE repos/nigelng/demo/issues/comments/"*)
    [[ ${STUB_DELETE_FAIL:-} != 1 ]] || fail "Resource not accessible by integration" 403 ;;
  "POST repos/nigelng/demo/issues/comments/"*/reactions) echo '{"content":"+1"}' ;;
  "POST repos/nigelng/demo/issues/7/comments") echo '{"id":1000}' ;;
  *) fail "Not Found" 404 ;;
esac
EOF
chmod +x "$work/bin/gh"

# event LOGIN ASSOCIATION BODY [is_pr]: writes an issue_comment payload.
event() {
  local pr='{"url":"x"}'
  [[ ${4:-1} == 1 ]] || pr=null
  jq -n --arg login "$1" --arg assoc "$2" --arg body "$3" --argjson pr "$pr" \
    --argjson id "$TRIGGER_ID" --arg at "$TRIGGER_AT" '{
      action: "created",
      issue: {number: 7, pull_request: $pr},
      comment: {id: $id, created_at: $at, body: $body,
                user: {login: $login}, author_association: $assoc},
      repository: {full_name: "nigelng/demo", name: "demo"}
    }' >"$work/event.json"
}

# comment ID LOGIN ASSOC UPDATED_AT BODY: one issue comment as JSON.
comment() {
  jq -cn --argjson id "$1" --arg login "$2" --arg assoc "$3" --arg at "$4" --arg body "$5" \
    '{id: $id, user: {login: $login}, author_association: $assoc,
      created_at: $at, updated_at: $at, body: $body}'
}
marker() { printf '<!-- nng-review:v1 event=%s commit=%s -->' "$1" "$2"; }

# page N JSON...: writes one page of comments.
page() {
  local f="$STUB_DIR/page-$1.json"
  shift
  printf '%s\n' "$@" | jq -s . >"$f"
}

new_case() {
  LOG="$work/logs-$1"
  STUB_DIR="$work/stub-$1"
  rm -rf "$LOG" "$STUB_DIR"
  mkdir -p "$LOG" "$STUB_DIR"
  : >"$LOG/calls.log"
  : >"$LOG/tokens.log"
  : >"$LOG/output"
}

# run CMD [args]: runs the script with the stubs. Sets rc; out/err in $LOG.
run() {
  rc=0
  env PATH="$work/bin:$PATH" STUB_LOG="$LOG" STUB_DIR="$STUB_DIR" \
    STUB_HEAD="${STUB_HEAD:-$HEAD_SHA}" GH_TOKEN="${RUN_TOKEN-$TOKEN}" \
    GITHUB_EVENT_PATH="$work/event.json" GITHUB_EVENT_NAME=issue_comment \
    GITHUB_OUTPUT="$LOG/output" RUNNER_TEMP="$work" \
    NNG_REVIEW_ALLOWED_USERS="${ALLOWED-nigelng}" \
    bash "$SCRIPT" "$@" >"$LOG/out" 2>"$LOG/err" || rc=$?
}

calls() { tr '\n' '|' <"$LOG/calls.log"; }
has_call() { grep -qxF "$1" "$LOG/calls.log"; }
posted() { has_call "POST repos/nigelng/demo/pulls/7/reviews"; }
replied() { has_call "POST repos/nigelng/demo/issues/7/comments"; }
# reply_says TEXT: the PR reply comment contains TEXT.
reply_says() {
  local k
  k=$(grep -nxF "POST repos/nigelng/demo/issues/7/comments" "$LOG/calls.log" | head -n 1 | cut -d: -f1)
  [[ -n $k ]] && jq -e --arg t "$1" '.body | startswith("nng-review: ") and contains($t)' "$LOG/body-$k.json" >/dev/null
}

set +e

GOOD=$(printf '%s\n\nLooks good.\n\n- one nit in flake.nix' "$(marker APPROVE "$HEAD_SHA")")

# --- gate ---------------------------------------------------------------------
new_case gate-ok
event nigelng OWNER '/post-review'
run gate
[[ $rc -eq 0 ]] && grep -qx 'allowed=true' "$LOG/output" && [[ ! -s $LOG/calls.log ]]
r=$?
report "gate: /post-review from nigelng (OWNER) is allowed, with no API call" "$r" "rc=$rc $(cat "$LOG/err")"

new_case gate-trim
event NigelNG OWNER $' \n/post-review \r\n'
run gate
grep -qx 'allowed=true' "$LOG/output"
r=$?
report "gate: login is case-insensitive and the body is trimmed" "$r" "$(cat "$LOG/err")"

for body in '/post-review please' '/post-reviews' 'please /post-review' 'LGTM'; do
  new_case gate-body
  event nigelng OWNER "$body"
  run gate
  [[ $rc -eq 0 ]] && grep -qx 'allowed=false' "$LOG/output"
  r=$?
  report "gate: body \"$body\" is not a trigger" "$r"
done

new_case gate-outsider
event someone CONTRIBUTOR '/post-review'
run gate
[[ $rc -eq 0 ]] && grep -qx 'allowed=false' "$LOG/output" && grep -q 'someone is not in NNG_REVIEW_ALLOWED_USERS' "$LOG/err" \
  && [[ ! -s $LOG/calls.log ]]
r=$?
report "gate: a commenter not in the allow-list is refused without any API call or reply" "$r" "$(cat "$LOG/err")"

for assoc in NONE CONTRIBUTOR FIRST_TIME_CONTRIBUTOR; do
  new_case gate-assoc
  event nigelng "$assoc" '/post-review'
  run gate
  grep -qx 'allowed=false' "$LOG/output" && grep -q 'not an owner, member or collaborator' "$LOG/err"
  r=$?
  report "gate: an allowed login with association $assoc is refused" "$r"
done

new_case gate-issue
event nigelng OWNER '/post-review' 0
run gate
grep -qx 'allowed=false' "$LOG/output" && grep -q 'not a pull request' "$LOG/err"
r=$?
report "gate: a comment on an issue (not a PR) is ignored" "$r"

new_case gate-list
ALLOWED='alice, nigelng bob' event nigelng COLLABORATOR '/post-review'
ALLOWED='alice, nigelng bob' run gate
grep -qx 'allowed=true' "$LOG/output"
r=$?
report "gate: NNG_REVIEW_ALLOWED_USERS takes commas and spaces" "$r" "$(cat "$LOG/err")"

new_case gate-default
ALLOWED='' run gate
grep -qx 'allowed=true' "$LOG/output"
r=$?
report "gate: an empty NNG_REVIEW_ALLOWED_USERS means nigelng" "$r" "$(cat "$LOG/err")"

new_case gate-badlist
# shellcheck disable=SC2016 # a literal $( ) in a bad login
ALLOWED='nigelng,evil$(id)' run gate
[[ $rc -eq 1 ]] && grep -q 'not a GitHub login' "$LOG/err" && ! grep -q 'allowed=true' "$LOG/output"
r=$?
report "gate: a malformed allow-list entry fails closed" "$r" "rc=$rc $(cat "$LOG/err")"

new_case gate-big
event nigelng OWNER "$(printf '/post-review%0300d' 0)"
run gate
grep -qx 'allowed=false' "$LOG/output"
r=$?
report "gate: an oversized body is not a trigger" "$r"

# --- select (marker parse and draft choice) -------------------------------------
sel() {
  printf '%s\n' "$@" | jq -s . >"$work/sel.json"
  env PATH="$work/bin:$PATH" NNG_REVIEW_ALLOWED_USERS="${ALLOWED-nigelng}" \
    bash "$SCRIPT" select "$work/sel.json" "$TRIGGER_ID" "$TRIGGER_AT" 2>/dev/null
}
T0=2026-12-14T09:00:00Z

out=$(sel "$(comment 10 nigelng OWNER "$T0" "$GOOD")")
jq -e --arg h "$HEAD_SHA" '.id == 10 and .event == "APPROVE" and .commit == $h
  and .body == "Looks good.\n\n- one nit in flake.nix"' <<<"$out" >/dev/null
r=$?
report "select: a valid marker gives event, commit and the body without the marker" "$r" "$out"

out=$(sel "$(comment 10 nigelng OWNER "$T0" "$(marker COMMENT "$HEAD_SHA")"$'\r\nCRLF body')")
jq -e '.event == "COMMENT" and .body == "CRLF body"' <<<"$out" >/dev/null
r=$?
report "select: CRLF line endings are accepted" "$r" "$out"

for bad in \
  "<!-- nng-review:v1 event=MERGE commit=$HEAD_SHA -->" \
  "<!-- nng-review:v1 event=APPROVE commit=${HEAD_SHA:0:39} -->" \
  "<!-- nng-review:v1 event=APPROVE commit=$(printf '%s' "$HEAD_SHA" | tr 'a-f' 'A-F') -->" \
  "<!-- nng-review:v2 event=APPROVE commit=$HEAD_SHA -->" \
  " <!-- nng-review:v1 event=APPROVE commit=$HEAD_SHA -->" \
  "<!-- nng-review:v1 event=APPROVE commit=$HEAD_SHA --> trailing" \
  "<!-- nng-review:v1 commit=$HEAD_SHA event=APPROVE -->"; do
  out=$(sel "$(comment 10 nigelng OWNER "$T0" "$bad"$'\nbody')")
  [[ -z $out ]]
  r=$?
  report "select: invalid marker is ignored: ${bad:0:60}" "$r" "$out"
done

out=$(sel "$(comment 10 nigelng OWNER "$T0" $'intro line\n'"$(marker APPROVE "$HEAD_SHA")"$'\nbody')")
[[ -z $out ]]
r=$?
report "select: a marker that is not on the first line is ignored" "$r" "$out"

out=$(sel "$(comment 10 nigelng OWNER "$T0" "$GOOD")" \
  "$(comment 20 mallory NONE "$T0" "$(marker APPROVE "$HEAD_SHA")"$'\nplanted')" \
  "$(comment 21 mallory OWNER "$T0" "$(marker APPROVE "$HEAD_SHA")"$'\nplanted')")
jq -e '.id == 10' <<<"$out" >/dev/null
r=$?
report "select: a newer marker from a user not in the allow-list is ignored" "$r" "$out"

out=$(sel "$(comment 20 nigelng NONE "$T0" "$GOOD")")
[[ -z $out ]]
r=$?
report "select: a marker from an allowed login without owner/member/collaborator is ignored" "$r" "$out"

out=$(sel "$(comment 10 nigelng OWNER "$T0" "$(marker COMMENT "$OTHER_SHA")"$'\nold')" \
  "$(comment 30 nigelng OWNER "$T0" "$GOOD")" \
  "$(comment 20 nigelng OWNER "$T0" "$(marker REQUEST_CHANGES "$OTHER_SHA")"$'\nmiddle')")
jq -e '.id == 30 and .event == "APPROVE"' <<<"$out" >/dev/null
r=$?
report "select: the newest valid marker wins" "$r" "$out"

out=$(sel "$(comment 10 nigelng OWNER "$T0" "$GOOD")" \
  "$(comment 950 nigelng OWNER "$T0" "$(marker REQUEST_CHANGES "$HEAD_SHA")"$'\nwritten after the trigger')")
jq -e '.id == 10' <<<"$out" >/dev/null
r=$?
report "select: a draft posted after the trigger is ignored" "$r" "$out"

out=$(sel "$(comment 10 nigelng OWNER 2026-12-14T10:05:00Z "$GOOD")")
[[ -z $out ]]
r=$?
report "select: a draft edited after the trigger is ignored" "$r" "$out"

# --- post -------------------------------------------------------------------------
event nigelng OWNER '/post-review'

new_case happy
page 1 "$(comment 5 someone NONE "$T0" 'drive-by')" "$(comment 10 nigelng OWNER "$T0" "$GOOD")"
run post
want="GET repos/nigelng/demo/issues/7/comments?per_page=100|GET repos/nigelng/demo/pulls/7|POST repos/nigelng/demo/pulls/7/reviews|DELETE repos/nigelng/demo/issues/comments/10|POST repos/nigelng/demo/issues/comments/$TRIGGER_ID/reactions|"
[[ $rc -eq 0 && "$(calls)" == "$want" ]]
r=$?
report "post: reads, posts, deletes the draft and +1s the trigger, in that order" "$r" "rc=$rc $(calls) $(cat "$LOG/err")"

jq -e --arg h "$HEAD_SHA" '. == {body: "Looks good.\n\n- one nit in flake.nix", event: "APPROVE", commit_id: $h}' \
  "$LOG/body-3.json" >/dev/null
r=$?
report "post: the review has the marker's event and commit and the body without the marker" "$r" "$(cat "$LOG/body-3.json")"

jq -e '. == {content: "+1"}' "$LOG/body-5.json" >/dev/null
r=$?
report "post: the reaction is +1" "$r"

[[ "$(cat "$LOG/out")" == "https://github.com/nigelng/demo/pull/7#pullrequestreview-1" ]] && ! replied
r=$?
report "post: prints the review URL and posts no reply" "$r" "$(cat "$LOG/out")"

new_case pages
page 1 "$(comment 10 nigelng OWNER "$T0" "$(marker COMMENT "$HEAD_SHA")"$'\nfirst page')"
page 2 "$(comment 40 nigelng OWNER "$T0" "$GOOD")"
run post
[[ $rc -eq 0 ]] && jq -e '.event == "APPROVE"' "$LOG/body-3.json" >/dev/null && has_call "DELETE repos/nigelng/demo/issues/comments/40"
r=$?
report "post: drafts across pages are merged and the newest wins" "$r" "rc=$rc $(calls)"

new_case stale
STUB_HEAD=$OTHER_SHA
page 1 "$(comment 10 nigelng OWNER "$T0" "$GOOD")"
run post
unset STUB_HEAD
[[ $rc -eq 1 ]] && ! posted && reply_says "PR moved since the review" && reply_says "ask for a re-review" \
  && ! has_call "DELETE repos/nigelng/demo/issues/comments/10"
r=$?
report "post: a stale commit stops with a reply and posts nothing" "$r" "rc=$rc $(calls)"

for st in closed:false merged:true; do
  new_case "state-${st%%:*}"
  page 1 "$(comment 10 nigelng OWNER "$T0" "$GOOD")"
  STUB_STATE=closed STUB_MERGED=${st#*:} run post
  [[ $rc -eq 1 ]] && ! posted && reply_says "the PR is ${st%%:*}; not posting"
  r=$?
  report "post: a ${st%%:*} PR stops with a reply" "$r" "rc=$rc $(calls)"
done

new_case big
page 1 "$(comment 10 nigelng OWNER "$T0" "$(marker COMMENT "$HEAD_SHA")"$'\n'"$(head -c 65537 /dev/zero | tr '\0' 'a')")"
run post
[[ $rc -eq 1 ]] && ! posted && reply_says "65537 characters"
r=$?
report "post: a body over 65,536 characters stops with a reply" "$r" "rc=$rc $(calls) $(cat "$LOG/err")"

new_case max
page 1 "$(comment 10 nigelng OWNER "$T0" "$(marker COMMENT "$HEAD_SHA")"$'\n'"$(head -c 65536 /dev/zero | tr '\0' 'b')")"
run post
[[ $rc -eq 0 ]] && posted
r=$?
report "post: a body of exactly 65,536 characters is posted" "$r" "rc=$rc $(cat "$LOG/err")"

new_case empty
page 1 "$(comment 10 nigelng OWNER "$T0" "$(marker APPROVE "$HEAD_SHA")"$'\n \n\t\n')"
run post
[[ $rc -eq 1 ]] && ! posted && reply_says "no body after the marker"
r=$?
report "post: an empty body stops with a reply" "$r" "rc=$rc $(calls)"

new_case nodraft
page 1 "$(comment 10 mallory OWNER "$T0" "$GOOD")"
run post
[[ $rc -eq 1 ]] && ! posted && reply_says "no draft review found"
r=$?
report "post: no draft from an allowed user stops with a reply" "$r" "rc=$rc $(calls)"

new_case outsider
event someone NONE '/post-review'
page 1 "$(comment 10 nigelng OWNER "$T0" "$GOOD")"
run post
[[ $rc -eq 1 ]] && [[ ! -s $LOG/calls.log ]]
r=$?
report "post: a disallowed commenter is refused before any API call" "$r" "rc=$rc $(calls)"
event nigelng OWNER '/post-review'

new_case notoken
page 1 "$(comment 10 nigelng OWNER "$T0" "$GOOD")"
RUN_TOKEN='' run post
[[ $rc -eq 1 ]] && grep -q 'GH_TOKEN' "$LOG/err" && [[ ! -s $LOG/calls.log ]]
r=$?
report "post: no App token stops before any API call" "$r" "rc=$rc"

new_case refused
page 1 "$(comment 10 nigelng OWNER "$T0" "$GOOD")"
STUB_REVIEW_FAIL=1 run post
[[ $rc -eq 1 ]] && reply_says "GitHub refused the review (Validation Failed (HTTP 422))" \
  && ! has_call "DELETE repos/nigelng/demo/issues/comments/10"
r=$?
report "post: a refused review replies with GitHub's message and keeps the draft" "$r" "rc=$rc $(calls)"

new_case nodelete
page 1 "$(comment 10 nigelng OWNER "$T0" "$GOOD")"
STUB_DELETE_FAIL=1 run post
[[ $rc -eq 0 ]] && posted && grep -q 'draft comment was not deleted' "$LOG/err" \
  && has_call "POST repos/nigelng/demo/issues/comments/$TRIGGER_ID/reactions"
r=$?
report "post: a failed delete after posting warns and still reacts" "$r" "rc=$rc $(cat "$LOG/err")"

# --- secrets ----------------------------------------------------------------------
leak=0
for f in "$work"/logs-*/out "$work"/logs-*/err "$work"/logs-*/output "$work"/logs-*/body-*.json; do
  [[ -e $f ]] || continue
  if grep -qF -- "$TOKEN" "$f"; then
    leak=1
    echo "  # token in $f"
  fi
done
[[ $leak -eq 0 ]] && grep -qxF "$TOKEN" "$work/logs-happy/tokens.log"
r=$?
report "the App token reaches gh through GH_TOKEN and never appears in output or bodies" "$r"

# --- workflow wiring ----------------------------------------------------------------
wf="$ROOT/.github/workflows/nng-review-post.yml"
# shellcheck disable=SC2016 # literal ${{ }} in the workflow
grep -Eq 'uses: actions/create-github-app-token@[0-9a-f]{40}$' "$wf" \
  && ! grep -Eq 'actions/checkout' "$wf" \
  && [[ $(grep -c '^ *permissions: {}$' "$wf") -eq 2 ]] \
  && ! grep -v "^ *#" "$wf" | grep -F "\${{" | grep -vEq '^ +(if: )?[A-Za-z_-]*:? ?\$\{\{ [^}]+ \}\}$|^ +group: nng-review-\$\{\{ github\.event\.issue\.number \}\}$' \
  && grep -q 'permission-pull-requests: write' "$wf" && grep -q 'permission-contents: read' "$wf" \
  && grep -qF 'repositories: ${{ github.event.repository.name }}' "$wf"
r=$?
report "workflow: pinned token action, no checkout, no permissions, no \${{ }} in run lines, one-repo token" "$r"

echo "1..$n"
[[ $fails -eq 0 ]]
