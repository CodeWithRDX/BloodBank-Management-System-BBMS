#!/usr/bin/env bash
# ==============================================================================
# Nagios Plugin: check_disk_usage.sh
# Purpose: Check host or container disk utilization % and available space via df
# Usage:   check_disk_usage.sh [-p <mount_path>] [-w <warn_pct>] [-c <crit_pct>]
# Returns: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN
# ==============================================================================

set -o pipefail

TARGET_PATH="/"
WARN=80
CRIT=90

while getopts "p:w:c:h" opt; do
    case "$opt" in
        p) TARGET_PATH="$OPTARG" ;;
        w) WARN="$OPTARG" ;;
        c) CRIT="$OPTARG" ;;
        h|*)
            echo "Usage: $0 [-p <path>] [-w <warn_pct>] [-c <crit_pct>]"
            exit 3
            ;;
    esac
done

# Fallback to "/" if "/host" is requested but not mounted
if [ ! -d "$TARGET_PATH" ]; then
    if [ "$TARGET_PATH" = "/host" ] && [ -d "/" ]; then
        TARGET_PATH="/"
    else
        echo "UNKNOWN: Target path '$TARGET_PATH' does not exist"
        exit 3
    fi
fi

DF_LINE=$(df -Pm "$TARGET_PATH" 2>/dev/null | awk 'NR==2 {print $2, $3, $4, $5, $6}')
if [ -z "$DF_LINE" ]; then
    echo "UNKNOWN: Failed to read disk usage for '$TARGET_PATH'"
    exit 3
fi

read -r TOTAL_MB USED_MB AVAIL_MB PCT_RAW MOUNT_PT <<< "$DF_LINE"
PCT_USED="${PCT_RAW%%%}"

if ! [[ "$PCT_USED" =~ ^[0-9]+$ ]]; then
    echo "UNKNOWN: Invalid disk percentage '$PCT_RAW'"
    exit 3
fi

TOTAL_GB=$(awk "BEGIN {printf \"%.2f\", $TOTAL_MB/1024}")
USED_GB=$(awk "BEGIN {printf \"%.2f\", $USED_MB/1024}")
AVAIL_GB=$(awk "BEGIN {printf \"%.2f\", $AVAIL_MB/1024}")

PERFDATA="used_pct=${PCT_USED}%;${WARN};${CRIT};0;100 used=${USED_MB}MB;;;0;${TOTAL_MB} avail=${AVAIL_MB}MB"

if [ "$PCT_USED" -ge "$CRIT" ]; then
    echo "CRITICAL: Disk usage on ${MOUNT_PT} is ${PCT_USED}% (${USED_GB}GB/${TOTAL_GB}GB used, ${AVAIL_GB}GB free) | $PERFDATA"
    exit 2
elif [ "$PCT_USED" -ge "$WARN" ]; then
    echo "WARNING: Disk usage on ${MOUNT_PT} is ${PCT_USED}% (${USED_GB}GB/${TOTAL_GB}GB used, ${AVAIL_GB}GB free) | $PERFDATA"
    exit 1
else
    echo "OK: Disk usage on ${MOUNT_PT} is ${PCT_USED}% (${USED_GB}GB/${TOTAL_GB}GB used, ${AVAIL_GB}GB free) | $PERFDATA"
    exit 0
fi

