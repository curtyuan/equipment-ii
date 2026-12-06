#!/usr/bin/env zsh
# Verify the new tools/ad payloads end-to-end through real `ii p`:
# render (T1), execute with stubbed nxc/evil-winrm (T2-T4), shell side effects (T5), i key (T6).
# Wait markers carry a value (e.g. T1_RC=0) so they never match the echoed command line,
# which contains the literal $? instead.
set -u
root="${0:A:h:h}"
tmp_dir="$(mktemp -d)"
socket="${tmp_dir}/tmux.sock"
target='adtest:0.0'
trap 'tmux -S "$socket" kill-server 2>/dev/null || true; command rm -rf -- "$tmp_dir"' EXIT

mkdir -p "${tmp_dir}/bin"
for tool in nxc evil-winrm; do
  print -rl -- '#!/usr/bin/env sh' "printf '%s\n' \"\$@\" > \"${tmp_dir}/${tool}.args\"" \
    >"${tmp_dir}/bin/${tool}"
  chmod +x "${tmp_dir}/bin/${tool}"
done
# Editor stub: records the opened path without touching the repo file.
print -rl -- '#!/usr/bin/env sh' "printf '%s\n' \"\$1\" > \"${tmp_dir}/editor.args\"" \
  >"${tmp_dir}/bin/stub-editor"
chmod +x "${tmp_dir}/bin/stub-editor"

tmux -f /dev/null -S "$socket" new-session -d -s adtest -x 100 -y 30 'zsh -f'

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
# Wait for either confirm prompt (unresolved vars change which one appears).
wait_confirm() {
  local output
  for _ in {1..100}; do
    output="$(capture)"
    [[ "$output" == *'Execute this payload'* || "$output" == *'Execute anyway'* ]] && return
    sleep 0.1
  done
  print -u2 -- "TIMEOUT waiting for confirm prompt"
  print -u2 -- "$output"
  exit 1
}
# Open the selector and wait until fzf is actually on screen.
open_selector() {
  local command="$1"
  clear_screen
  tmux -S "$socket" send-keys -t "$target" -l "$command"
  tmux -S "$socket" send-keys -t "$target" Enter
  wait_for 'Enter render'
  sleep 0.2
}

prefix="cd ${(q)root} && export PATH=${(q)tmp_dir}/bin:\$PATH II_CONFIG_FILE=/dev/null II_TMUX_INTEGRATION=0 II_AUTO_DETECT_LHOST=0 II_PAYLOAD_DIR=${(q)root}/payloads II_PAYLOAD_EDITOR=stub-editor && source ${(q)root}/src/zsh/ii.plugin.zsh"
tmux -S "$socket" send-keys -t "$target" -l "$prefix && ii s rhost=10.0.0.5 >/dev/null && ii s user1=administrator >/dev/null && ii s pass1='P@ss123' >/dev/null && print -r -- \"SETUP rc=\$?\""
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'SETUP rc=0'

# T1: render mode. Accept with Enter; rendered text is printed, no confirm prompt.
open_selector 'ii p nxc-smb; print -r -- "T1_RC=$?"'
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'T1_RC=0'
sleep 0.3
capture | grep -v '^[[:space:]]*$' >"${tmp_dir}/t1-pane.txt"

# T2: execute nxc-smb-login-test (only $rhost lowercase -> plain confirm prompt).
open_selector 'ii pe nxc-smb; print -r -- "T2_RC=$?"'
tmux -S "$socket" send-keys -t "$target" Enter
wait_confirm
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'T2_RC=0'
cp "${tmp_dir}/nxc.args" "${tmp_dir}/t2-nxc.args" 2>/dev/null || print '(T2: nxc not called)'

# T3: execute nxc-spider-plus ($tuser/$tpass unresolved at render -> "Execute anyway?").
open_selector 'ii pe spider; print -r -- "T3_RC=$?"'
tmux -S "$socket" send-keys -t "$target" Enter
wait_confirm
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'T3_RC=0'
cp "${tmp_dir}/nxc.args" "${tmp_dir}/t3-nxc.args" 2>/dev/null || print '(T3: nxc not called)'

# T4: execute evil-winrm (same unresolved path).
open_selector 'ii pe evil; print -r -- "T4_RC=$?"'
tmux -S "$socket" send-keys -t "$target" Enter
wait_confirm
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'T4_RC=0'
cp "${tmp_dir}/evil-winrm.args" "${tmp_dir}/t4-ewr.args" 2>/dev/null || print '(T4: evil-winrm not called)'

# T5: shell side effects - tuser/tpass must be set from slot 1 after execution.
clear_screen
tmux -S "$socket" send-keys -t "$target" -l 'print -r -- "T5_SHELL tuser=$tuser tpass=$tpass"'
tmux -S "$socket" send-keys -t "$target" Enter
wait_for 'T5_SHELL tuser=administrator tpass=P@ss123'

# T6: i opens $EDITOR (stub) on the selected payload; selector reopens after quit.
open_selector 'ii p nxc-smb; print -r -- "T6_RC=$?"'
tmux -S "$socket" send-keys -t "$target" i
wait_for 'edited script/tools/ad/nxc-smb-login-test'
if grep -q 'script/tools/ad/nxc-smb-login-test' "${tmp_dir}/editor.args"; then print 'T6: ok - editor opened on selected payload'
else print "T6: FAIL - editor got: $(cat "${tmp_dir}/editor.args" 2>/dev/null)"; fi
tmux -S "$socket" send-keys -t "$target" q
wait_for 'T6_RC=1'

print '================ T1 rendered pane ==========='
cat "${tmp_dir}/t1-pane.txt" 2>/dev/null || print '(none)'
print '================ PANE ================'
capture | grep -v '^[[:space:]]*$' | tail -40
print '================ T2 nxc args ==============='
cat "${tmp_dir}/t2-nxc.args" 2>/dev/null || print '(none)'
print '================ T3 nxc args ==============='
cat "${tmp_dir}/t3-nxc.args" 2>/dev/null || print '(none)'
print '================ T4 evil-winrm args ========='
cat "${tmp_dir}/t4-ewr.args" 2>/dev/null || print '(none)'
