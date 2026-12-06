#!/usr/bin/env zsh
# Reproduce: in search mode, pressing e (unbound) still triggers expect-accept
MODE=/tmp/opencode/ebug-mode
printf normal > "$MODE"
printf 'alpha\nbeta\ngamma\n' | II_FZF_MODE_FILE="$MODE" fzf --sync --layout=reverse --height=80% \
  --expect=enter,e,y \
  --bind="start:hide-input+unbind(enter,j,k,e,y,q,l,h,/)" \
  --bind="result:disable-search+rebind(enter,j,k,e,y,q,l,h,/)+unbind(result)" \
  --bind="/:show-input+enable-search+transform-footer(x)+unbind(j,k,e,y,q,l,h,/)" \
  --bind='esc:transform(if [ "$(cat "$II_FZF_MODE_FILE")" = search ]; then printf normal > "$II_FZF_MODE_FILE"; echo "clear-query+hide-input+disable-search+rebind(j,k,e,y,q,l,h,/)"; else echo abort; fi)' \
  --bind='j:down,k:up,e:accept,y:accept,q:abort' > /tmp/opencode/ebug-out.txt 2>&1
echo "rc=$?" >> /tmp/opencode/ebug-out.txt
