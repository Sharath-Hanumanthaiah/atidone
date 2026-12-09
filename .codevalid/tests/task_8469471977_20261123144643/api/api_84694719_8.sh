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
cv_step Given "an attacker started a GitHub sign-in and holds its callback; the victim's browser has its own sign-in state" $LINENO
cv_prereq "attacker's browser starts a sign-in" $LINENO
start_github_signin ATK
ATTACKER_CALLBACK="/api/auth/github?code=cv-good-attacker-${SUFFIX}&state=${ATK_STATE}"
cv_prereq "victim's browser starts its own sign-in" $LINENO
start_github_signin VIC

# When
cv_step When "the victim's browser is tricked into delivering the attacker's callback" $LINENO
cv_http GET "$ATTACKER_CALLBACK" -H "Cookie: nuxt-auth-state=${VIC_STATE_CK}"
CB_STATUS="$CV_HTTP_STATUS"
VSESSION=$(set_cookie_value nuxt-session)

# Then
cv_step Then "the victim's browser has no session for the attacker's account" $LINENO
echo "callback status: $CB_STATUS"
if [ -n "$VSESSION" ]; then
  cv_http GET /api/_auth/session "" -H "Cookie: nuxt-session=$VSESSION"
  echo "$CV_HTTP_BODY" | jq -e '.user == null' >/dev/null \
    || cv_fail "expected victim browser not to be signed in to the attacker's GitHub account got $CV_HTTP_BODY" $LINENO
  cv_http GET /api/todos "" -H "Cookie: nuxt-session=$VSESSION"
  [ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected victim not authenticated as attacker (401) got $CV_HTTP_STATUS" $LINENO
fi
case "$CB_STATUS" in 200|201) cv_fail "expected the attacker's callback not to succeed in the victim's browser got $CB_STATUS" $LINENO ;; esac

# Cleanup
cv_step Cleanup "nothing persistent was created" $LINENO
echo "no data to remove"

echo "CODEVALID_TEST_ASSERTION_OK:api_84694719_8"
