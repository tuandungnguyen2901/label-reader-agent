#!/usr/bin/env bash
# Single build loop. Run from the project root. Stops when DONE appears, or after MAX runs.
# Live log of the current run: logs/live.log
MAX="${MAX:-60}"; i=$(ls logs/run-*.log 2>/dev/null | sed -E 's/.*run-([0-9]+)\.log/\1/' | sort -n | tail -1); i=${i:-0}; n=0
mkdir -p logs
while [ ! -f DONE ] && [ $n -lt $MAX ]; do
  i=$((i+1)); n=$((n+1)); echo "=== Run $i ($(date '+%H:%M:%S')) ==="
  : > "logs/run-$i.log"; ln -sf "run-$i.log" logs/live.log
  claude -p "$(cat PROMPT.md)" --output-format stream-json --verbose < /dev/null \
    --allowedTools "Read,Write,Edit,Glob,Grep,Bash(xcodebuild:*),Bash(xcrun:*),Bash(swift:*),Bash(git:*),Bash(mkdir:*),Bash(ls:*),Bash(cat:*),Bash(find:*),Bash(grep:*),Bash(plutil:*),Bash(sips:*),Bash(mv:*),Bash(cp:*),Bash(touch:*),Bash(head:*),Bash(tail:*),Bash(sed:*),Bash(python3:*)" \
    2>&1 | python3 tools/fmt_stream.py > "logs/run-$i.log"
  [ "${PIPESTATUS[0]}" = 0 ] || { echo "claude exited non-zero; see logs/run-$i.log"; break; }
  tail -3 "logs/run-$i.log"
  git push -q origin HEAD 2>&1 || echo "push failed (continuing)"
done
[ -f DONE ] && echo "Finished. $(head -3 DONE)" || { echo "Stopped after $n runs. Check PROGRESS.md"; exit 1; }
