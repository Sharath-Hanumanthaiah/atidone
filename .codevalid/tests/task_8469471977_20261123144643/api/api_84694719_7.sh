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

# Given
cv_step Given "a signed-in user's sealed session, an altered copy of it, and a client-built session claiming another user" $LINENO
start_github_signin U
complete_github_signin U
SESSION="$U_SESSION"
# flip one character in the middle of the sealed value
MID=$(( ${#SESSION} / 2 ))
CH="${SESSION:$MID:1}"
if [ "$CH" = "A" ]; then NCH="B"; else NCH="A"; fi
TAMPERED="${SESSION:0:$MID}${NCH}${SESSION:$((MID+1))}"
[ "$TAMPERED" != "$SESSION" ] || cv_fail "could not build a tampered session" $LINENO
VICTIM_ID=$(( (SUFFIX / 1000) % 900000000 + 100000000 ))
FORGED=$(jq -nc --argjson id "$VICTIM_ID" '{id:"x",createdAt:0,data:{user:{id:$id,login:"victim"}}}' | base64 | tr -d '\n=' | tr '/+' '_-')

# When
cv_step When "the client uses the todo app with the altered and with the forged session" $LINENO
cv_http GET /api/todos "" -H "Cookie: nuxt-session=$TAMPERED"
T_STATUS="$CV_HTTP_STATUS"; T_BODY="$CV_HTTP_BODY"
cv_http GET /api/todos "" -H "Cookie: nuxt-session=$FORGED"
F_STATUS="$CV_HTTP_STATUS"; F_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "both sessions are rejected and the client is not treated as any user" $LINENO
[ "$T_STATUS" = "401" ] || cv_fail "expected tampered session to be refused (401) got $T_STATUS: $T_BODY" $LINENO
[ "$F_STATUS" = "401" ] || cv_fail "expected forged session to be refused (401) got $F_STATUS: $F_BODY" $LINENO
cv_http GET /api/_auth/session "" -H "Cookie: nuxt-session=$TAMPERED"
echo "$CV_HTTP_BODY" | jq -e '.user == null' >/dev/null || cv_fail "expected no user for tampered session got $CV_HTTP_BODY" $LINENO
cv_http GET /api/_auth/session "" -H "Cookie: nuxt-session=$FORGED"
echo "$CV_HTTP_BODY" | jq -e '.user == null' >/dev/null || cv_fail "expected no user for forged session got $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "sign the genuine session out" $LINENO
cv_http DELETE /api/_auth/session -H "Cookie: nuxt-session=$SESSION"

echo "CODEVALID_TEST_ASSERTION_OK:api_84694719_7"
