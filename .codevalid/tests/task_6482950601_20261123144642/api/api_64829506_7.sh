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
cv_step Given "user A is signed in and owns two open todos" $LINENO
cv_prereq "sign in user A and create two todos" $LINENO
sign_in CK_A "$USER_A_ID" "usera-$SUFFIX"
create_todo "$CK_A" "First $SUFFIX"
TODO_1="$TODO_ID"
create_todo "$CK_A" "Second $SUFFIX"
TODO_2="$TODO_ID"

# When
cv_step When "user A sends two todo changes and a list refresh at the same time without waiting" $LINENO
command curl -sS -o "$TMPD/p1.body" -w '%{http_code}' -X PATCH -H 'Content-Type: application/json' \
  --data '{"completed":true}' -H "Cookie: $CK_A" "$BASE_URL/api/todos/$TODO_1" > "$TMPD/p1.status" &
PID1=$!
command curl -sS -o "$TMPD/p2.body" -w '%{http_code}' -X PATCH -H 'Content-Type: application/json' \
  --data '{"completed":true}' -H "Cookie: $CK_A" "$BASE_URL/api/todos/$TODO_2" > "$TMPD/p2.status" &
PID2=$!
command curl -sS -o "$TMPD/g.body" -w '%{http_code}' -H "Cookie: $CK_A" "$BASE_URL/api/todos" > "$TMPD/g.status" &
PID3=$!
wait "$PID1" || true; wait "$PID2" || true; wait "$PID3" || true
P1_STATUS=$(cat "$TMPD/p1.status"); P2_STATUS=$(cat "$TMPD/p2.status"); G_STATUS=$(cat "$TMPD/g.status")
cv_http PATCH "$BASE_URL/api/todos/$TODO_1" "$P1_STATUS" 0
cv_http PATCH "$BASE_URL/api/todos/$TODO_2" "$P2_STATUS" 0
cv_http GET "$BASE_URL/api/todos" "$G_STATUS" 0
echo "PATCH1 body: $(cat "$TMPD/p1.body")"
echo "PATCH2 body: $(cat "$TMPD/p2.body")"

# Then
cv_step Then "all overlapping requests succeeded and both changes appear in the refreshed list" $LINENO
[ "$P1_STATUS" = "200" ] || cv_fail "expected 200 for first concurrent PATCH got $P1_STATUS" $LINENO
[ "$P2_STATUS" = "200" ] || cv_fail "expected 200 for second concurrent PATCH got $P2_STATUS" $LINENO
[ "$G_STATUS" = "200" ] || cv_fail "expected 200 for concurrent list refresh got $G_STATUS" $LINENO
cv_http GET /api/todos "" 200 -H "Cookie: $CK_A"
echo "$CV_HTTP_BODY" | jq -e --argjson a "$TODO_1" --argjson b "$TODO_2" \
  '(map(select(.id == $a and .completed == 1)) | length == 1) and (map(select(.id == $b and .completed == 1)) | length == 1)' >/dev/null \
  || cv_fail "expected both todos $TODO_1 and $TODO_2 completed=1 in refreshed list got $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete both todos and clear the session" $LINENO
cv_http DELETE "/api/todos/$TODO_1" -H "Cookie: $CK_A"
cv_http DELETE "/api/todos/$TODO_2" -H "Cookie: $CK_A"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_A"

echo "CODEVALID_TEST_ASSERTION_OK:api_64829506_7"
