#!/usr/bin/env zsh
# Raw fzf: filter to ZERO matches, Esc variant, then accept. Full pane capture.
variant="${1:-clear-query}"
MODE=/tmp/opencode/ebug-mode
printf normal > "$MODE"
case "$variant" in
  clear-query) esc_actions="clear-query+hide-input+disable-search+rebind(j,k,e,y,q,l,h,/)" ;;
  search-empty) esc_actions="search('')+hide-input+disable-search+rebind(j,k,e,y,q,l,h,/)" ;;
esac
printf 'alpha\nbeta\ngamma\n' | II_FZF_MODE_FILE="$MODE" fzf --sync --layout=reverse \
  --expect=enter \
  --bind="start:hide-input+unbind(enter,j,k,e,y,q,l,h,/)" \
  --bind="result:disable-search+rebind(enter,j,k,e,y,q,l,h,/)+unbind(result)" \
  --bind='/:execute-silent(printf search > "$II_FZF_MODE_FILE")+show-input+enable-search+transform-footer(x)+unbind(j,k,e,y,q,l,h,/)' \
  --bind="esc:transform(if [ \"\$(cat \$II_FZF_MODE_FILE)\" = search ]; then printf normal > \$II_FZF_MODE_FILE; echo \"$esc_actions\"; else echo abort; fi)" \
  --bind='j:down,k:up,e:execute-silent(printf exec > "$II_FZF_MODE_FILE")+accept,y:execute-silent(printf copy > "$II_FZF_MODE_FILE")+accept,q:abort' > /tmp/opencode/ebug-out.txt 2>&1
echo "rc=$?" >> /tmp/opencode/ebug-out.txt
