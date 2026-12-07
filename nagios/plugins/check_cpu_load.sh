#!/usr/bin/env bash
# ==============================================================================
# Nagios Plugin: check_cpu_load.sh
# Purpose: Monitor 1m/5m/15m CPU load averages normalized against CPU cores
# Usage:   check_cpu_load.sh [-w <warn_per_core>] [-c <crit_per_core>]
# Returns: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN
# ==============================================================================

set -o pipefail

WARN_MULT="1.5"
CRIT_MULT="2.5"

while getopts "w:c:h" opt; do
    case "$opt" in
        w) WARN_MULT="$OPTARG" ;;
        c) CRIT_MULT="$OPTARG" ;;
        h|*)
            echo "Usage: $0 [-w <warn_load_per_core>] [-c <crit_load_per_core>]"
            exit 3
            ;;
    esac
done

if [ ! -r /proc/loadavg ]; then
    echo "UNKNOWN: /proc/loadavg is not readable"
    exit 3
fi

read -r LOAD1 LOAD5 LOAD15 _ < /proc/loadavg
CORES=$(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo 2>/dev/null || echo 1)

WARN_THRESH=$(awk "BEGIN {printf \"%.2f\", $CORES * $WARN_MULT}")
CRIT_THRESH=$(awk "BEGIN {printf \"%.2f\", $CORES * $CRIT_MULT}")

IS_CRIT=$(awk "BEGIN {print ($LOAD1 >= $CRIT_THRESH) ? 1 : 0}")
IS_WARN=$(awk "BEGIN {print ($LOAD1 >= $WARN_THRESH) ? 1 : 0}")

UPTIME_STR=$(uptime -p 2>/dev/null || echo "uptime unavailable")
PERFDATA="load1=${LOAD1};${WARN_THRESH};${CRIT_THRESH};0 load5=${LOAD5} load15=${LOAD15} cores=${CORES}"

if [ "$IS_CRIT" -eq 1 ]; then
    echo "CRITICAL: Load average ${LOAD1}, ${LOAD5}, ${LOAD15} on ${CORES} CPU(s) (${UPTIME_STR}) | $PERFDATA"
    exit 2
elif [ "$IS_WARN" -eq 1 ]; then
    echo "WARNING: Load average ${LOAD1}, ${LOAD5}, ${LOAD15} on ${CORES} CPU(s) (${UPTIME_STR}) | $PERFDATA"
    exit 1
else
    echo "OK: Load average ${LOAD1}, ${LOAD5}, ${LOAD15} on ${CORES} CPU(s) (${UPTIME_STR}) | $PERFDATA"
    exit 0
fi

