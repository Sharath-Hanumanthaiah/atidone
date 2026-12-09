#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
TMPD="$(mktemp -d)"
CK_A=""
CK_B=""
USER_A_ID=$(( (SUFFIX / 1000) % 900000000 + 100000000 ))
USER_B_ID=$(( USER_A_ID + 1 ))
trap 'rm -rf "$TMPD"' EXIT

sign_in() {
  cv_http POST /api/__codevalid__/test-session "{\"user\":{\"id\":$2,\"login\":\"$3\"}}"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected 200 from test-session for user $2 got $CV_HTTP_STATUS" $LINENO
  echo "$CV_HTTP_BODY" | jq -e '.loggedIn == true' >/dev/null || cv_fail "expected loggedIn=true for user $2 got $CV_HTTP_BODY" $LINENO
  # the session cookie is Secure, so curl's jar will not replay it over http: send it as a header
  local ck
  ck=$(grep -i "^set-cookie: nuxt-session=" "$CV_HTTP_HEADERS_FILE" | head -1 | sed -E "s/^[^:]*: *([^;]*);.*/\1/" | tr -d "\r")
  [ -n "$ck" ] || cv_fail "expected nuxt-session cookie from test-session for user $2" $LINENO
  printf -v "$1" "%s" "$ck"
}
create_todo() {
  cv_http POST /api/todos "$(jq -nc --arg t "$2" '{title:$t}')" -H "Cookie: $1"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected 200 creating todo got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  TODO_ID=$(echo "$CV_HTTP_BODY" | jq -r '.id // empty')
  [ -n "$TODO_ID" ] || cv_fail "expected created todo id got $CV_HTTP_BODY" $LINENO
}

# Given
cv_step Given "user A owns a todo; user B is signed in separately" $LINENO
cv_prereq "sign in A and B, A creates a todo" $LINENO
sign_in CK_A "$USER_A_ID" "usera-$SUFFIX"
sign_in CK_B "$USER_B_ID" "userb-$SUFFIX"
A_TITLE="A private $SUFFIX"
create_todo "$CK_A" "$A_TITLE"
A_TODO="$TODO_ID"

# When
cv_step When "user B fetches the todo list" $LINENO
cv_http GET /api/todos -H "Cookie: $CK_B"
B_STATUS="$CV_HTTP_STATUS"
B_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "none of user A's todos are returned to user B" $LINENO
if printf '%s' "$B_BODY" | grep -qF "$A_TITLE"; then
  cv_fail "expected A's todo title not in B's response, but it was exposed: $B_BODY" $LINENO
fi
[ "$B_STATUS" = "200" ] || cv_fail "expected B's own list to load (200) got $B_STATUS" $LINENO
echo "$B_BODY" | jq -e --argjson id "$A_TODO" --argjson ua "$USER_A_ID" \
  'any(.[]; .id == $id or .userId == $ua) | not' >/dev/null \
  || cv_fail "expected no user A todos for user B, but list exposed: $B_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete A's todo and clear sessions" $LINENO
cv_http DELETE "/api/todos/$A_TODO" -H "Cookie: $CK_A"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_A"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_B"

echo "CODEVALID_TEST_ASSERTION_OK:api_64829506_8"
