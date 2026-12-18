#!/bin/bash
#
# Samples the running BetterCapture app once per second and prints average CPU,
# memory, energy impact and idle wake-ups. See docs/architecture/PERFORMANCE.md.
#
# Usage: scripts/measure-app.sh [seconds] [process-name]

set -euo pipefail

seconds="${1:-30}"
process="${2:-BetterCapture}"

pid="$(pgrep -x "$process" | head -n 1 || true)"
if [[ -z "$pid" ]]; then
  echo "error: $process is not running" >&2
  exit 1
fi

echo "Sampling $process (pid $pid) for ${seconds}s..." >&2

# The first sample has no previous one to compute CPU from, so take one extra and drop it
top -l "$((seconds + 1))" -s 1 -pid "$pid" -stats pid,cpu,mem,power,idlew \
  | awk -v pid="$pid" -v seconds="$seconds" '
      function kilobytes(value,    unit, number) {
        # top marks a value that changed since the last sample with + or -
        sub(/[+-]$/, "", value)
        unit = substr(value, length(value))
        number = substr(value, 1, length(value) - 1) + 0
        if (unit == "K") return number
        if (unit == "M") return number * 1024
        if (unit == "G") return number * 1024 * 1024
        return value / 1024
      }
      $1 == pid {
        sample++
        # Idle wake-ups are a running total, so the rate comes from first and last sample
        if (sample == 1) { firstWakeups = $5; next }
        lastWakeups = $5
        cpu += $2; if ($2 > maxCPU) maxCPU = $2
        memory = kilobytes($3); totalMemory += memory; if (memory > peakMemory) peakMemory = memory
        power += $4
        count++
      }
      END {
        if (count == 0) { print "error: no samples" > "/dev/stderr"; exit 1 }
        printf "samples:            %d\n", count
        printf "cpu avg / max:      %.1f%% / %.1f%%\n", cpu / count, maxCPU
        printf "memory avg / peak:  %.1f MB / %.1f MB\n", totalMemory / count / 1024, peakMemory / 1024
        printf "energy impact avg:  %.1f\n", power / count
        printf "idle wake-ups avg:  %.1f/s\n", (lastWakeups - firstWakeups) / count
      }'
