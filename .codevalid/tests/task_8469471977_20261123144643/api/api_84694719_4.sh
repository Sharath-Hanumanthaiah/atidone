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
cv_step Given "a user starts the GitHub sign-in" $LINENO
start_github_signin U

# When
cv_step When "the GitHub callback completes and the client receives its session cookie" $LINENO
cv_http GET "/api/auth/github?code=cv-good-${SUFFIX}&state=${U_STATE}" -H "Cookie: nuxt-auth-state=${U_STATE_CK}"
SESSION=$(set_cookie_value nuxt-session)

# Then
cv_step Then "the session value held by the client does not reveal the user's identity or contents" $LINENO
[ -n "$SESSION" ] || cv_fail "expected a nuxt-session cookie after successful sign-in got status $CV_HTTP_STATUS" $LINENO
cv_http GET /api/_auth/session "" 200 -H "Cookie: nuxt-session=$SESSION"
echo "$CV_HTTP_BODY" | jq -e --arg l "$GH_LOGIN" '.user.login == $l' >/dev/null || cv_fail "expected the sealed session to belong to $GH_LOGIN got $CV_HTTP_BODY" $LINENO
RAW=$(printf '%s' "$SESSION" | sed 's/%2A/*/g; s/%2a/*/g')
DECODED="$RAW"$'\n'
IFS='*' read -r -a PARTS <<< "$RAW"
for p in "${PARTS[@]}"; do
  [ -z "$p" ] && continue
  b=$(printf '%s' "$p" | tr '_-' '/+')
  while [ $(( ${#b} % 4 )) -ne 0 ]; do b="$b="; done
  DECODED+=$(printf '%s' "$b" | base64 -d 2>/dev/null | tr -c '[:print:]' '.' || true)$'\n'
done
for needle in "$GH_LOGIN" "$GH_ID" "codevalid-user@example.com" '"user"' 'login'; do
  if printf '%s' "$DECODED" | grep -qF -- "$needle"; then
    cv_fail "expected session cookie to be encrypted, but '$needle' is readable in it" $LINENO
  fi
done

# Cleanup
cv_step Cleanup "sign the session out" $LINENO
cv_http DELETE /api/_auth/session -H "Cookie: nuxt-session=$SESSION"

echo "CODEVALID_TEST_ASSERTION_OK:api_84694719_4"
