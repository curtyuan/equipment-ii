#!/usr/bin/env zsh
# Manual drive of real `ii ve`: Test A = l from normal; Test B = / y Esc l.
set -u
root="${0:A:h:h}"
tmp_dir="$(mktemp -d)"
socket="${tmp_dir}/tmux.sock"
target='dbg:0.0'
trap 'tmux -S "$socket" kill-server 2>/dev/null || true; command rm -rf -- "$tmp_dir"' EXIT

mkdir -p "${tmp_dir}/payloads/shell"
print -r -- 'echo $rhost' >"${tmp_dir}/payloads/shell/ordinary"
tmux -f /dev/null -S "$socket" new-session -d -s dbg -x 100 -y 30 'zsh -f'

capture() { tmux -S "$socket" capture-pane -p -t "$target"; }
show() { capture | grep -v '^[[:space:]]*$' | tail -8; }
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

prefix="cd ${(q)root} && export II_CONFIG_FILE=/dev/null II_TMUX_INTEGRATION=0 II_AUTO_DETECT_LHOST=0 II_PAYLOAD_DIR=${(q)tmp_dir}/payloads && source ${(q)root}/src/zsh/ii.plugin.zsh"

print -r -- '===== TEST A: l directly from normal mode ====='
tmux -S "$socket" send-keys -t "$target" -l "$prefix && ii s rhost=example >/dev/null && ii ve; print -r -- A_DONE rc=\$?"
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'j/k Move  / Search  i/l Edit'
tmux -S "$socket" send-keys -t "$target" l
sleep 0.8
print -r -- '--- pane after l (expect: rhost value> ) ---'
show
# finish the edit if prompt is up, else clean up
tmux -S "$socket" send-keys -t "$target" -l edited-a
tmux -S "$socket" send-keys -t "$target" Enter
sleep 0.5
tmux -S "$socket" send-keys -t "$target" h
wait_for 'A_DONE'
print -r -- '--- pane after A ---'
show

print -r -- '===== TEST B: / y Esc l ====='
tmux -S "$socket" send-keys -t "$target" -l 'print -r -- B_START; ii ve; print -r -- B_DONE rc=$?'
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'B_START'
# Test A left no fzf UI on screen, so the footer text is unique to this instance.
wait_for 'j/k Move  / Search  i/l Edit'
tmux -S "$socket" send-keys -t "$target" /
wait_for 'Type Filter  Esc Normal'
tmux -S "$socket" send-keys -t "$target" y
sleep 0.5
print -r -- '--- pane after y (expect: 0/21) ---'
show
tmux -S "$socket" send-keys -t "$target" Escape
wait_for 'j/k Move  / Search  i/l Edit'
tmux -S "$socket" send-keys -t "$target" l
sleep 0.8
print -r -- '--- pane after l (expect: rhost value> ) ---'
show
