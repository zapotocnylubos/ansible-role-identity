#!/bin/bash
# Signs in to a Dex with passwords at $1 as a browser and an app would, then refreshes the token, as an app does when
# its token expires. Prints the refresh's status and the keys' status after it.
set -uo pipefail
D=$1 R=http://127.0.0.1/callback S=refresh-test-secret
jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
open() { curl -s -m 10 -c "$jar" -b "$jar" -o /dev/null -w '%{redirect_url}' "$@"; }
loc=$(open "$D/auth?client_id=app&response_type=code&scope=openid+email+offline_access&state=state123&redirect_uri=$R")
while [[ $loc == "$D"* ]]; do form=$loc; loc=$(open "$loc"); done
loc=$(open --data login=ada@example.com --data password=password "$form")
while [[ $loc == "$D"* ]]; do loc=$(open "$loc"); done
code=$(sed -n 's/.*[?&]code=\([^&]*\).*/\1/p' <<<"$loc")
refresh=$(curl -s -m 10 -u "app:$S" --data grant_type=authorization_code --data "code=$code" --data-urlencode "redirect_uri=$R" \
  "$D/token" | python3 -c 'import json, sys; print(json.load(sys.stdin)["refresh_token"])')
curl -s -m 10 -o /dev/null -w '%{http_code}\n' -u "app:$S" --data grant_type=refresh_token \
  --data-urlencode "refresh_token=$refresh" "$D/token"
curl -s -m 10 -o /dev/null -w '%{http_code}\n' "$D/keys"
