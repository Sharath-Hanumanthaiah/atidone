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

# Given
cv_step Given "user A is signed in" $LINENO
cv_prereq "sign in user A ($USER_A_ID)" $LINENO
sign_in CK_A "$USER_A_ID" "usera-$SUFFIX"
TITLE="Buy milk $SUFFIX"

# When
cv_step When "user A creates a todo" $LINENO
cv_http POST /api/todos "$(jq -nc --arg t "$TITLE" '{title:$t}')" -H "Cookie: $CK_A"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "the todo is returned and appears in user A's list fetched from the server" $LINENO
[ "$CREATE_STATUS" = "200" ] || cv_fail "expected 200 from POST /api/todos got $CREATE_STATUS: $CREATE_BODY" $LINENO
TODO_ID=$(echo "$CREATE_BODY" | jq -r '.id // empty')
[ -n "$TODO_ID" ] || cv_fail "expected created todo to have an id got $CREATE_BODY" $LINENO
echo "$CREATE_BODY" | jq -e --arg t "$TITLE" --argjson u "$USER_A_ID" '.title == $t and .userId == $u and .completed == 0' >/dev/null \
  || cv_fail "expected created todo title=$TITLE userId=$USER_A_ID completed=0 got $CREATE_BODY" $LINENO
cv_http GET /api/todos "" 200 -H "Cookie: $CK_A"
echo "$CV_HTTP_BODY" | jq -e --argjson id "$TODO_ID" --arg t "$TITLE" 'map(select(.id == $id and .title == $t)) | length == 1' >/dev/null \
  || cv_fail "expected todo $TODO_ID in user A's list got $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete the created todo and clear the session" $LINENO
cv_http DELETE "/api/todos/$TODO_ID" -H "Cookie: $CK_A"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_A"

echo "CODEVALID_TEST_ASSERTION_OK:api_64829506_1"
