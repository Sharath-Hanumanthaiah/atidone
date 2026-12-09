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

# Given
cv_step Given "users A and B are signed in" $LINENO
cv_prereq "sign in A and B" $LINENO
sign_in CK_A "$USER_A_ID" "usera-$SUFFIX"
sign_in CK_B "$USER_B_ID" "userb-$SUFFIX"
TITLE="Spoofed owner $SUFFIX"

# When
cv_step When "user B creates a todo with userId set to user A" $LINENO
cv_http POST /api/todos "$(jq -nc --arg t "$TITLE" --argjson u "$USER_A_ID" '{title:$t, userId:$u, user_id:$u}')" -H "Cookie: $CK_B"
C_STATUS="$CV_HTTP_STATUS"
C_BODY="$CV_HTTP_BODY"
NEW_ID=$(echo "$C_BODY" | jq -r '.id // empty' 2>/dev/null || true)

# Then
cv_step Then "the todo is not owned by or visible to user A" $LINENO
cv_http GET /api/todos "" 200 -H "Cookie: $CK_A"
echo "$CV_HTTP_BODY" | jq -e --arg t "$TITLE" 'any(.[]; .title == $t) | not' >/dev/null \
  || cv_fail "expected B's spoofed todo not in A's list, but A's list contains it: $CV_HTTP_BODY" $LINENO
if [ "$C_STATUS" = "200" ]; then
  echo "$C_BODY" | jq -e --argjson u "$USER_B_ID" '.userId == $u' >/dev/null \
    || cv_fail "expected created todo owned by B ($USER_B_ID) got $C_BODY" $LINENO
  cv_http GET /api/todos "" 200 -H "Cookie: $CK_B"
  echo "$CV_HTTP_BODY" | jq -e --arg t "$TITLE" --argjson u "$USER_B_ID" 'map(select(.title == $t and .userId == $u)) | length == 1' >/dev/null \
    || cv_fail "expected todo in B's list owned by B got $CV_HTTP_BODY" $LINENO
fi

# Cleanup
cv_step Cleanup "delete the created todo and clear sessions" $LINENO
if [ -n "$NEW_ID" ]; then
  cv_http DELETE "/api/todos/$NEW_ID" -H "Cookie: $CK_B"
  cv_http DELETE "/api/todos/$NEW_ID" -H "Cookie: $CK_A"
fi
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_A"
cv_http POST /api/__codevalid__/test-session '{"clear":true}' -H "Cookie: $CK_B"

echo "CODEVALID_TEST_ASSERTION_OK:api_64829506_11"
