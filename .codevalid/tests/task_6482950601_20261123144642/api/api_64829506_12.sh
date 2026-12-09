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
cv_step Given "user A owns an open todo; an anonymous visitor has no session" $LINENO
cv_prereq "sign in A and create a todo" $LINENO
sign_in CK_A "$USER_A_ID" "usera-$SUFFIX"
A_TITLE="Anon target $SUFFIX"
create_todo "$CK_A" "$A_TITLE"
A_TODO="$TODO_ID"
ANON_TITLE="Anon created $SUFFIX"

# When
cv_step When "the anonymous visitor lists, creates, updates and deletes todos without a session" $LINENO
cv_http GET /api/todos
L_STATUS="$CV_HTTP_STATUS"; L_BODY="$CV_HTTP_BODY"
cv_http POST /api/todos "$(jq -nc --arg t "$ANON_TITLE" '{title:$t}')"
C_STATUS="$CV_HTTP_STATUS"; C_BODY="$CV_HTTP_BODY"
cv_http PATCH "/api/todos/$A_TODO" '{"completed":true}'
P_STATUS="$CV_HTTP_STATUS"
cv_http DELETE "/api/todos/$A_TODO"
D_STATUS="$CV_HTTP_STATUS"

# Then
cv_step Then "no todos were returned and nothing was stored or changed" $LINENO
[ "$L_STATUS" = "200" ] && cv_fail "expected anonymous GET /api/todos refused got 200: $L_BODY" $LINENO
echo "$L_BODY" | grep -q "$A_TITLE" && cv_fail "expected no todos exposed to anonymous visitor got $L_BODY" $LINENO
[ "$C_STATUS" = "200" ] && cv_fail "expected anonymous POST refused got 200: $C_BODY" $LINENO
[ "$P_STATUS" = "200" ] && cv_fail "expected anonymous PATCH refused got 200" $LINENO
[ "$D_STATUS" = "200" ] && cv_fail "expected anonymous DELETE refused got 200" $LINENO
cv_http GET /api/todos "" 200 -H "Cookie: $CK_A"
echo "$CV_HTTP_BODY" | jq -e --argjson id "$A_TODO" 'map(select(.id == $id and .completed == 0)) | length == 1' >/dev/null \
  || cv_fail "expected A's todo $A_TODO to still exist with completed=0 got $CV_HTTP_BODY" $LINENO
echo "$CV_HTTP_BODY" | jq -e --arg t "$ANON_TITLE" 'any(.[]; .title == $t) | not' >/dev/null \
  || cv_fail "expected no anonymously created todo got $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete A's todo and clear the session" $LINENO
cv_http DELETE "/api/todos/$A_TODO" -H "Cookie: $CK_A"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_A"

echo "CODEVALID_TEST_ASSERTION_OK:api_64829506_12"
