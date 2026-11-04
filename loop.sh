#!/usr/bin/env bash
# Run from the project root. Stops when the agent creates DONE.
# Xcode lives on a separate volume on this machine; point the tools at it
# without needing `sudo xcode-select`.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Volumes/Macintosh HD/Applications/Xcode.app/Contents/Developer}"

MAX=60; i=0
mkdir -p logs
while [ ! -f DONE ] && [ $i -lt $MAX ]; do
  i=$((i+1)); echo "=== Run $i ($(date '+%H:%M:%S')) ==="
  claude -p "$(cat PROMPT.md)" \
    --allowedTools "Read,Write,Edit,Glob,Grep,Bash(xcodebuild:*),Bash(xcrun:*),Bash(swift:*),Bash(git:*),Bash(mkdir:*),Bash(ls:*),Bash(cat:*),Bash(find:*),Bash(grep:*),Bash(plutil:*),Bash(sips:*),Bash(mv:*),Bash(cp:*),Bash(touch:*),Bash(head:*),Bash(tail:*),Bash(sed:*),Bash(python3:*)" \
    > "logs/run-$i.log" 2>&1 || { echo "claude exited non-zero; see logs/run-$i.log"; break; }
  tail -5 "logs/run-$i.log"
  git push -q origin HEAD 2>&1 || echo "push failed (continuing)"
done
[ -f DONE ] && echo "Finished. $(cat DONE)" || echo "Stopped after $i runs. Check PROGRESS.md"
