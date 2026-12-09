#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)"

# Given
cv_step Given "a visitor who has never signed in and holds no session cookie" $LINENO
cv_prereq "no cookies are sent by this client" $LINENO

# When
cv_step When "the visitor lists todos in the todo application" $LINENO
cv_http GET /api/todos

# Then
cv_step Then "the visitor is refused as unauthenticated and has no session user" $LINENO
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected 401 from GET /api/todos without a session got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
echo "$CV_HTTP_BODY" | jq -e 'type == "array"' >/dev/null 2>&1 && cv_fail "expected no todo list for an unauthenticated visitor got $CV_HTTP_BODY" $LINENO
cv_http POST /api/todos "$(jq -nc --arg t "anon $SUFFIX" '{title:$t}')"
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected 401 creating a todo without a session got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
cv_http GET /api/_auth/session "" 200
echo "$CV_HTTP_BODY" | jq -e '.user == null' >/dev/null || cv_fail "expected no session user for a visitor got $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "nothing was created" $LINENO
echo "no data to remove"

echo "CODEVALID_TEST_ASSERTION_OK:api_84694719_5"
