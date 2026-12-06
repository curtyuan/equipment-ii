#!/usr/bin/env zsh
# Round-trip test for the ii ve edit flow (i and l keys), including the
# search-mode -> Esc -> i regression path. The selector loops after each save
# (footer "variable saved"); q closes it with rc=1.
set -u
root="${0:A:h:h}"
tmp_dir="$(mktemp -d)"
socket="${tmp_dir}/tmux.sock"
target='editest:0.0'
trap 'tmux -S "$socket" kill-server 2>/dev/null || true; command rm -rf -- "$tmp_dir"' EXIT

tmux -f /dev/null -S "$socket" new-session -d -s editest -x 100 -y 30 'zsh -f'
capture() { tmux -S "$socket" capture-pane -p -t "$target"; }
wait_for() {
  local expected="$1" output
  for _ in {1..100}; do
    output="$(capture)"
    [[ "$output" == *"$expected"* ]] && return
    sleep 0.1
  done
  print -u2 -- "TIMEOUT waiting for: $expected"
  print -u2 -- "$output"
  exit 1
}
clear_screen() { tmux -S "$socket" send-keys -t "$target" C-l; sleep 0.3; }
# Open the variable selector and wait until fzf is on screen.
open_vars() {
  local marker="$1"
  clear_screen
  tmux -S "$socket" send-keys -t "$target" -l "ii ve; print -r -- \"${marker}=\$?\""
  tmux -S "$socket" send-keys -t "$target" Enter
  wait_for 'i/l Edit'
  sleep 0.2
}
# Save the edited value, then close the (reopened) selector with q.
finish_edit() {
  local marker="$1"
  wait_for 'variable saved'
  tmux -S "$socket" send-keys -t "$target" q
  wait_for "${marker}=1"
}

prefix="cd ${(q)root} && export II_CONFIG_FILE=/dev/null II_TMUX_INTEGRATION=0 II_AUTO_DETECT_LHOST=0 && source ${(q)root}/src/zsh/ii.plugin.zsh"
tmux -S "$socket" send-keys -t "$target" -l "$prefix && ii s rhost=10.0.0.5 >/dev/null && print -r -- \"SETUP rc=\$?\""
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'SETUP rc=0'

# E1: edit via i key, full round trip.
open_vars E1_RC
tmux -S "$socket" send-keys -t "$target" i
wait_for 'rhost value>'
sleep 0.2
tmux -S "$socket" send-keys -t "$target" C-u
tmux -S "$socket" send-keys -t "$target" -l '192.168.77.5'
tmux -S "$socket" send-keys -t "$target" Enter
finish_edit E1_RC
clear_screen
tmux -S "$socket" send-keys -t "$target" -l 'print -r -- "VERIFY1 rhost=$rhost"'
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'VERIFY1 rhost=192.168.77.5'
env_val="$(tmux -S "$socket" show-environment ii_rhost 2>/dev/null)"
[[ "$env_val" == 'ii_rhost=192.168.77.5' ]] && print 'E1: ok (shell + tmux env updated)' \
  || print "E1: FAIL tmux env: $env_val"

# E2: edit via l key (same action).
open_vars E2_RC
tmux -S "$socket" send-keys -t "$target" l
wait_for 'rhost value>'
sleep 0.2
tmux -S "$socket" send-keys -t "$target" C-u
tmux -S "$socket" send-keys -t "$target" -l '172.16.9.9'
tmux -S "$socket" send-keys -t "$target" Enter
finish_edit E2_RC
clear_screen
tmux -S "$socket" send-keys -t "$target" -l 'print -r -- "VERIFY2 rhost=$rhost"'
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'VERIFY2 rhost=172.16.9.9'
env_val="$(tmux -S "$socket" show-environment ii_rhost 2>/dev/null)"
[[ "$env_val" == 'ii_rhost=172.16.9.9' ]] && print 'E2: ok (shell + tmux env updated)' \
  || print "E2: FAIL tmux env: $env_val"

# E3: regression - search mode, filter, Esc back to normal, then i edit.
open_vars E3_RC
tmux -S "$socket" send-keys -t "$target" /
wait_for 'Type Filter'
tmux -S "$socket" send-keys -t "$target" -l 'rhost'
sleep 0.3
tmux -S "$socket" send-keys -t "$target" Escape
wait_for 'i/l Edit'
sleep 0.2
tmux -S "$socket" send-keys -t "$target" i
wait_for 'rhost value>'
sleep 0.2
tmux -S "$socket" send-keys -t "$target" C-u
tmux -S "$socket" send-keys -t "$target" -l '198.51.100.7'
tmux -S "$socket" send-keys -t "$target" Enter
finish_edit E3_RC
clear_screen
tmux -S "$socket" send-keys -t "$target" -l 'print -r -- "VERIFY3 rhost=$rhost"'
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'VERIFY3 rhost=198.51.100.7'
env_val="$(tmux -S "$socket" show-environment ii_rhost 2>/dev/null)"
[[ "$env_val" == 'ii_rhost=198.51.100.7' ]] && print 'E3: ok (search->Esc->i round trip)' \
  || print "E3: FAIL tmux env: $env_val"

print '================ PANE ================'
capture | grep -v '^[[:space:]]*$' | tail -12
