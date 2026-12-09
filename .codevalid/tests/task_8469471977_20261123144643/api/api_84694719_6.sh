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
SESSIONS=()
STATUSES=()
collect() { STATUSES+=("$1:$CV_HTTP_STATUS"); local s; s=$(set_cookie_value nuxt-session); [ -n "$s" ] && SESSIONS+=("$1|$s"); return 0; }

# Given
cv_step Given "an attacker holds a used callback URL from a real sign-in and a fresh OAuth state of their own" $LINENO
cv_prereq "a real sign-in whose callback URL will be replayed" $LINENO
start_github_signin OLD
USED_CALLBACK="/api/auth/github?code=cv-good-${SUFFIX}&state=${OLD_STATE}"
complete_github_signin OLD
cv_http DELETE /api/_auth/session -H "Cookie: nuxt-session=$OLD_SESSION"
cv_prereq "attacker starts a sign-in to get a valid state" $LINENO
start_github_signin ATK

# When
cv_step When "the attacker calls /api/auth/github with a made-up code, a missing code and a replayed authorization" $LINENO
cv_http GET "/api/auth/github?code=cv-forged-${SUFFIX}&state=${ATK_STATE}" -H "Cookie: nuxt-auth-state=${ATK_STATE_CK}"
collect made-up-code
cv_http GET "/api/auth/github?state=${ATK_STATE}"
collect missing-code
cv_http GET "$USED_CALLBACK"
collect replayed

# Then
cv_step Then "none of the attempts produces a signed-in session" $LINENO
echo "attempt statuses: ${STATUSES[*]}"
for entry in "${SESSIONS[@]+"${SESSIONS[@]}"}"; do
  name="${entry%%|*}"; ck="${entry#*|}"
  cv_http GET /api/_auth/session "" -H "Cookie: nuxt-session=$ck"
  echo "$CV_HTTP_BODY" | jq -e '.user == null' >/dev/null \
    || cv_fail "expected no user in session from $name attempt got $CV_HTTP_BODY" $LINENO
  cv_http GET /api/todos "" -H "Cookie: nuxt-session=$ck"
  [ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected 401 from /api/todos with session from $name attempt got $CV_HTTP_STATUS" $LINENO
done
for st in "${STATUSES[@]}"; do
  case "$st" in *:200|*:201) cv_fail "expected callback attempt not to succeed got $st" $LINENO ;; esac
done

# Cleanup
cv_step Cleanup "nothing persistent was created" $LINENO
echo "no data to remove"

echo "CODEVALID_TEST_ASSERTION_OK:api_84694719_6"
