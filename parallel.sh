#!/usr/bin/env bash
# Orchestrates parallel feature loops in git worktrees and merges each into main.
#   core:      this checkout (agent-build)                    -> merged into main at DONE-core
#   compare, askai, shelf: worktrees branched from agent-build once core task 6 is done
#   purchased: worktree branched from main after shelf is merged
#   final:     runs in the main worktree after everything is merged; creates DONE
set -u
ROOT="$(cd "$(dirname "$0")" && pwd)"
WT="$(dirname "$ROOT")/label-reader-wt"
MAINWT="$WT/main"
LOGS="$ROOT/logs"; mkdir -p "$LOGS" "$WT"
LOCK="$WT/.merge.lock"
TOOLS="Read,Write,Edit,Glob,Grep,Bash(xcodebuild:*),Bash(xcrun:*),Bash(swift:*),Bash(git:*),Bash(mkdir:*),Bash(ls:*),Bash(cat:*),Bash(find:*),Bash(grep:*),Bash(plutil:*),Bash(mv:*),Bash(cp:*),Bash(touch:*),Bash(head:*),Bash(tail:*),Bash(sed:*),Bash(python3:*)"
say() { echo "[$(date +%T)] $*"; }
# wait until no agent run for this stream is still going (e.g. orphaned by a relaunch)
wait_idle() { while pgrep -f "claude -p # Workstream: $1" >/dev/null; do sleep 20; done; }
# bring loop/spec/tooling files in a worktree up to date with agent-build (agents don't edit these)
sync_infra() {
  local dir=$1
  git -C "$dir" checkout agent-build -- PROMPT.md loop.sh parallel.sh monitor.sh watch-loops.sh tools .gitignore 2>/dev/null
  git -C "$dir" diff --cached --quiet || git -C "$dir" commit -q -m "Sync loop/spec tooling from agent-build" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
}

runtime() { xcrun simctl list runtimes | grep "^iOS" | tail -1 | awk '{print $NF}'; }
mksims() { # suffix
  local rt; rt=$(runtime)
  for d in 16; do
    local name="iPhone $d $1"
    xcrun simctl list devices available | grep -q "$name (" ||
      xcrun simctl create "$name" "com.apple.CoreSimulator.SimDeviceType.iPhone-$d" "$rt" >/dev/null
  done
}

lock()   { until mkdir "$LOCK" 2>/dev/null; do sleep 20; done; }
unlock() { rmdir "$LOCK" 2>/dev/null; }

# merge <stream> <branch>: merge into main, let an agent fix conflicts/tests, push only if green
merge_stream() {
  local s=$1 br=$2
  lock
  say "merging $br into main"
  cd "$MAINWT" || { unlock; return 1; }
  local pre; pre=$(git rev-parse HEAD)
  git merge --no-ff --no-edit "$br" >"$LOGS/merge-$s.git.log" 2>&1
  rm -f "MERGE-OK-$s"
  claude -p "# Integration: merge $br into main
You are in the main worktree. \`git merge $br\` was just run (it may have conflicts; see
\`git status\`). Read PROMPT.md for the spec and its Workstreams section.
1. Resolve every conflict so BOTH sides keep working. Never drop features, code, or tests.
2. In PROGRESS.md, check off the tasks that PROGRESS-$s.md shows done (if that file exists),
   and add one Log line for this merge. Keep everything else.
3. Build and run all tests on 'iPhone 16 main' only (no iPhone 11 testing):
   xcodebuild -scheme LabelReader -destination 'platform=iOS Simulator,name=iPhone 16 main' -derivedDataPath build/DD build test
   Fix failures caused by the merge (small fixes only).
4. Commit (finish the merge commit, plus any fix commits).
5. Only if there are no conflicts left, everything builds with zero warnings, and all tests
   pass: create the file MERGE-OK-$s. Otherwise write what's wrong to
   MERGE-FAILED-$s.md and don't create MERGE-OK-$s.
Then shut the simulator down." --allowedTools "$TOOLS" >"$LOGS/merge-$s.log" 2>&1
  if [ -f "MERGE-OK-$s" ] && [ -z "$(git diff --name-only --diff-filter=U)" ]; then
    git push -q origin main && say "merged $br -> main and pushed"
    unlock; return 0
  fi
  say "MERGE OF $br FAILED - main reset to $pre; see $LOGS/merge-$s.log (needs human)"
  git merge --abort 2>/dev/null; git reset -q --hard "$pre"
  unlock; return 1
}

# feature <stream> <base>: worktree + sims + loop + merge
feature() {
  local s=$1 base=$2 dir="$WT/$1"
  [ -d "$dir" ] || git -C "$ROOT" worktree add -q "$dir" -b "feature/$s" "$base"
  mksims "$s"
  wait_idle "$s"; sync_infra "$dir"
  say "starting $s loop in $dir (from $base)"
  (cd "$dir" && ./loop.sh "$s") >"$LOGS/stream-$s.log" 2>&1 || { say "$s loop stopped without finishing; see $LOGS/stream-$s.log"; return 1; }
  merge_stream "$s" "feature/$s"
}

# ---- setup ----
mksims main
[ -d "$MAINWT" ] || git -C "$ROOT" worktree add -q "$MAINWT" main

# wait for any orphaned core run from the old loop to finish, then start core
while pgrep -f "claude -p # Mission" >/dev/null; do sleep 20; done
wait_idle core
git -C "$ROOT" push -q origin agent-build 2>/dev/null
say "starting core loop"
( cd "$ROOT" && ./loop.sh core >"$LOGS/stream-core.log" 2>&1 && merge_stream core agent-build ) &
CORE=$!

# features branch off once core has the result screen (task 6)
until grep -qE '^- \[x\] 6\.' "$ROOT/PROGRESS.md"; do sleep 60; done
BASE=$(git -C "$ROOT" rev-parse agent-build)
say "core milestone reached at $BASE; branching features"
feature compare "$BASE" & P1=$!
feature askai   "$BASE" & P2=$!
( feature shelf "$BASE" && { git -C "$MAINWT" pull -q 2>/dev/null; feature purchased main; } ) & P3=$!

ok=1
for p in $CORE $P1 $P2 $P3; do wait $p || ok=0; done
if [ $ok = 0 ]; then say "some streams or merges failed; not starting final. See logs/ and MERGE-FAILED-*.md"; exit 1; fi

say "ALL STREAMS MERGED into main ($(git -C "$MAINWT" rev-parse --short main))"
[ "${SKIP_FINAL:-0}" = 1 ] && exit 0
say "starting final verification on main"
( cd "$MAINWT" && ./loop.sh final ) >"$LOGS/stream-final.log" 2>&1 && git -C "$MAINWT" push -q origin main
[ -f "$MAINWT/DONE" ] && say "DONE: $(cat "$MAINWT/DONE")" || say "final stopped before DONE; see $LOGS/stream-final.log"
