#!/usr/bin/env bash
# Usage: ./monitor.sh [stream]   no arg = overview; stream = core|compare|askai|shelf|purchased|final
cd "$(dirname "$0")"
if [ -z "${1:-}" ]; then
  while true; do
    clear; date +%T
    echo "== orchestrator"; tail -8 logs/parallel.log 2>/dev/null
    echo; echo "== tasks done (core PROGRESS.md)"; grep -cE '^- \[x\]' PROGRESS.md; grep -E '^- \[ \]' PROGRESS.md | head -3 | cut -c1-70
    for s in compare askai shelf purchased; do
      f=../label-reader-wt/$s/PROGRESS-$s.md
      [ -f "$f" ] && echo "  $s: $(grep -cE '^- \[x\]' "$f") done / $(grep -cE '^- \[' "$f") tasks"
    done
    echo; echo "== recent commits"; git log --all --oneline -6 --format='%h %<(18,trunc)%D %s' | cut -c1-100
    echo; echo "== booted sims"; xcrun simctl list devices booted | grep iPhone
    sleep 15
  done
fi
S=$1; L=logs/$S-live.log
[ "$S" = final ] && L=../label-reader-wt/main/logs/final-live.log
[ "$S" != core ] && [ "$S" != final ] && L=../label-reader-wt/$S/logs/$S-live.log
echo "waiting for $L ..."; until [ -e "$L" ]; do sleep 5; done
exec tail -F "$L"
