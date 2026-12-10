#!/bin/sh
# Runs bench/bench_1e8.R under /usr/bin/time with a watchdog that kills
# ONLY that R process if system free memory drops below 5 percent or a cell
# run (one render) lasts longer than 300 s. Works on macOS and Linux.
# Usage (package root):
#   sh bench/run_1e8.sh [n]
# Outputs are named bench/results/bench_1e8_<stamp>*.
N=${1:-1e8}
OUT=bench/results
STAMP=$(date +%Y%m%d-%H%M%S)
PROG=$OUT/bench_1e8_${STAMP}_progress.txt
WD=$OUT/bench_1e8_${STAMP}_watchdog.txt
: > "$PROG"; : > "$WD"
if [ "$(uname)" = "Darwin" ]; then
  TIME="/usr/bin/time -l caffeinate -is"
  free_pct() { memory_pressure | awk -F': ' '/free percentage/ {gsub("%","",$2); print $2}'; }
  mem_state() { sysctl vm.swapusage; memory_pressure | tail -1; }
else
  TIME="/usr/bin/time -v"
  free_pct() { awk '/^MemTotal/ {t=$2} /^MemAvailable/ {a=$2} END {printf "%d", 100 * a / t}' /proc/meminfo; }
  mem_state() { grep -E "^(MemTotal|MemAvailable|SwapTotal|SwapFree)" /proc/meminfo; }
fi
{ echo "before: $(uptime)"; mem_state; } > $OUT/bench_1e8_${STAMP}_memory.txt
$TIME Rscript bench/bench_1e8.R "$PROG" "$N" "$STAMP" > $OUT/bench_1e8_${STAMP}_stdout.txt 2> $OUT/bench_1e8_${STAMP}_time.txt &
TPID=$!
sleep 2
RPID=$(pgrep -f "file=bench/bench_1e8.R" | head -1)
echo "R pid $RPID" >> "$WD"
while kill -0 "$TPID" 2>/dev/null; do
  FREE=$(free_pct)
  RSS=$(ps -o rss= -p "$RPID" 2>/dev/null | tr -d ' ')
  CUR=$(grep START "$PROG" | tail -1)
  LASTEND=$(grep -c END "$PROG"); NSTART=$(grep -c START "$PROG")
  NOW=$(date +%s)
  echo "$NOW free=${FREE}% rss_kb=${RSS} cur=[$CUR]" >> "$WD"
  if [ -n "$FREE" ] && [ "$FREE" -lt 5 ]; then echo "ABORT: free memory ${FREE}% < 5%" >> "$WD"; kill "$RPID"; fi
  if [ "$NSTART" -gt "$LASTEND" ]; then
    T0=$(echo "$CUR" | awk '{print $NF}')
    if [ $((NOW - T0)) -gt 300 ]; then echo "ABORT: cell over 300 s: $CUR" >> "$WD"; kill "$RPID"; fi
  fi
  sleep 2
done
{ echo "after: $(uptime)"; mem_state; } >> $OUT/bench_1e8_${STAMP}_memory.txt
echo finished
