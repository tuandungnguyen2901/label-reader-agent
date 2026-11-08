#!/usr/bin/env bash
# Test-and-fix loop, same pattern as loop.sh. Run after a parallel agent finishes:
#   AREA=scan RUNNING="result tabs onboarding" ./test-loop.sh
# Stops on logs/TESTS_GREEN-<area> or logs/TESTS_BLOCKED-<area>, or after MAX runs. Never commits.
set -u
cd "$(dirname "$0")"
AREA="${AREA:?set AREA}"; RUNNING="${RUNNING:-none}"; MAX="${MAX:-5}"
GREEN="logs/TESTS_GREEN-$AREA"; BLOCKED="logs/TESTS_BLOCKED-$AREA"
mkdir -p logs

# One loop at a time: the next one waits for the lock.
until mkdir logs/.test-loop.lock 2>/dev/null; do sleep 20; done
trap 'rmdir logs/.test-loop.lock' EXIT

# Own simulator, so we never collide with the agents' or the user's iPhone 17.
SIM_ID=$(xcrun simctl list devices available | grep "LR-Loop (" | head -1 | grep -oE '[0-9A-F-]{36}')
[ -n "$SIM_ID" ] || SIM_ID=$(xcrun simctl create "LR-Loop" "iPhone 17")
xcrun simctl boot "$SIM_ID" 2>/dev/null; xcrun simctl bootstatus "$SIM_ID" -b > /dev/null

n=0
while [ ! -f "$GREEN" ] && [ ! -f "$BLOCKED" ] && [ $n -lt "$MAX" ]; do
  n=$((n+1)); log="logs/test-$AREA-$n.log"; echo "=== $AREA test run $n ($(date '+%H:%M:%S')) ==="
  : > "$log"; ln -sf "$(basename "$log")" logs/test-live.log
  prompt="$(cat TEST_PROMPT.md)

# This run
- Area that just finished: $AREA
- Areas still running (don't edit their files): $RUNNING
- SIM_ID: $SIM_ID
- Green marker file: $GREEN
- Blocked marker file: $BLOCKED"
  claude -p "$prompt" --output-format stream-json --verbose < /dev/null \
    --allowedTools "Read,Write,Edit,Glob,Grep,Bash(xcodebuild:*),Bash(xcrun:*),Bash(swift:*),Bash(git status:*),Bash(git diff:*),Bash(npm:*),Bash(npx tsc:*),Bash(mkdir:*),Bash(ls:*),Bash(cat:*),Bash(find:*),Bash(grep:*),Bash(head:*),Bash(tail:*),Bash(sed:*),Bash(python3:*),Bash(touch:*),Bash(cd:*)" \
    2>&1 | python3 tools/fmt_stream.py > "$log"
  [ "${PIPESTATUS[0]}" = 0 ] || { echo "claude exited non-zero; see $log"; break; }
  tail -3 "$log"
done
if [ -f "$GREEN" ]; then echo "GREEN: $(cat "$GREEN")"
elif [ -f "$BLOCKED" ]; then echo "BLOCKED: $(cat "$BLOCKED")"; exit 2
else echo "Stopped after $n runs. See TEST_PROGRESS.md"; exit 1; fi
