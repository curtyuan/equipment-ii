#!/usr/bin/env zsh
# Production-style esc binding (actions via variable). Tests zero-match Esc restore.
# Usage: ebug-prod.zsh <clear-query|transform-search>
variant="${1:-clear-query}"
MODE=/tmp/opencode/ebug-mode
printf normal > "$MODE"
case "$variant" in
  clear-query)      esc_actions="clear-query+hide-input+disable-search+rebind(j,k,e,y,q,l,h,/)" ;;
  transform-search) esc_actions="transform-search(true)+hide-input+disable-search+rebind(j,k,e,y,q,l,h,/)" ;;
esac
printf 'alpha\nbeta\ngamma\n' | II_FZF_MODE_FILE="$MODE" \
  II_FZF_ESC_NORMAL_ACTIONS="$esc_actions" \
  fzf --sync --layout=reverse \
  --expect=enter \
  --bind="start:hide-input+unbind(enter,j,k,e,y,q,l,h,/)" \
  --bind="result:disable-search+rebind(enter,j,k,e,y,q,l,h,/)+unbind(result)" \
  --bind='/:execute-silent(printf search > "$II_FZF_MODE_FILE")+show-input+enable-search+transform-footer(x)+unbind(j,k,e,y,q,l,h,/)' \
  --bind='esc:transform(if [ "$(cat "$II_FZF_MODE_FILE")" = search ]; then printf normal > "$II_FZF_MODE_FILE"; printf %s "$II_FZF_ESC_NORMAL_ACTIONS"; else printf abort; fi)' \
  --bind='j:down,k:up,e:execute-silent(printf exec > "$II_FZF_MODE_FILE")+accept' > /tmp/opencode/ebug-out.txt 2>&1
echo "rc=$?" >> /tmp/opencode/ebug-out.txt
