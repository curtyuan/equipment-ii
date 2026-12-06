#!/usr/bin/env zsh
# Parse-only test in a real TTY (tmux pane). Exited rc=2 = bind parse error; alive after ~1.5s = OK.
echoed="$1"
S=/tmp/opencode/ebug.sock
rm -f "$S" /tmp/opencode/parse-rc

# Build the exact esc binding string fzf must receive (literal $(cat ...) for runtime expansion).
esc_bind="esc:transform(if [ \"\$(cat \$II_FZF_MODE_FILE)\" = search ]; then printf normal > \$II_FZF_MODE_FILE; echo \"$echoed\"; else echo abort; fi)"
print -r -- "$esc_bind" > /tmp/opencode/esc-bind.txt

cat > /tmp/opencode/parse-run.zsh <<'EOF'
#!/usr/bin/env zsh
MODE=/tmp/opencode/ebug-mode
printf normal > "$MODE"
ESC_BIND="$(</tmp/opencode/esc-bind.txt)"
printf 'alpha\nbeta\ngamma\n' | II_FZF_MODE_FILE="$MODE" fzf --sync --layout=reverse \
  --expect=enter \
  --bind="start:hide-input+unbind(enter,j,k,e,y,q,l,h,/)" \
  --bind="result:disable-search+rebind(enter,j,k,e,y,q,l,h,/)+unbind(result)" \
  --bind='/:execute-silent(printf search > "$II_FZF_MODE_FILE")+show-input+enable-search+transform-footer(x)+unbind(j,k,e,y,q,l,h,/)' \
  --bind="$ESC_BIND" \
  --bind='j:down,k:up' >/dev/null 2>&1
print -r -- "$?" > /tmp/opencode/parse-rc
EOF

tmux -f /dev/null -S "$S" new-session -d -s t -x 80 -y 24 'zsh -f' || exit 1
tmux -S "$S" send-keys -t t:0.0 'zsh /tmp/opencode/parse-run.zsh' Enter
for _ in {1..30}; do [[ -f /tmp/opencode/parse-rc ]] && break; sleep 0.1; done
if [[ -f /tmp/opencode/parse-rc ]]; then
  print -r -- "EXITED rc=$(< /tmp/opencode/parse-rc) : $echoed"
else
  print -r -- "ALIVE (parse OK)          : $echoed"
fi
tmux -S "$S" kill-server 2>/dev/null
