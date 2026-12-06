#!/usr/bin/env zsh
# Minimal: does clear-query restore a zero-match list? Accept via ENTER (not e).
MODE=/tmp/opencode/ebug-mode
printf normal > "$MODE"
printf 'alpha\nbeta\ngamma\n' | II_FZF_MODE_FILE="$MODE" fzf --sync --layout=reverse \
  --expect=enter \
  --bind="start:hide-input+unbind(enter,j,k,e,y,q,l,h,/)" \
  --bind="result:disable-search+rebind(enter,j,k,e,y,q,l,h,/)+unbind(result)" \
  --bind='/:execute-silent(printf search > "$II_FZF_MODE_FILE")+show-input+enable-search+transform-footer(x)+unbind(j,k,e,y,q,l,h,/)' \
  --bind='esc:transform(if [ "$(cat "$II_FZF_MODE_FILE")" = search ]; then printf normal > "$II_FZF_MODE_FILE"; echo "clear-query+hide-input+disable-search+rebind(j,k,e,y,q,l,h,/)"; else echo abort; fi)' \
  --bind='j:down,k:up' > /tmp/opencode/ebug-out.txt 2>&1
echo "rc=$?" >> /tmp/opencode/ebug-out.txt
