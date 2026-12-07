#!/usr/bin/env bash
# ==============================================================================
# Nagios Plugin: check_mongo.sh
# Purpose: Check availability and connectivity of local or containerized MongoDB
# Usage:   check_mongo.sh [-H <host>] [-p <port>]  (or positional: [port] | [host port])
# Returns: 0=OK, 2=CRITICAL, 3=UNKNOWN
# ==============================================================================

HOST="127.0.0.1"
PORT="27017"

if [[ "${1:-}" == -* ]]; then
    while getopts "H:p:h" opt; do
        case "$opt" in
            H) HOST="$OPTARG" ;;
            p) PORT="$OPTARG" ;;
            h|*)
                echo "Usage: $0 [-H <host>] [-p <port>]"
                exit 3
                ;;
        esac
    done
elif [ -n "${2:-}" ]; then
    HOST="$1"
    PORT="$2"
elif [ -n "${1:-}" ]; then
    if [[ "$1" =~ ^[0-9]+$ ]]; then
        PORT="$1"
    else
        HOST="$1"
    fi
fi

# 1. Check systemd service only when probing local bare-metal host outside Docker
if [ "$HOST" = "127.0.0.1" ] && [ ! -f /.dockerenv ] && command -v systemctl >/dev/null 2>&1; then
    SERVICE_STATE=$(systemctl is-active mongod 2>/dev/null || true)
    if [ "$SERVICE_STATE" != "active" ]; then
        if ! pgrep -x "mongod" >/dev/null 2>&1; then
            echo "CRITICAL: mongod service is not running (systemctl status: $SERVICE_STATE)"
            exit 2
        fi
    fi
fi

# 2. Check if MongoDB is listening on host:port
if command -v nc >/dev/null 2>&1; then
    if nc -z -w 3 "$HOST" "$PORT" >/dev/null 2>&1; then
        echo "OK: MongoDB daemon is active and listening on ${HOST}:${PORT}"
        exit 0
    else
        echo "CRITICAL: Unable to connect to MongoDB on ${HOST}:${PORT}"
        exit 2
    fi
elif command -v timeout >/dev/null 2>&1; then
    if timeout 3 bash -c "</dev/tcp/$HOST/$PORT" >/dev/null 2>&1; then
        echo "OK: MongoDB daemon is active and listening on ${HOST}:${PORT}"
        exit 0
    else
        echo "CRITICAL: Unable to reach MongoDB on ${HOST}:${PORT}"
        exit 2
    fi
else
    if pgrep -x "mongod" >/dev/null 2>&1; then
        echo "OK: mongod process is running (PID: $(pgrep -x mongod | head -n1))"
        exit 0
    else
        echo "CRITICAL: mongod process is not found"
        exit 2
    fi
fi
