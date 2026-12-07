#!/usr/bin/env bash
# ==============================================================================
# Nagios Plugin: check_docker_containers.sh
# Purpose: Monitor Docker container running/health state via Docker Engine socket,
#          falling back to service endpoint probes if docker.sock is inaccessible.
# Usage:   check_docker_containers.sh [-n <comma_separated_container_names>]
# Returns: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN
# ==============================================================================

set -o pipefail

CONTAINERS="bbms-nginx,bbms-client,bbms-server,bbms-mongo"
SOCK="/var/run/docker.sock"

while getopts "n:s:h" opt; do
    case "$opt" in
        n) CONTAINERS="$OPTARG" ;;
        s) SOCK="$OPTARG" ;;
        h|*)
            echo "Usage: $0 [-n <container1,container2,...>] [-s <docker_sock>]"
            exit 3
            ;;
    esac
done

# Prefer Docker Engine Unix Socket when mounted and readable
if [ -S "$SOCK" ] && [ -r "$SOCK" ] && [ -w "$SOCK" ] && command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    JSON=$(curl -sS --unix-socket "$SOCK" "http://localhost/containers/json?all=1" 2>/dev/null)
    if [ -n "$JSON" ] && echo "$JSON" | jq -e 'type == "array"' >/dev/null 2>&1; then
        DOWN=()
        UNHEALTHY=()
        RUNNING_CNT=0
        TOTAL_CNT=0

        IFS=',' read -ra TARGETS <<< "$CONTAINERS"
        for name in "${TARGETS[@]}"; do
            TOTAL_CNT=$((TOTAL_CNT + 1))
            STATE=$(echo "$JSON" | jq -r --arg n "/$name" '.[] | select(.Names[]? == $n) | .State' | head -n1)
            STATUS=$(echo "$JSON" | jq -r --arg n "/$name" '.[] | select(.Names[]? == $n) | .Status' | head -n1)
            if [ -z "$STATE" ]; then
                DOWN+=("${name}:missing")
            elif [ "$STATE" != "running" ]; then
                DOWN+=("${name}:${STATE}")
            elif echo "$STATUS" | grep -qi "(unhealthy)"; then
                UNHEALTHY+=("${name}:unhealthy")
            else
                RUNNING_CNT=$((RUNNING_CNT + 1))
            fi
        done

        PERF="running=${RUNNING_CNT};;;0;${TOTAL_CNT}"
        if [ "${#DOWN[@]}" -gt 0 ]; then
            echo "CRITICAL: Containers down/missing [${DOWN[*]}] (${RUNNING_CNT}/${TOTAL_CNT} healthy) | $PERF"
            exit 2
        elif [ "${#UNHEALTHY[@]}" -gt 0 ]; then
            echo "WARNING: Containers unhealthy [${UNHEALTHY[*]}] (${RUNNING_CNT}/${TOTAL_CNT} healthy) | $PERF"
            exit 1
        else
            echo "OK: All ${RUNNING_CNT}/${TOTAL_CNT} BBMS containers running and healthy | $PERF"
            exit 0
        fi
    fi
fi

# Fallback: probe endpoints based on whether Nagios runs inside Docker or on host OS
if [ -f /.dockerenv ]; then
    FAILED=()
    OK_CNT=0
    check_tcp() {
        local host="$1" port="$2" label="$3"
        if timeout 3 bash -c "</dev/tcp/${host}/${port}" >/dev/null 2>&1; then
            OK_CNT=$((OK_CNT + 1))
        else
            FAILED+=("${label}(${host}:${port})")
        fi
    }

    check_tcp "nginx" 80 "bbms-nginx"
    check_tcp "client" 80 "bbms-client"
    check_tcp "server" 5000 "bbms-server"
    check_tcp "mongo" 27017 "bbms-mongo"

    if [ "${#FAILED[@]}" -gt 0 ]; then
        echo "CRITICAL: Unreachable services [${FAILED[*]}] (${OK_CNT}/4 reachable) | running=${OK_CNT};;;0;4"
        exit 2
    else
        echo "OK: All ${OK_CNT}/4 BBMS container endpoints reachable | running=${OK_CNT};;;0;4"
        exit 0
    fi
fi

echo "UNKNOWN: Cannot access ${SOCK} (ensure nagios user is in docker group and jq/curl are installed)"
exit 3

