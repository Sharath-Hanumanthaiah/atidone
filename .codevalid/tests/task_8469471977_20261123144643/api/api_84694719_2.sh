#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"
GH_LOGIN="codevalid-user"   # GitHub /user stub (wiremock mappings/shared/github-user.json)
GH_ID=10001

# value of a Set-Cookie <name> from the last cv_http response ("" when absent or cleared)
set_cookie_value() {
  grep -i "^set-cookie: $1=" "$CV_HTTP_HEADERS_FILE" | tail -1 | sed -E "s/^[^:]*: *$1=([^;]*).*/\1/" | tr -d '\r' || true
}
location_header() {
  grep -i '^location:' "$CV_HTTP_HEADERS_FILE" | tail -1 | sed -E 's/^[^:]*: *//' | tr -d '\r' || true
}
# start the GitHub sign-in: sets <var>_STATE and <var>_STATE_CK (cookies are Secure, so sent as headers)
start_github_signin() {
  cv_http GET /api/auth/github
  case "$CV_HTTP_STATUS" in 302|303|307) ;; *) cv_fail "expected redirect to GitHub from /api/auth/github got $CV_HTTP_STATUS" $LINENO ;; esac
  local loc st ck
  loc=$(location_header)
  st=$(printf '%s' "$loc" | sed -nE 's/.*[?&]state=([^&]*).*/\1/p')
  ck=$(set_cookie_value nuxt-auth-state)
  [ -n "$st" ] && [ -n "$ck" ] || cv_fail "expected state in GitHub redirect and nuxt-auth-state cookie got location=$loc" $LINENO
  printf -v "${1}_STATE" '%s' "$st"
  printf -v "${1}_STATE_CK" '%s' "$ck"
}
# complete the GitHub callback for a started sign-in; sets <var>_SESSION (nuxt-session cookie value)
complete_github_signin() {
  local st_var="${1}_STATE" ck_var="${1}_STATE_CK"
  cv_http GET "/api/auth/github?code=cv-good-${SUFFIX}&state=${!st_var}" -H "Cookie: nuxt-auth-state=${!ck_var}"
  [ "$CV_HTTP_STATUS" = "302" ] || cv_fail "expected 302 from GitHub callback got $CV_HTTP_STATUS: $(printf '%s' "$CV_HTTP_BODY" | head -c 200)" $LINENO
  local s
  s=$(set_cookie_value nuxt-session)
  [ -n "$s" ] || cv_fail "expected nuxt-session cookie from GitHub callback" $LINENO
  printf -v "${1}_SESSION" '%s' "$s"
}
TODO_ID=""

# Given
cv_step Given "the user has signed in with GitHub earlier and kept the session cookie" $LINENO
start_github_signin U
complete_github_signin U
SESSION="$U_SESSION"

# When
cv_step When "on a later visit the user uses the todo app presenting only the existing session" $LINENO
TITLE="later visit $SUFFIX"
cv_http POST /api/todos "$(jq -nc --arg t "$TITLE" '{title:$t}')" -H "Cookie: nuxt-session=$SESSION"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "the request is served as the same GitHub user without signing in again" $LINENO
[ "$CREATE_STATUS" = "200" ] || cv_fail "expected 200 creating a todo with the existing session got $CREATE_STATUS: $CREATE_BODY" $LINENO
TODO_ID=$(echo "$CREATE_BODY" | jq -r '.id // empty')
[ -n "$TODO_ID" ] || cv_fail "expected created todo id got $CREATE_BODY" $LINENO
echo "$CREATE_BODY" | jq -e --argjson u "$GH_ID" '.userId == $u' >/dev/null || cv_fail "expected todo owned by GitHub user $GH_ID got $CREATE_BODY" $LINENO
cv_http GET /api/todos "" 200 -H "Cookie: nuxt-session=$SESSION"
echo "$CV_HTTP_BODY" | jq -e --argjson id "$TODO_ID" 'map(select(.id == $id)) | length == 1' >/dev/null \
  || cv_fail "expected todo $TODO_ID in the user's list got $CV_HTTP_BODY" $LINENO
cv_http GET /api/_auth/session "" 200 -H "Cookie: nuxt-session=$SESSION"
echo "$CV_HTTP_BODY" | jq -e --arg l "$GH_LOGIN" --argjson id "$GH_ID" '.user.login == $l and .user.id == $id' >/dev/null \
  || cv_fail "expected the same session user $GH_LOGIN/$GH_ID got $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "delete the todo and sign out" $LINENO
[ -n "$TODO_ID" ] && cv_http DELETE "/api/todos/$TODO_ID" -H "Cookie: nuxt-session=$SESSION"
cv_http DELETE /api/_auth/session -H "Cookie: nuxt-session=$SESSION"

echo "CODEVALID_TEST_ASSERTION_OK:api_84694719_2"
