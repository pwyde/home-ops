#!/usr/bin/env bash
# Forwards a push to the webhook of Doco-CD. The payload holds only the fields that Doco-CD reads,
# and its signature uses the secret that Doco-CD shares with this relay instead of the secret of
# GitHub, so that GitHub cannot reach Doco-CD directly. The payload names no commit, so Doco-CD
# deploys the current head of the branch, and a repeated request cannot deploy an older commit.
set -euo pipefail

ref="${1:?ref missing}"
repository="${2:?repository missing}"
pusher="${3:-unknown}"

payload="$(
  jq --compact-output --null-input \
    --arg ref "${ref}" \
    --arg repository "${repository}" \
    --arg pusher "${pusher}" \
    '{
      ref: $ref,
      repository: {
        name: ($repository | split("/")[1]),
        full_name: $repository,
        clone_url: "https://github.com/\($repository).git",
        html_url: "https://github.com/\($repository)"
      },
      pusher: {name: $pusher}
    }'
)"

# Python reads the secret from the environment, which keeps it off the command line.
signature="$(
  PAYLOAD="${payload}" python3 -c '
import hashlib, hmac, os
key = os.environ["DOCOCD_WEBHOOK_SECRET"].encode()
print(hmac.new(key, os.environ["PAYLOAD"].encode(), hashlib.sha256).hexdigest())
'
)"

curl --fail-with-body --silent --show-error --max-time 30 \
  --header "Content-Type: application/json" \
  --header "X-GitHub-Event: push" \
  --header "X-Hub-Signature-256: sha256=${signature}" \
  --data-binary "${payload}" \
  "${DOCOCD_WEBHOOK_URL:?DOCOCD_WEBHOOK_URL missing}"
