#!/usr/bin/env bash
# tmux session "loops": overview (left) + live log of the current run (right).
# Detach: Ctrl-b d. Reattach: ./watch-loops.sh. Closing panes doesn't stop the loop.
TMUX_BIN="$(cd "$(dirname "$0")" && pwd)/tools/tmux"; tmux() { "$TMUX_BIN" "$@"; }
cd "$(dirname "$0")"
tmux kill-session -t loops 2>/dev/null
tmux new-session -d -s loops -n loop "./monitor.sh"
tmux split-window -t loops -h -p 62 "./monitor.sh live"
tmux set -t loops mouse on
exec "$TMUX_BIN" attach -t loops
