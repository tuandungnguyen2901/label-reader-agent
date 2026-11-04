#!/usr/bin/env bash
# Usage: ./monitor.sh        overview (refreshes every 15 s)
#        ./monitor.sh live   follow the current run's live log
cd "$(dirname "$0")"
if [ "${1:-}" = live ]; then
  while true; do
    clear; L=$(ls -t logs/run-*.log 2>/dev/null | head -1)
    if [ -z "$L" ]; then echo "no run yet"; else echo "$(basename "$L")"; tail -n $(( $(tput lines) - 2 )) "$L" | cut -c1-$(tput cols); fi
    sleep 5
  done
fi
while true; do
  clear; date +%T
  echo "== tasks: $(grep -cE '^- \[x\]' PROGRESS.md) done / $(grep -cE '^- \[' PROGRESS.md)"
  grep -E '^- \[ \]' PROGRESS.md | head -4 | cut -c1-$(tput cols)
  echo; echo "== recent commits"; git log --oneline -6 | cut -c1-$(tput cols)
  echo; echo "== blocked"; sed -n '/## Blocked/,$p' PROGRESS.md | tail -n +2 | head -4 | cut -c1-$(tput cols)
  echo; echo "== simulators"; xcrun simctl list devices booted | grep iPhone
  [ -f DONE ] && { echo; echo "== DONE"; cat DONE; }
  sleep 15
done
