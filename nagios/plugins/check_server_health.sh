#!/usr/bin/env bash
# ==============================================================================
# Nagios Plugin: check_server_health.sh
# Purpose: Synthetic HTTP health check with latency and response body validation
# Usage:   check_server_health.sh -H <host> [-p <port>] [-u <uri>] [-s <substr>] [-w <warn_ms>] [-c <crit_ms>]
# Returns: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN
# ==============================================================================

set -o pipefail

HOST=""
PORT="80"
URI="/api/health"
EXPECT=""
WARN_MS=1500
CRIT_MS=4000
TIMEOUT=5

while getopts "H:p:u:s:w:c:t:h" opt; do
    case "$opt" in
        H) HOST="$OPTARG" ;;
        p) PORT="$OPTARG" ;;
        u) URI="$OPTARG" ;;
        s) EXPECT="$OPTARG" ;;
        w) WARN_MS="$OPTARG" ;;
        c) CRIT_MS="$OPTARG" ;;
        t) TIMEOUT="$OPTARG" ;;
        h|*)
            echo "Usage: $0 -H <host> [-p <port>] [-u <uri>] [-s <expected_substr>] [-w <warn_ms>] [-c <crit_ms>]"
            exit 3
            ;;
    esac
done

if [ -z "$HOST" ]; then
    echo "UNKNOWN: -H <host> is required"
    exit 3
fi

if ! command -v curl >/dev/null 2>&1; then
    echo "UNKNOWN: curl is not installed"
    exit 3
fi

URL="http://${HOST}:${PORT}${URI}"
BODY_FILE=$(mktemp)
trap 'rm -f "$BODY_FILE"' EXIT

META=$(curl -sS -m "$TIMEOUT" -o "$BODY_FILE" -w "%{http_code} %{time_total}" "$URL" 2>/dev/null)
CURL_RC=$?

if [ "$CURL_RC" -ne 0 ]; then
    echo "CRITICAL: Failed to connect to ${URL} (curl exit ${CURL_RC})"
    exit 2
fi

HTTP_CODE="${META%% *}"
TIME_SEC="${META##* }"
TIME_MS=$(awk "BEGIN {printf \"%d\", $TIME_SEC * 1000}")
PERFDATA="response_time=${TIME_MS}ms;${WARN_MS};${CRIT_MS};0 status_code=${HTTP_CODE}"

if [ "$HTTP_CODE" -lt 200 ] || [ "$HTTP_CODE" -ge 400 ]; then
    echo "CRITICAL: HTTP ${HTTP_CODE} from ${URL} (${TIME_MS}ms) | $PERFDATA"
    exit 2
fi

if [ -n "$EXPECT" ] && ! grep -qiF "$EXPECT" "$BODY_FILE"; then
    echo "CRITICAL: HTTP ${HTTP_CODE} from ${URL} missing expected text '${EXPECT}' | $PERFDATA"
    exit 2
fi

if [ "$TIME_MS" -ge "$CRIT_MS" ]; then
    echo "CRITICAL: ${URL} slow (${TIME_MS}ms >= ${CRIT_MS}ms, HTTP ${HTTP_CODE}) | $PERFDATA"
    exit 2
elif [ "$TIME_MS" -ge "$WARN_MS" ]; then
    echo "WARNING: ${URL} slow (${TIME_MS}ms >= ${WARN_MS}ms, HTTP ${HTTP_CODE}) | $PERFDATA"
    exit 1
else
    echo "OK: HTTP ${HTTP_CODE} from ${URL} in ${TIME_MS}ms | $PERFDATA"
    exit 0
fi

