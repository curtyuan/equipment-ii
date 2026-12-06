#!/usr/bin/env zsh
# Drive fzf in a tmux pane. Usage: ebug-drive.zsh <script> <key> <delay> [key delay ...]
set -u
S=/tmp/opencode/ebug.sock
rm -f "$S" /tmp/opencode/ebug-out.txt /tmp/opencode/ebug-mode
tmux -f /dev/null -S "$S" new-session -d -s t -x 120 -y 40 'zsh -f' || exit 1

pane_text() { tmux -S "$S" capture-pane -p -t t:0.0; }
cmd="$1"; shift

tmux -S "$S" send-keys -t t:0.0 -- "$cmd" Enter
for _ in {1..50}; do
  pane_text | grep -q 'alpha' && break
  sleep 0.1
done

while (( $# >= 2 )); do
  tmux -S "$S" send-keys -t t:0.0 -- "$1"
  sleep "$2"
  echo "=== after key: $1 (mode=$(cat /tmp/opencode/ebug-mode 2>/dev/null)) ==="
  pane_text | tail -12
  shift 2
done

for _ in {1..30}; do
  [[ -s /tmp/opencode/ebug-out.txt ]] && break
  sleep 0.1
done
echo "=== fzf output (cat -A) ==="
if [[ -s /tmp/opencode/ebug-out.txt ]]; then cat -A /tmp/opencode/ebug-out.txt; else echo "(fzf still open)"; fi
echo "=== mode file ==="
cat /tmp/opencode/ebug-mode 2>/dev/null || echo "(missing)"
tmux -S "$S" kill-server 2>/dev/null
