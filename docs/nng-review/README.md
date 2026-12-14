# nng-review: post a drafted PR review as a GitHub App

`.github/workflows/nng-review-post.yml` is a reusable workflow. When an allowed user replies `/post-review` on a pull request, it reposts that user's drafted review comment as a review from a GitHub App (for nigelng repos: **nng-bot-review**), then deletes the draft. The point is a reviewer identity separate from the PR author, without needing the author's Mac (the Mac route is `nng-review` in the private dotnix-macos config).

Bot reviews are advisory. Nothing here assumes a bot approval gates a merge.

## Flow

1. A reviewer (for example Claude, under your account) posts a draft comment on the PR. Its first line is exactly:

   ```
   <!-- nng-review:v1 event=COMMENT|APPROVE|REQUEST_CHANGES commit=<40-hex head sha> -->
   ```

   The rest of the comment is the review body. The verdict comes only from this marker.

2. You read it and reply `/post-review` (the whole comment, nothing else).
3. The workflow checks, in order, and stops with a short reply comment if one fails:
   - you are in `NNG_REVIEW_ALLOWED_USERS` and an owner, member or collaborator (if not, it stops **without** replying or minting a token, so an outsider's comment never wakes the App);
   - the newest marker comment written by an allowed user _before_ your `/post-review` is the draft (planted markers from other users, and drafts posted or edited after your reply, are ignored);
   - the PR is open and its head is still the marker's commit ("PR moved since the review; ask for a re-review" otherwise);
   - the body after the marker is non-empty and at most 65,536 characters.
4. It mints a token for this one repo (`pull_requests: write`, `contents: read`), posts the review with the marker's event and commit, deletes the draft and adds a +1 reaction to your `/post-review`. The token is revoked when the job ends.

## Safety

- Runs on `issue_comment`, so the caller's default-branch copy runs. It never checks out or runs PR code.
- `GITHUB_TOKEN` gets `permissions: {}`. Every API call uses the App token.
- Event fields reach the script through the event payload file; no `${{ }}` is expanded inside shell. Request bodies go to `gh api` on stdin.
- The script (`scripts/nng-review-post.sh`) is fetched at the workflow's own commit (`job.workflow_sha`), so pinning the caller to a SHA pins the logic too.
- One App per trust boundary: never put the nng-bot-review key in a client org's secrets. Client orgs get their own App and their own secret.

## Why it lives here

A reusable workflow in a private repo can only be called by repos of the same owner, and not by public repos. dotnix-starter is public and holds no secrets, so every nigelng repo (public or private) can call one reviewed copy. Each caller passes its own key.

## Adding it to a repo

1. Install the App on the repo.
2. Repo settings (nigelng is a user account, so these are per repo):
   - secret `NNG_REVIEW_APP_KEY`: the App's private key (PEM);
   - variable `NNG_REVIEW_CLIENT_ID`: the App's Client ID;
   - variable `NNG_REVIEW_ALLOWED_USERS` (optional, default `nigelng`): comma-separated logins.
3. Copy [`example-caller.yml`](example-caller.yml) to `.github/workflows/nng-review.yml` on the default branch and pin `uses:` to the full commit SHA of the reviewed `nng-review-post.yml`.

## Tests

`bash scripts/test-nng-review-post.sh` (offline; `gh` is stubbed). CI (`flake.yml`, job `nng-review`) runs it plus `actionlint` on the workflow and the example caller. actionlint 1.7.12 does not know `job.workflow_repository` / `job.workflow_sha` yet, so CI ignores only those two property errors.
