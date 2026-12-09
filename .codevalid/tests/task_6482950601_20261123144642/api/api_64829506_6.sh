#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
TMPD="$(mktemp -d)"
CK_A=""
USER_A_ID=$(( (SUFFIX / 1000) % 900000000 + 100000000 ))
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
cv_step Given "user A is signed in and owns an open todo" $LINENO
cv_prereq "sign in user A and create a todo" $LINENO
sign_in CK_A "$USER_A_ID" "usera-$SUFFIX"
create_todo "$CK_A" "Unsaved change $SUFFIX"

# When
cv_step When "user A sends a change the server refuses to save, then the list is refetched" $LINENO
cv_http PATCH "/api/todos/$TODO_ID" '{"completed":"yes"}' -H "Cookie: $CK_A"
PATCH_STATUS="$CV_HTTP_STATUS"
PATCH_BODY="$CV_HTTP_BODY"
cv_http GET /api/todos -H "Cookie: $CK_A"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "the server rejected the change and the refetched list shows the todo still open" $LINENO
case "$PATCH_STATUS" in 4??) ;; *) cv_fail "expected a 4xx rejection for invalid change got $PATCH_STATUS: $PATCH_BODY" $LINENO ;; esac
[ "$LIST_STATUS" = "200" ] || cv_fail "expected 200 from GET /api/todos got $LIST_STATUS" $LINENO
echo "$LIST_BODY" | jq -e --argjson id "$TODO_ID" 'map(select(.id == $id and .completed == 0)) | length == 1' >/dev/null \
  || cv_fail "expected todo $TODO_ID still completed=0 after rejected change got $LIST_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete the todo and clear the session" $LINENO
cv_http DELETE "/api/todos/$TODO_ID" -H "Cookie: $CK_A"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_A"

echo "CODEVALID_TEST_ASSERTION_OK:api_64829506_6"
