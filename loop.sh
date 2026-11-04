#!/usr/bin/env bash
# Usage: ./loop.sh [stream]   stream = core (default) | compare | askai | shelf | purchased | final
# Run from the worktree root. Stops when the stream's done file appears, or after MAX runs.
STREAM="${1:-core}"
MAX="${MAX:-60}"; i=0
case "$STREAM" in
  core)  DONEFILE=DONE-core; SIM16="iPhone 16"; SIM11="iPhone 11" ;;
  final) DONEFILE=DONE;      SIM16="iPhone 16"; SIM11="iPhone 11" ;;
  *)     DONEFILE="DONE-$STREAM"; SIM16="iPhone 16 $STREAM"; SIM11="iPhone 11 $STREAM" ;;
esac
HEADER="# Workstream: $STREAM
You are the \"$STREAM\" workstream (see the Workstreams section). Use simulators
'$SIM16' (main) and '$SIM11' (oldest) in place of 'iPhone 16' / 'iPhone 11' in every
xcodebuild command. When all of this stream's tasks are done and verified, create the
file $DONEFILE.
"
mkdir -p logs
while [ ! -f "$DONEFILE" ] && [ $i -lt $MAX ]; do
  i=$((i+1)); echo "=== [$STREAM] Run $i ($(date '+%H:%M:%S')) ==="
  : > "logs/$STREAM-run-$i.log"; ln -sf "$STREAM-run-$i.log" "logs/$STREAM-live.log"
  claude -p "$HEADER
$(cat PROMPT.md)" --output-format stream-json --verbose < /dev/null \
    --allowedTools "Read,Write,Edit,Glob,Grep,Bash(xcodebuild:*),Bash(xcrun:*),Bash(swift:*),Bash(git:*),Bash(mkdir:*),Bash(ls:*),Bash(cat:*),Bash(find:*),Bash(grep:*),Bash(plutil:*),Bash(sips:*),Bash(mv:*),Bash(cp:*),Bash(touch:*),Bash(head:*),Bash(tail:*),Bash(sed:*),Bash(python3:*)" \
    2>&1 | python3 tools/fmt_stream.py > "logs/$STREAM-run-$i.log"
  [ "${PIPESTATUS[0]}" = 0 ] || { echo "[$STREAM] claude exited non-zero; see logs/$STREAM-run-$i.log"; break; }
  tail -3 "logs/$STREAM-run-$i.log"
  git push -q origin HEAD 2>&1 || echo "[$STREAM] push failed (continuing)"
done
[ -f "$DONEFILE" ] && echo "[$STREAM] finished: $(head -3 "$DONEFILE")" || { echo "[$STREAM] stopped after $i runs"; exit 1; }
