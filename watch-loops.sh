#!/usr/bin/env bash
# Opens a tmux session "loops": overview + one pane per workstream (read-only monitors).
# Detach with Ctrl-b d; reattach with: tmux attach -t loops. Closing panes doesn't stop the loops.
TMUX_BIN="$(cd "$(dirname "$0")" && pwd)/tools/tmux"; tmux() { "$TMUX_BIN" "$@"; }
cd "$(dirname "$0")"
tmux has-session -t loops 2>/dev/null && exec "$TMUX_BIN" attach -t loops
tmux new-session -d -s loops -n loops "./monitor.sh"
tmux split-window -t loops -h "./monitor.sh core"
tmux split-window -t loops -v "./monitor.sh compare"
tmux select-pane  -t loops:0.0
tmux split-window -t loops -v "./monitor.sh askai"
tmux select-pane  -t loops:0.2
tmux split-window -t loops -v "./monitor.sh shelf"
tmux split-window -t loops -v "./monitor.sh purchased"
tmux select-layout -t loops tiled
tmux set -t loops pane-border-status top
tmux set -t loops pane-border-format " #{pane_index}: #{pane_current_command} #{?pane_active,(active),} "
tmux set -t loops mouse on
exec "$TMUX_BIN" attach -t loops
