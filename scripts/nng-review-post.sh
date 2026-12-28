#!/usr/bin/env bash
# nng-review-post: repost a draft PR review comment as the nng-bot-review
# GitHub App. Run by .github/workflows/nng-review-post.yml when an allowed
# user replies "/post-review" on a pull request.
#
#   nng-review-post.sh gate            is this comment a trigger from an
#                                      allowed user? writes allowed=true|false
#                                      to $GITHUB_OUTPUT; never calls the API
#   nng-review-post.sh post            checks the draft and posts it (needs
#                                      GH_TOKEN: the App's one-repo token)
#   nng-review-post.sh select <file>   prints the draft that post would use,
#                                      from a JSON array of issue comments
#
# The draft is the newest PR comment whose first line is exactly
#   <!-- nng-review:v1 event=COMMENT|APPROVE|REQUEST_CHANGES commit=<40-hex> -->
# written by an allowed user before the trigger. The rest of the comment is
# the review body. The verdict comes only from the marker.
#
# Inputs come from the event payload file ($GITHUB_EVENT_PATH), never from
# workflow expressions, and NNG_REVIEW_ALLOWED_USERS (comma or space
# separated logins; default nigelng). Request bodies go to `gh api` on stdin.
# PR code is never checked out or run. Never print GH_TOKEN.
# Tests: scripts/test-nng-review-post.sh.
set -euo pipefail
set +x

MAX_BODY=65536
TRIGGER=/post-review
# jq (Oniguruma) form of the marker; the first line must match it exactly.
MARKER_RE='^<!-- nng-review:v1 event=(?<event>COMMENT|APPROVE|REQUEST_CHANGES) commit=(?<commit>[0-9a-f]{40}) -->$'
TRUSTED_ASSOC='["OWNER","MEMBER","COLLABORATOR"]'

log() { printf 'nng-review: %s\n' "$*" >&2; }
die() {
  log "$*"
  exit 1
}

# allowed_users: JSON array of lower-case logins. Fails closed on any entry
# that is not a valid GitHub login.
allowed_users() {
  local raw=${NNG_REVIEW_ALLOWED_USERS:-}
  [[ $raw == *[![:space:],]* ]] || raw=nigelng
  local -a out=()
  local u
  for u in ${raw//,/ }; do
    u=$(printf '%s' "$u" | LC_ALL=C tr '[:upper:]' '[:lower:]')
    [[ $u =~ ^[a-z0-9]([a-z0-9-]{0,37}[a-z0-9])?$ ]] \
      || die "NNG_REVIEW_ALLOWED_USERS has an entry that is not a GitHub login: \"$u\""
    out+=("$u")
  done
  printf '%s\n' "${out[@]}" | jq -R . | jq -sc .
}

event_file() {
  local f=${GITHUB_EVENT_PATH:-}
  [[ -n $f && -r $f ]] || die "no event payload (GITHUB_EVENT_PATH)"
  printf '%s' "$f"
}

# trigger_ok EVENT_FILE ALLOWED_JSON: prints "" when the comment is a trigger
# from an allowed, trusted user, else the reason it is not.
trigger_ok() {
  jq -r --argjson allowed "$2" --argjson assoc "$TRUSTED_ASSOC" --arg trigger "$TRIGGER" '
    (.comment.user.login // "" | ascii_downcase) as $login
    | (.comment.author_association // "") as $association
    | (.comment.body // "") as $raw
    | if .action != "created" then "not a new comment"
      elif (.issue.pull_request | type) != "object" then "not a pull request"
      elif (any($allowed[]; . == $login) | not) then "commenter \($login) is not in NNG_REVIEW_ALLOWED_USERS"
      elif (any($assoc[]; . == $association) | not) then "commenter \($login) is not an owner, member or collaborator"
      elif ($raw | length) > 200 then "not a \($trigger) comment"
      elif ($raw | gsub("\\A\\s+|\\s+\\z"; "")) != $trigger then "not a \($trigger) comment"
      else "" end' "$1"
}

cmd_gate() {
  local ev allowed reason
  ev=$(event_file)
  allowed=$(allowed_users)
  [[ ${GITHUB_EVENT_NAME:-issue_comment} == issue_comment ]] || {
    reason="not an issue_comment event"
  }
  [[ -n ${reason:-} ]] || reason=$(trigger_ok "$ev" "$allowed")
  if [[ -z $reason ]]; then
    log "trigger accepted"
    printf 'allowed=true\n' >>"${GITHUB_OUTPUT:-/dev/null}"
  else
    # No reply here: an outsider's comment must not mint a bot token.
    log "ignored: $reason"
    printf 'allowed=false\n' >>"${GITHUB_OUTPUT:-/dev/null}"
  fi
}

# select_draft COMMENTS_FILE ALLOWED_JSON TRIGGER_ID TRIGGER_AT: prints the
# chosen draft as {id, login, event, commit, body}, or nothing.
select_draft() {
  jq -c --argjson allowed "$2" --argjson assoc "$TRUSTED_ASSOC" \
    --argjson trig_id "$3" --arg trig_at "$4" --arg re "$MARKER_RE" '
    [ .[] | select(type == "object") | . as $c
      | ($c.user.login // "" | ascii_downcase) as $login
      | select(any($allowed[]; . == $login))
      | select(any($assoc[]; . == ($c.author_association // "")))
      | select(($c.id | type) == "number" and $c.id < $trig_id)
      | select(($c.updated_at // $c.created_at // "~") <= $trig_at)
      | ($c.body // "" | gsub("\r\n"; "\n") | split("\n")) as $lines
      | [$lines[0] | capture($re)] as $m
      | select($m | length == 1)
      | { id: $c.id, login: $login, event: $m[0].event, commit: $m[0].commit,
          body: ($lines[1:] | join("\n") | sub("\\A\\s+"; "")) }
    ] | sort_by(.id) | last // empty' "$1"
}

cmd_select() {
  [[ $# -ge 1 ]] || die "select takes a comments JSON file"
  select_draft "$1" "$(allowed_users)" "${2:-9007199254740991}" "${3:-9999}"
}

REPO=""
PR=""
WORK=""

cleanup() { [[ -z $WORK ]] || rm -rf "$WORK"; }

# reply TEXT: a short comment on the PR, then stop. Fixed wording only.
reply_stop() {
  log "stopped: $1"
  jq -n --arg body "nng-review: $1" '{body: $body}' \
    | gh api -X POST "repos/$REPO/issues/$PR/comments" --input - >/dev/null \
    || log "warning: could not post the reply comment"
  exit 1
}

# gh_err FILE: the last line gh printed on stderr (GitHub's message and HTTP
# status), without the "gh: " prefix.
gh_err() { tail -n 1 "$1" 2>/dev/null | sed 's/^gh: //' | tr -d '\r' | cut -c1-200; }

cmd_post() {
  local ev allowed reason
  ev=$(event_file)
  allowed=$(allowed_users)
  # Same check as the gate step, so post never runs for an outsider.
  reason=$(trigger_ok "$ev" "$allowed")
  [[ -z $reason ]] || die "refused: $reason"
  [[ -n ${GH_TOKEN:-} ]] || die "GH_TOKEN (the App token) is not set"

  REPO=$(jq -r '.repository.full_name // ""' "$ev")
  PR=$(jq -r '.issue.number // ""' "$ev")
  local trig_id trig_at
  trig_id=$(jq -r '.comment.id // ""' "$ev")
  trig_at=$(jq -r '.comment.created_at // ""' "$ev")
  [[ $REPO =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] || die "bad repository in the event"
  [[ $PR =~ ^[1-9][0-9]{0,9}$ ]] || die "bad PR number in the event"
  [[ $trig_id =~ ^[1-9][0-9]{0,18}$ ]] || die "bad comment id in the event"
  [[ $trig_at =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T ]] || die "bad comment time in the event"

  WORK=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/nng-review.XXXXXX")
  trap cleanup EXIT

  # 2. The draft: newest marker comment by an allowed user, before the trigger.
  if ! gh api --paginate "repos/$REPO/issues/$PR/comments?per_page=100" \
    >"$WORK/pages.json" 2>"$WORK/err"; then
    reply_stop "could not read the PR comments ($(gh_err "$WORK/err"))."
  fi
  jq -s 'add // []' "$WORK/pages.json" >"$WORK/comments.json"
  local draft
  draft=$(select_draft "$WORK/comments.json" "$allowed" "$trig_id" "$trig_at")
  [[ -n $draft ]] \
    || reply_stop "no draft review found (a comment from an allowed user whose first line is the nng-review:v1 marker)."
  local draft_id event commit
  draft_id=$(jq -r .id <<<"$draft")
  event=$(jq -r .event <<<"$draft")
  commit=$(jq -r .commit <<<"$draft")

  # 3. The PR is open and has not moved since the review.
  if ! gh api "repos/$REPO/pulls/$PR" >"$WORK/pr.json" 2>"$WORK/err"; then
    reply_stop "could not read the PR ($(gh_err "$WORK/err"))."
  fi
  local state merged head
  state=$(jq -r '.state // ""' "$WORK/pr.json")
  merged=$(jq -r '.merged // false' "$WORK/pr.json")
  head=$(jq -r '.head.sha // ""' "$WORK/pr.json")
  [[ $merged != true ]] || reply_stop "the PR is merged; not posting."
  [[ $state == open ]] || reply_stop "the PR is $state; not posting."
  [[ $head =~ ^[0-9a-f]{40}$ ]] || reply_stop "GitHub returned no head commit for the PR."
  [[ $head == "$commit" ]] \
    || reply_stop "PR moved since the review (review is for ${commit:0:12}, head is ${head:0:12}); ask for a re-review."

  # 4. Body is non-empty and within GitHub's limit.
  local len
  len=$(jq -r '.body | length' <<<"$draft")
  jq -e '.body | test("\\S")' <<<"$draft" >/dev/null \
    || reply_stop "the draft review has no body after the marker."
  [[ $len -le $MAX_BODY ]] \
    || reply_stop "the draft review is $len characters; GitHub's limit is $MAX_BODY."

  # Post the review as the App.
  log "posting $event on $REPO#$PR at ${commit:0:12} from comment $draft_id"
  if ! jq '{body: .body, event: .event, commit_id: .commit}' <<<"$draft" \
    | gh api -X POST "repos/$REPO/pulls/$PR/reviews" --input - >"$WORK/review.json" 2>"$WORK/err"; then
    reply_stop "GitHub refused the review ($(gh_err "$WORK/err"))."
  fi
  local url
  url=$(jq -r '.html_url // ""' "$WORK/review.json")

  # Remove the draft, then +1 the trigger. A failure here leaves the review up.
  gh api -X DELETE "repos/$REPO/issues/comments/$draft_id" >/dev/null 2>"$WORK/err" \
    || log "warning: review posted but the draft comment was not deleted ($(gh_err "$WORK/err"))"
  jq -n '{content: "+1"}' \
    | gh api -X POST "repos/$REPO/issues/comments/$trig_id/reactions" --input - >/dev/null 2>"$WORK/err" \
    || log "warning: review posted but the +1 reaction failed ($(gh_err "$WORK/err"))"

  printf '%s\n' "${url:-posted}"
  if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
    printf 'Posted %s review on %s#%s: %s\n' "$event" "$REPO" "$PR" "${url:-posted}" >>"$GITHUB_STEP_SUMMARY"
  fi
}

main() {
  [[ $# -gt 0 ]] || die "usage: nng-review-post.sh gate|post|select <comments.json>"
  local cmd=$1
  shift
  case $cmd in
    gate) cmd_gate ;;
    post) cmd_post ;;
    select) cmd_select "$@" ;;
    *) die "unknown command: $cmd" ;;
  esac
}

main "$@"
