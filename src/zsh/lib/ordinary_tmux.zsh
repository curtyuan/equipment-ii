# Zsh-owned tmux command alias installation and status.

typeset -g II_TMUX_INTEGRATION_SCHEMA=4
typeset -g II_TMUX_INTEGRATION_MARKER='@ii_integration_marker'
typeset -g II_TMUX_INTEGRATION_NOTICE='@ii_integration_conflict_notice'
typeset -g II_TMUX_SHORTCUT_TABLE='ii-shortcuts'

# Resolve the configured shortcut leader key (default u). A single key name;
# spaces are rejected because list-keys parsing is field-based.
ii_zsh_tmux_leader_key() {
  local key="${II_TMUX_LEADER_KEY:-u}"
  [[ -n "$key" && " ${key} " != *"  "* ]] || return 1
  print -r -- "$key"
}

# display-popup does not format-expand its command arguments (only -d and -T),
# so the helper path is passed bare and resolves its own origin at runtime.
# The alias value is stored raw and parsed when used; tmux appends prompt
# arguments after the alias name, letting ':ii' default to execute and
# ':ii pic' copy.
ii_zsh_tmux_alias_command() {
  local version=unknown
  [[ -r "${II_ROOT}/VERSION" ]] && version="$(<"${II_ROOT}/VERSION")"
  print -r -- "ii=display-popup -EE -T 'ii payload ${version}' -w 90% -h 90% -d '#{pane_current_path}' ${(q)II_ZSH_ROOT}/script/ii-tmux-popup"
}

ii_zsh_tmux_leader_command() {
  print -r -- 'switch-client -T ii-shortcuts'
}

# list-keys renders bound commands with options sorted by option character and
# double-quoted special arguments; this is the exact expected rendering.
ii_zsh_tmux_shortcut_command() {
  local version=unknown mode="$1" title
  [[ -r "${II_ROOT}/VERSION" ]] && version="$(<"${II_ROOT}/VERSION")"
  case "$mode" in
    pic) title='ii pic' ;;
    pie) title='ii pie' ;;
    *) return 1 ;;
  esac
  print -r -- "display-popup -EE -T \"${title} ${version}\" -d \"#{pane_current_path}\" -h \"90%\" -w \"90%\" ${II_ZSH_ROOT}/script/ii-tmux-popup ${mode}"
}

# Resolve the originating pane and session from the popup process's own tmux
# context. display-popup spawns without a client, so session comes from $TMUX
# (socket,pid,session-number) and the pane is the active window's active pane.
ii_zsh_tmux_resolve_origin() {
  local session target
  [[ -n "${TMUX:-}" ]] || return 1
  session="\$${TMUX##*,}"
  target="$(tmux display-message -p -t "${session}:." '#{pane_id}' 2>/dev/null)"
  [[ "$target" == %<-> ]] || return 1
  II_TMUX_RESOLVED_TARGET="$target"
  II_TMUX_RESOLVED_SESSION="$session"
}

# Print the command bound to a key in a tmux key table (list-keys rendering),
# or nothing when the key is unbound.
ii_zsh_tmux_table_binding() {
  local table="$1" key="$2"
  tmux list-keys -T "$table" 2>/dev/null | awk -v k="$key" '$4 == k { out = ""; for (i = 5; i <= NF; i++) out = out (i > 5 ? " " : "") $i; print out }'
}

ii_zsh_tmux_scan_aliases() {
  local alias_line option alias_value alias_index alias_name
  typeset -gA II_TMUX_ALIAS_VALUES=()
  typeset -gA II_TMUX_ALIAS_INDEX=()
  while IFS= read -r alias_line; do
    [[ "$alias_line" == command-alias\[*\]\ * ]] || continue
    option="${alias_line%% *}"
    alias_value="${(Q)${alias_line#* }}"
    alias_index="${${option#command-alias\[}%\]}"
    alias_name="${alias_value%%=*}"
    II_TMUX_ALIAS_VALUES[$alias_index]="$alias_value"
    [[ -n "$alias_name" && -z "${II_TMUX_ALIAS_INDEX[$alias_name]:-}" ]] && II_TMUX_ALIAS_INDEX[$alias_name]="$alias_index"
  done < <(tmux show-options -s command-alias 2>/dev/null)
}

ii_zsh_tmux_marker_field() {
  local marker="$1" wanted="$2" field
  for field in ${(z)marker}; do
    [[ "$field" == "$wanted"=* ]] && { print -r -- "${field#*=}"; return; }
  done
  return 1
}

ii_zsh_tmux_owned_alias() {
  [[ "$1" == ii=display-popup* && "$1" == *(__tmux_popup|ii-tmux-input|ii-tmux-pice)* ]]
}

ii_zsh_tmux_owned_leader_binding() {
  [[ "$1" == 'switch-client -T ii-shortcuts' ]]
}

ii_zsh_tmux_owned_shortcut_binding() {
  [[ "$1" == display-popup* && "$1" == *ii-tmux-popup* ]]
}

ii_zsh_tmux_free_alias_index() {
  local -i alias_index=100
  while [[ -n "${II_TMUX_ALIAS_VALUES[$alias_index]:-}" ]]; do (( ++alias_index )); done
  print -r -- "$alias_index"
}

# One notice per (schema, helper, item) state; both lines print only when the
# cached notice changes.
ii_zsh_tmux_conflict_notice() {
  local item="$1" message notice
  case "$item" in
    alias) message="ii: tmux command alias 'ii' is already defined; ii popup alias was not installed" ;;
    leader) message="ii: tmux prefix key '${II_TMUX_LEADER_KEY:-u}' is already bound; ii shortcut leader was not installed" ;;
    shortcuts) message="ii: tmux key table 'ii-shortcuts' has foreign bindings; ii shortcut keys were not installed" ;;
  esac
  notice="version=${II_TMUX_INTEGRATION_SCHEMA} helper=${II_ZSH_ROOT}/script/ii-tmux-popup item=${item}"
  if [[ "$(tmux show-option -gqv "$II_TMUX_INTEGRATION_NOTICE" 2>/dev/null)" != "$notice" ]]; then
    print -u2 -- "$message"
    print -u2 -- 'ii: set II_TMUX_INTEGRATION_FORCE=1 to replace it, or II_TMUX_INTEGRATION=0 to silence this notice'
    tmux set-option -gq "$II_TMUX_INTEGRATION_NOTICE" "$notice" 2>/dev/null || true
  fi
}

ii_zsh_tmux_finish_install() {
  local binding session
  binding="$(tmux list-keys -T prefix : 2>/dev/null)"
  if [[ "$binding" == *'if-shell -F "##{==:%1,ii pice}"'* && "$binding" == *ii-tmux-pice* ]]; then
    tmux bind-key -T prefix : command-prompt || return
  fi
  tmux set-option -gu @ii_colon_binding 2>/dev/null || true
  tmux set-option -gu @ii_colon_binding_saved 2>/dev/null || true
  for session in ${(f)"$(tmux list-sessions -F '#{session_id}' 2>/dev/null)"}; do
    tmux set-option -qu -t "$session" @ii_dispatch_enabled 2>/dev/null || true
  done
}

ii_zsh_tmux_install_alias() {
  local alias_index="$1" alias_command
  alias_command="$(ii_zsh_tmux_alias_command)"
  tmux set-option -s "command-alias[$alias_index]" "$alias_command" || return
  tmux set-option -gu "$II_TMUX_INTEGRATION_NOTICE" 2>/dev/null || true
}

# Bind p/e in the shortcut table. Returns 1 when a key holds a foreign binding
# and force is off; 0 otherwise (including the no-op case).
ii_zsh_tmux_install_shortcuts() {
  local shortcut_key expected_shortcut current_shortcut
  for shortcut_key in p e; do
    if [[ "$shortcut_key" == p ]]; then expected_shortcut="$(ii_zsh_tmux_shortcut_command pic)"
    else expected_shortcut="$(ii_zsh_tmux_shortcut_command pie)"; fi
    current_shortcut="$(ii_zsh_tmux_table_binding "$II_TMUX_SHORTCUT_TABLE" "$shortcut_key")"
    [[ "$current_shortcut" == "$expected_shortcut" ]] && continue
    if [[ -n "$current_shortcut" ]] && ! ii_zsh_tmux_owned_shortcut_binding "$current_shortcut" \
        && [[ "${II_TMUX_INTEGRATION_FORCE:-0}" != 1 ]]; then return 1; fi
    eval "tmux bind-key -T $II_TMUX_SHORTCUT_TABLE $shortcut_key $expected_shortcut" || return 1
  done
}

ii_zsh_tmux_ensure() {
  [[ -n "${TMUX:-}" && "${II_TMUX_INTEGRATION:-1}" != 0 && $+commands[tmux] -eq 1 ]] || return 0
  [[ -x "${II_ZSH_ROOT}/script/ii-tmux-popup" ]] || { print -u2 -- "ii: tmux popup helper is not executable: ${II_ZSH_ROOT}/script/ii-tmux-popup"; return 1; }
  local leader
  leader="$(ii_zsh_tmux_leader_key)" || { print -u2 -- 'ii: II_TMUX_LEADER_KEY must be a single key name'; return 1; }
  local marker marker_index marker_leader alias_index expected_command expected_marker force=0 alias_changed=0
  ii_zsh_tmux_scan_aliases
  marker="$(tmux show-option -gqv "$II_TMUX_INTEGRATION_MARKER" 2>/dev/null)"
  marker_index="$(ii_zsh_tmux_marker_field "$marker" index 2>/dev/null)"
  marker_leader="$(ii_zsh_tmux_marker_field "$marker" leader 2>/dev/null)"
  expected_command="$(ii_zsh_tmux_alias_command)"
  local expected_leader_command expected_pic_command expected_pie_command
  expected_leader_command="$(ii_zsh_tmux_leader_command)"
  expected_pic_command="$(ii_zsh_tmux_shortcut_command pic)"
  expected_pie_command="$(ii_zsh_tmux_shortcut_command pie)"
  expected_marker="version=${II_TMUX_INTEGRATION_SCHEMA} index=${marker_index} leader=${leader} helper=${II_ZSH_ROOT}/script/ii-tmux-popup"
  if [[ -n "$marker_index" && "$marker" == "$expected_marker" && \
      "${II_TMUX_ALIAS_VALUES[$marker_index]:-}" == "$expected_command" && \
      "$(ii_zsh_tmux_table_binding prefix "$leader")" == "$expected_leader_command" && \
      "$(ii_zsh_tmux_table_binding "$II_TMUX_SHORTCUT_TABLE" p)" == "$expected_pic_command" && \
      "$(ii_zsh_tmux_table_binding "$II_TMUX_SHORTCUT_TABLE" e)" == "$expected_pie_command" ]]; then
    ii_zsh_tmux_finish_install
    return
  fi
  [[ "${II_TMUX_INTEGRATION_FORCE:-0}" == 1 ]] && force=1

  # Item 1: the command alias.
  alias_index="${II_TMUX_ALIAS_INDEX[ii]:-}"
  if [[ -n "$alias_index" ]]; then
    if { [[ "$alias_index" == "$marker_index" ]] && ii_zsh_tmux_owned_alias "${II_TMUX_ALIAS_VALUES[$alias_index]}"; } || (( force )); then
      ii_zsh_tmux_install_alias "$alias_index" || return 1
      alias_changed=1
    else
      ii_zsh_tmux_conflict_notice alias
    fi
  else
    ii_zsh_tmux_install_alias "$(ii_zsh_tmux_free_alias_index)" || return 1
    alias_changed=1
  fi

  # Item 2: the leader key in the prefix table.
  local current_binding
  current_binding="$(ii_zsh_tmux_table_binding prefix "$leader")"
  if [[ "$current_binding" == "$expected_leader_command" ]]; then
    :
  elif [[ -z "$current_binding" ]] || ii_zsh_tmux_owned_leader_binding "$current_binding" || (( force )); then
    tmux bind-key -T prefix "$leader" switch-client -T "$II_TMUX_SHORTCUT_TABLE" \
      || { print -u2 -- 'ii: failed to install ii shortcut leader binding'; return 1; }
  else
    ii_zsh_tmux_conflict_notice leader
  fi
  # Drop a previously owned leader key when the configured key changed.
  if [[ -n "$marker_leader" && "$marker_leader" != "$leader" ]]; then
    current_binding="$(ii_zsh_tmux_table_binding prefix "$marker_leader")"
    if ii_zsh_tmux_owned_leader_binding "$current_binding"; then
      tmux unbind-key -T prefix "$marker_leader" 2>/dev/null || true
    fi
  fi

  # Item 3: the shortcut table bindings.
  if ! ii_zsh_tmux_install_shortcuts; then
    ii_zsh_tmux_conflict_notice shortcuts
  fi

  if (( alias_changed )) || [[ -n "$marker_leader" && "$marker_leader" != "$leader" ]]; then
    ii_zsh_tmux_scan_aliases
    alias_index="${II_TMUX_ALIAS_INDEX[ii]:-}"
    tmux set-option -gq "$II_TMUX_INTEGRATION_MARKER" \
      "version=${II_TMUX_INTEGRATION_SCHEMA} index=${alias_index} leader=${leader} helper=${II_ZSH_ROOT}/script/ii-tmux-popup" || return 1
  fi
  ii_zsh_tmux_finish_install
}

ii_zsh_tmux_alias_state() {
  local marker="$1" marker_index alias_index leader expected
  ii_zsh_tmux_scan_aliases
  marker_index="$(ii_zsh_tmux_marker_field "$marker" index 2>/dev/null)"
  alias_index="${II_TMUX_ALIAS_INDEX[ii]:-}"
  leader="$(ii_zsh_tmux_leader_key)" || leader='u'
  expected="version=${II_TMUX_INTEGRATION_SCHEMA} index=${marker_index} leader=${leader} helper=${II_ZSH_ROOT}/script/ii-tmux-popup"
  if [[ -n "$marker_index" && "$marker" == "$expected" && "${II_TMUX_ALIAS_VALUES[$alias_index]:-}" == "$(ii_zsh_tmux_alias_command)" ]]; then print installed
  elif [[ -n "$alias_index" ]]; then
    if [[ "$alias_index" == "$marker_index" ]] && ii_zsh_tmux_owned_alias "${II_TMUX_ALIAS_VALUES[$alias_index]}"; then print stale
    else print conflict
    fi
  elif [[ -n "$marker_index" ]]; then print stale
  else print missing
  fi
}

ii_zsh_tmux_leader_state() {
  local key="$1" current expected
  expected="$(ii_zsh_tmux_leader_command)"
  current="$(ii_zsh_tmux_table_binding prefix "$key")"
  if [[ "$current" == "$expected" ]]; then print installed
  elif ii_zsh_tmux_owned_leader_binding "$current"; then print stale
  elif [[ -n "$current" ]]; then print conflict
  else print missing
  fi
}

ii_zsh_tmux_shortcuts_state() {
  local p e expected_p expected_e
  p="$(ii_zsh_tmux_table_binding "$II_TMUX_SHORTCUT_TABLE" p)"
  e="$(ii_zsh_tmux_table_binding "$II_TMUX_SHORTCUT_TABLE" e)"
  expected_p="$(ii_zsh_tmux_shortcut_command pic)"
  expected_e="$(ii_zsh_tmux_shortcut_command pie)"
  if [[ "$p" == "$expected_p" && "$e" == "$expected_e" ]]; then print installed
  elif [[ -z "$p$e" ]]; then print missing
  elif ii_zsh_tmux_owned_shortcut_binding "$p" || ii_zsh_tmux_owned_shortcut_binding "$e"; then print stale
  else print conflict
  fi
}

ii_zsh_cmd_tmux() {
  shift
  [[ $# -le 1 && "${1:-status}" == status ]] || { print -u2 -- 'ii: usage: ii tmux status'; return 2; }
  ii_zsh_tmux_available || return
  local configured=default marker server binding leader
  [[ "${II_TMUX_INTEGRATION:-1}" == 0 ]] && configured=disabled
  [[ "${II_TMUX_INTEGRATION_FORCE:-0}" == 1 ]] && configured=force
  marker="$(tmux show-option -gqv "$II_TMUX_INTEGRATION_MARKER" 2>/dev/null)"
  server="$(tmux display-message -p '#{socket_path}' 2>/dev/null)"
  [[ -n "$server" ]] || server="${TMUX%%,*}"
  binding="$(tmux list-keys -T prefix : 2>/dev/null)"
  leader="$(ii_zsh_tmux_leader_key)" || leader='u'
  print -rl -- "server: $server" "configured: $configured" "command alias: $(ii_zsh_tmux_alias_state "$marker")" \
    'command: ii' "helper: ${II_ZSH_ROOT}/script/ii-tmux-popup" \
    "shortcut leader: $(ii_zsh_tmux_leader_state "$leader") (prefix+${leader})" \
    "shortcut table: $(ii_zsh_tmux_shortcuts_state)"
  if [[ "$binding" == *'if-shell -F "##{==:%1,ii pice}"'* && "$binding" == *ii-tmux-pice* ]]; then
    print -r -- 'Prefix+: legacy ii adapter'
  else
    print -r -- 'Prefix+: native or user-defined'
  fi
}

ii_zsh_tmux_pane_snapshot() {
  tmux display-message -p -t "$1" '#{pane_id}'$'\t''#{session_id}'$'\t''#{window_name}'$'\t''#{pane_dead}'$'\t''#{pane_current_command}' 2>/dev/null
}

ii_zsh_tmux_send_literal() {
  local session="$1" target="$2" payload="$3" snapshot pane current_session window dead pane_command buffer
  snapshot="$(ii_zsh_tmux_pane_snapshot "$target")" || { print -u2 -- "ii: target pane is no longer available: $target"; return 1; }
  IFS=$'\t' read -r pane current_session window dead pane_command <<<"$snapshot"
  [[ "$pane" == "$target" && "$current_session" == "$session" && "$dead" != 1 ]] || {
    print -u2 -- "ii: target pane identity changed: expected pane=$target session=$session; actual pane=${pane:-[missing]} session=${current_session:-[missing]} dead=${dead:-[missing]}"
    return 1
  }
  buffer="ii-send-${$}-${RANDOM}"
  print -rn -- "$payload" | tmux load-buffer -b "$buffer" - || { print -u2 -- 'ii: failed to create tmux send buffer'; return 1; }
  tmux paste-buffer -b "$buffer" -t "$target" -d || {
    tmux delete-buffer -b "$buffer" 2>/dev/null || true
    print -u2 -- "ii: failed to paste payload into target pane: $target"
    return 1
  }
  tmux send-keys -t "$target" Enter || { print -u2 -- "ii: payload was pasted but final Enter failed for pane: $target"; return 1; }
}

# Usage: ii_zsh_tmux_popup [mode] [pane_id] [session_id]
# mode: execute|pie (default) sends the rendered text to the pane and runs it;
# pic|copy renders and copies to the clipboard without touching the pane. The
# mode is first because tmux appends command-prompt arguments after an alias,
# and display-popup passes extra positional args straight to the helper. When
# pane/session are not given (the installed bindings), execute mode resolves
# them from the popup's own tmux context.
ii_zsh_tmux_popup() {
  ii_zsh_tmux_available || return
  local mode="${1:-execute}" target="${2:-}" session="${3:-}" snapshot pane current_session window dead pane_command
  case "$mode" in
    pic|copy) mode=copy ;;
    pie|execute) mode=execute ;;
    *) print -u2 -- "ii: unsupported tmux input popup mode: ${mode}"; return 2 ;;
  esac
  if [[ "$mode" == execute ]]; then
    if [[ -n "$target" ]]; then
      [[ "$target" == %<-> ]] || { print -u2 -- "ii: cannot determine originating pane: $target"; return 1; }
    else
      ii_zsh_tmux_resolve_origin || { print -u2 -- 'ii: cannot determine originating pane from popup context'; return 1; }
      target="$II_TMUX_RESOLVED_TARGET"
      session="$II_TMUX_RESOLVED_SESSION"
    fi
    snapshot="$(ii_zsh_tmux_pane_snapshot "$target")" || { print -u2 -- "ii: cannot determine session for target pane: $target"; return 1; }
    IFS=$'\t' read -r pane current_session window dead pane_command <<<"$snapshot"
    [[ -n "$session" ]] || session="$current_session"
  fi
  ii_zsh_payload_read_input
  local input_status=$?
  if (( input_status == 130 )); then print -r -- cancelled; return 0; fi
  (( input_status == 0 )) || return "$input_status"
  [[ -n "$II_PAYLOAD_INPUT_TEXT" ]] || { print -u2 -- 'ii: input is empty'; return 1; }
  ii_zsh_payload_render_text "$II_PAYLOAD_INPUT_TEXT" tmux >/dev/null || return
  local rendered="$II_PAYLOAD_RENDERED_TEXT" report missing='' variable answer report_color=0
  ii_zsh_color_enabled && report_color=1
  report="$(ii_zsh_payload_report "$report_color")"
  if [[ "$mode" == copy ]]; then
    [[ -n "$report" ]] && print -r -- "$report" ''
    print -r -- '----------------------------------------' "$rendered" ''
    if ii_zsh_clip_copy "$rendered"; then
      print -r -- 'payload copied successfully'
      sleep 0.5
      return 0
    fi
    print -u2 -- 'ii: clipboard copy failed; rendered text is shown above'
    return 1
  fi
  print -r -- "Target: ${window} (${pane})" "Command: ${pane_command}"
  [[ -n "$report" ]] && print -r -- '' "$report"
  print -r -- '' '----------------------------------------' "$rendered" ''
  for variable in ${(ok)II_PAYLOAD_RENDER_REPORT_SOURCE}; do
    [[ "${II_PAYLOAD_RENDER_REPORT_SOURCE[$variable]}" == missing ]] && missing+="${missing:+, }$variable"
  done
  if [[ -n "$missing" ]]; then
    print -u2 -- "Unresolved variables: $missing"
    print -n -- 'Unresolved variables may make this payload ineffective. Send and execute anyway? [y/N] '
  else
    print -n -- 'Send and execute? [y/N] '
  fi
  if [[ -n "${II_INTERACTIVE_KEY:-}" ]]; then answer="$II_INTERACTIVE_KEY"; print -r -- "$answer"
  else read -r -k 1 answer; print
  fi
  [[ "${(L)answer}" == y ]] || { print -r -- cancelled; return 1; }
  ii_zsh_tmux_send_literal "$session" "$target" "$rendered" || return
  print -r -- 'payload sent and executed'
}
