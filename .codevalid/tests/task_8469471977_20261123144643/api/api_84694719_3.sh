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

# Given
cv_step Given "a visitor started 'Sign in with GitHub' and then denied access at GitHub" $LINENO
start_github_signin U

# When
cv_step When "GitHub returns the visitor to the callback with error=access_denied" $LINENO
cv_http GET "/api/auth/github?error=access_denied&error_description=The+user+has+denied+your+application+access&state=${U_STATE}" -H "Cookie: nuxt-auth-state=${U_STATE_CK}"
CB_STATUS="$CV_HTTP_STATUS"
CB_LOCATION=$(location_header)
SESSION=$(set_cookie_value nuxt-session)

# Then
cv_step Then "no session is created and the visitor is not authenticated" $LINENO
case "$CB_LOCATION" in *"/todos"*) cv_fail "expected no redirect into the signed-in app after a denied sign-in got Location '$CB_LOCATION'" $LINENO ;; esac
if [ -n "$SESSION" ]; then
  cv_http GET /api/_auth/session "" -H "Cookie: nuxt-session=$SESSION"
  echo "$CV_HTTP_BODY" | jq -e '.user == null' >/dev/null || cv_fail "expected no user in session after denied sign-in got $CV_HTTP_BODY" $LINENO
  cv_http GET /api/todos "" -H "Cookie: nuxt-session=$SESSION"
else
  cv_http GET /api/todos
fi
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected 401 from /api/todos after denied sign-in got $CV_HTTP_STATUS" $LINENO

# Cleanup
cv_step Cleanup "nothing was created" $LINENO
echo "no data to remove (callback status was $CB_STATUS)"

echo "CODEVALID_TEST_ASSERTION_OK:api_84694719_3"
