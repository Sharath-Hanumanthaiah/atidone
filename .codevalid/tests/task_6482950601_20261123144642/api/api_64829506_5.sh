#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
TMPD="$(mktemp -d)"
CK_1=""
CK_2=""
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
cv_step Given "user A has two sessions; session 2 changed a todo the session 1 list does not know about" $LINENO
cv_prereq "sign in user A in two sessions" $LINENO
sign_in CK_1 "$USER_A_ID" "usera-$SUFFIX"
sign_in CK_2 "$USER_A_ID" "usera-$SUFFIX"
create_todo "$CK_1" "Session1 todo $SUFFIX"
TODO_1="$TODO_ID"
create_todo "$CK_1" "Other-session todo $SUFFIX"
TODO_2="$TODO_ID"
cv_prereq "session 2 marks todo $TODO_2 completed" $LINENO
cv_http PATCH "/api/todos/$TODO_2" '{"completed":true}' 200 -H "Cookie: $CK_2"

# When
cv_step When "session 1 changes a todo, then refetches the list as the background refresh does" $LINENO
cv_http PATCH "/api/todos/$TODO_1" '{"completed":true}' -H "Cookie: $CK_1"
PATCH_STATUS="$CV_HTTP_STATUS"
cv_http GET /api/todos -H "Cookie: $CK_1"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "the refetched list matches the server, including the other session's change" $LINENO
[ "$PATCH_STATUS" = "200" ] || cv_fail "expected 200 from PATCH got $PATCH_STATUS" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected 200 from GET /api/todos got $LIST_STATUS" $LINENO
echo "$LIST_BODY" | jq -e --argjson id "$TODO_1" 'map(select(.id == $id and .completed == 1)) | length == 1' >/dev/null \
  || cv_fail "expected todo $TODO_1 completed=1 in refetched list got $LIST_BODY" $LINENO
echo "$LIST_BODY" | jq -e --argjson id "$TODO_2" 'map(select(.id == $id and .completed == 1)) | length == 1' >/dev/null \
  || cv_fail "expected todo $TODO_2 (changed from session 2) completed=1 in refetched list got $LIST_BODY" $LINENO
echo "$LIST_BODY" | jq -e --argjson u "$USER_A_ID" 'length == 2 and all(.[]; .userId == $u)' >/dev/null \
  || cv_fail "expected exactly user A's 2 todos in list got $LIST_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete both todos and clear sessions" $LINENO
cv_http DELETE "/api/todos/$TODO_1" -H "Cookie: $CK_1"
cv_http DELETE "/api/todos/$TODO_2" -H "Cookie: $CK_1"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_1"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_2"

echo "CODEVALID_TEST_ASSERTION_OK:api_64829506_5"
