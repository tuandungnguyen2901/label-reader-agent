#!/usr/bin/env bash
# Run from the project root. Stops when the agent creates DONE.
MAX=60; i=0
while [ ! -f DONE ] && [ $i -lt $MAX ]; do
  i=$((i+1)); echo "=== Run $i ==="
  claude -p "$(cat PROMPT.md)" \
    --allowedTools "Read,Write,Edit,Bash(xcodebuild:*),Bash(xcrun:*),Bash(swift:*),Bash(git:*)" \
    || break
done
[ -f DONE ] && echo "Finished. $(cat DONE)" || echo "Stopped after $i runs. Check PROGRESS.md"
