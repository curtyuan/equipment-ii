# Generic pickers shared by modules. The local-file picker lets the operator
# choose a file (saved bins + keyword->locate); the method picker selects one
# of N labeled commands by keyword or fzf. Sourced into every ii shell; cheap
# until called.

ii_pick_method() {
  # Usage: ii_pick_method <module> <keyword> <entry...>
  # entry = LABEL<TAB>COMMAND. REPLY = selected command; II_PICK_METHOD_LABEL =
  # its label. keyword empty -> candidates are all entries; otherwise entries
  # whose label contains the keyword (case-insensitive). 0 candidates (only in
  # the keyword case) -> stderr + return 2. 1 candidate -> direct, no TUI.
  # >1 -> fzf picker over the candidates (the keyword-matched subset when a
  # keyword was given); cancel or missing fzf -> return 1.
  local module="$1" keyword="$2"; shift 2
  typeset -g II_PICK_METHOD_ENTRIES=("$@")
  typeset -g II_PICK_METHOD_LABEL=''
  local -a candidates=() result_lines=()
  local entry label kw_l result line
  if [[ -z "$keyword" ]]; then
    candidates=("${II_PICK_METHOD_ENTRIES[@]}")
  else
    kw_l="${(L)keyword}"
    for entry in "${II_PICK_METHOD_ENTRIES[@]}"; do
      label="${entry%%$'\t'*}"
      [[ "${(L)label}" == *"$kw_l"* ]] && candidates+=("$entry")
    done
  fi
  (( ${#candidates} )) || { print -u2 -- "ii: $module: no transfer method matches '$keyword'"; return 2; }
  if (( ${#candidates} == 1 )); then
    line="${candidates[1]}"
    II_PICK_METHOD_LABEL="${line%%$'\t'*}"
    REPLY="${line#*$'\t'}"
    return 0
  fi
  (( $+commands[fzf] )) || { print -u2 -- 'ii: pick: required command not found: fzf'; return 1; }
  result="$(printf '%s\n' "${candidates[@]}" | \
    fzf --sync --layout=reverse --prompt="ii ${module} method> " \
      --height='60%' --border \
      $'--delimiter=\t' --with-nth=1 \
      '--preview=cut -f2-')" || return 1
  [[ -n "$result" ]] || return 1
  result_lines=("${(@f)result}")
  if [[ "${result_lines[1]:-}" == (enter|a|e|d) ]]; then
    line="${result_lines[2]:-}"
  else
    line="${result_lines[1]}"
  fi
  [[ -n "$line" ]] || return 1
  II_PICK_METHOD_LABEL="${line%%$'\t'*}"
  REPLY="${line#*$'\t'}"
  return 0
}

ii_pick_set_load() {
  # Usage: ii_pick_set_load <set_root> <scan_rel> [strip_rel]
  # Lists regular files under set_root/scan_rel (sorted) and sets
  # II_PICK_SET_ENTRIES to LABEL<TAB>TEMPLATE, where TEMPLATE is the file's
  # first line and LABEL is the path relative to set_root with strip_rel
  # removed (e.g. scan up/win/cmd, strip up -> label win/cmd/certutil).
  local set_root="$1" scan_rel="$2" strip_rel="${3:-}" f label template
  typeset -g II_PICK_SET_ENTRIES=()
  [[ -d "${set_root}/${scan_rel}" ]] || return 1
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    if [[ -n "$strip_rel" ]]; then label="${f#"$strip_rel"/}"; else label="$f"; fi
    template="$(head -n 1 -- "${set_root}/${f}")"
    II_PICK_SET_ENTRIES+=("$label"$'\t'"$template")
  done < <(cd "$set_root" && find "./${scan_rel}" -type f ! -name '.*' \
    | sed 's#^\./##' | LC_ALL=C sort)
  return 0
}

ii_pick_render() {
  # Usage: ii_pick_render <template>; REPLY = template with every ${name}
  # token replaced from the II_PICK_VARS associative array. Unknown tokens are
  # kept verbatim, matching ordinary payload rendering.
  local text="$1" key
  # [@] is required: without it the keys collapse into one space-joined word.
  for key in "${(k)II_PICK_VARS[@]}"; do
    text="${text//"\${$key}"/${II_PICK_VARS[$key]}}"
  done
  REPLY="$text"
}

ii_pick_filter_entries() {
  # Usage: ii_pick_filter_entries <keyword> <entry...>
  # entry = LABEL<TAB>COMMAND. Sets II_PICK_FILTERED to the entries whose label
  # contains the keyword (case-insensitive substring); an empty keyword keeps
  # all entries.
  local kw="${(L)${1:-}}"
  shift
  typeset -g II_PICK_FILTERED=()
  local entry label
  for entry in "$@"; do
    label="${entry%%$'\t'*}"
    if [[ -z "$kw" || "${(L)label}" == *"$kw"* ]]; then II_PICK_FILTERED+=("$entry"); fi
  done
}

ii_pick_command_select() {
  # Usage: ii_pick_command_select <module> <entry...>
  # entry = LABEL<TAB>COMMAND. Full fzf mode machine over rendered commands,
  # modeled on the payload picker (ii p) minus execute: / search, Enter prints
  # the selected command, y copies it to the clipboard, i edits it in $EDITOR
  # then copies the result, q aborts. The preview shows the command (field 2).
  # Sets II_PICK_CMD_ACTION (enter|y|i), REPLY = final command text and
  # II_PICK_METHOD_LABEL = selected label. Cancel or missing fzf -> return 1.
  local module="$1"; shift
  (( $# )) || return 1
  (( $+commands[fzf] )) || { print -u2 -- 'ii: pick: required command not found: fzf'; return 1; }
  typeset -g II_PICK_CMD_ACTION=''
  typeset -g II_PICK_METHOD_LABEL=''
  local result action=enter selected line cmd mode_file mode_state='' esc_normal_actions
  local -a entries=("$@") result_lines
  local normal_footer='j/k Move  / Search  l Expand  Enter Print  y Copy  i Edit  q Quit'
  local expanded_footer='j/k Move  h Back  Enter Print  y Copy  i Edit  q Quit'
  local search_footer='Type Filter  Esc Normal  Enter Print'
  local normal_keys='j,k,y,i,q,l,h,/'
  local initial_keys="enter,$normal_keys"
  mode_file="$(mktemp "${TMPDIR:-/tmp}/ii-pick-mode.XXXXXXXX")" || return 1
  print -r -- normal >|"$mode_file"
  esc_normal_actions="transform-search(true)+hide-input+disable-search+transform-footer(printf %s \"\$II_FZF_NORMAL_FOOTER\")+rebind($normal_keys)"
  result="$(print -rl -- "$entries[@]" | \
    II_FZF_NORMAL_FOOTER="$normal_footer" II_FZF_EXPANDED_FOOTER="$expanded_footer" \
    II_FZF_SEARCH_FOOTER="$search_footer" II_FZF_MODE_FILE="$mode_file" \
    II_FZF_ESC_NORMAL_ACTIONS="$esc_normal_actions" \
    fzf --sync --layout=reverse --prompt="ii ${module} method> " \
      --height='80%' --border \
      $'--delimiter=\t' --with-nth=1 --expect=enter \
      --bind="start:hide-input+unbind($initial_keys)" \
      --bind="result:disable-search+rebind($initial_keys)+unbind(result)" \
      --bind="/:execute-silent(printf search > \"\$II_FZF_MODE_FILE\")+show-input+enable-search+transform-footer(printf %s \"\$II_FZF_SEARCH_FOOTER\")+unbind($normal_keys)" \
      --bind='esc:transform(if [ "$(cat "$II_FZF_MODE_FILE")" = search ]; then printf normal > "$II_FZF_MODE_FILE"; printf %s "$II_FZF_ESC_NORMAL_ACTIONS"; else printf abort; fi)' \
      --bind='j:down,k:up,y:execute-silent(printf copy > "$II_FZF_MODE_FILE")+accept,i:execute-silent(printf edit > "$II_FZF_MODE_FILE")+accept,q:abort' \
      --bind="l:change-preview-window(up,99%,wrap,noinfo)+transform-footer(printf %s \"\$II_FZF_EXPANDED_FOOTER\")+hide-input+disable-search+rebind(j,k,y,i,q,l,h)" \
      --bind="h:change-preview-window(up,50%,nowrap,noinfo)+transform-footer(printf %s \"\$II_FZF_NORMAL_FOOTER\")+hide-input+disable-search+rebind($normal_keys)" \
      '--preview=cut -f2-' '--preview-window=up,50%,nowrap,noinfo' \
      --footer="$normal_footer" --no-separator)" || {
    command rm -f -- "$mode_file"
    return 1
  }
  [[ -f "$mode_file" ]] && mode_state="$(command cat -- "$mode_file")"
  command rm -f -- "$mode_file"
  [[ -n "$result" ]] || return 1
  result_lines=("${(@f)result}")
  action="${result_lines[1]:-}"
  if [[ "$action" == (enter|y|i|q) ]]; then
    line="${result_lines[2]}"
  elif [[ "${result_lines[2]:-}" == (enter|y|i|q) ]]; then
    action="${result_lines[2]}"
    line="${result_lines[1]}"
  else
    # Plain accept (a key outside --expect) prints an empty key line first.
    action=enter
    if [[ -n "${result_lines[1]:-}" ]]; then line="${result_lines[1]}"
    else line="${result_lines[2]:-}"; fi
  fi
  case "$mode_state" in
    copy) action=y ;;
    edit) action=i ;;
  esac
  selected="${line%%$'\t'*}"
  cmd="${line#*$'\t'}"
  [[ "$cmd" == "$line" ]] && cmd=''
  if [[ "$action" == i ]]; then
    local edit_file editor="${II_PICK_EDITOR:-${EDITOR:-vi}}"
    edit_file="$(mktemp "${TMPDIR:-/tmp}/ii-pick-cmd.XXXXXXXX")" || return 1
    print -r -- "$cmd" >|"$edit_file" || { command rm -f -- "$edit_file"; return 1; }
    # A path (contains /) is checked for executability; a bare name goes through
    # the commands hash. $+commands[path] does not test absolute paths.
    if [[ "$editor" == */* ]]; then
      [[ -x "$editor" ]] || {
        print -u2 -- "ii: pick: editor not found: $editor"
        command rm -f -- "$edit_file"
        return 1
      }
    elif (( ! ${+commands[$editor]} )); then
      print -u2 -- "ii: pick: editor not found: $editor"
      command rm -f -- "$edit_file"
      return 1
    fi
    "$editor" "$edit_file" || { command rm -f -- "$edit_file"; return 1; }
    cmd="$(command cat -- "$edit_file")"
    command rm -f -- "$edit_file"
  fi
  II_PICK_CMD_ACTION="$action"
  II_PICK_METHOD_LABEL="$selected"
  REPLY="$cmd"
}

ii_pick_report_vars() {
  # Print the II_PICK_VARS tokens substituted during rendering, one line:
  # "rendered k=v ..." in sorted key order (assoc arrays iterate in hash
  # order; sorting keeps the line stable across runs and zsh versions).
  # Modules call it after a copy so the operator sees exactly which variables
  # were resolved.
  local out='rendered' key
  local -a keys=("${(k)II_PICK_VARS[@]}")
  for key in "${(o)keys[@]}"; do
    out+=" $key=${II_PICK_VARS[$key]}"
  done
  print -r -- "$out"
}

ii_pick_path_flow() {
  # Usage: ii_pick_path_flow <module> <entry...>
  # entry = LABEL<TAB>COMMAND. Interactive pick-path prompt (tty or
  # II_PICK_PROMPTS); non-interactive shells skip the prompt and print all.
  #   Enter          -> print all entries
  #   KW + Enter     -> fuzz filter; exactly 1 match -> copy it to the clipboard,
  #                     several -> print the matches
  #   y              -> fzf command-select over all entries
  #   KW + space + y -> fzf command-select over the KW-matched subset
  # In pick mode: Enter prints the selected entry, y copies it, i edits then
  # copies. Sets II_PICK_PATH_MODE (print|copy); print mode fills
  # II_PICK_PRINT_ENTRIES, copy mode sets REPLY = command and
  # II_PICK_METHOD_LABEL = label. Returns 1 on cancel, 2 on zero keyword match.
  local module="$1"; shift
  typeset -g II_PICK_PATH_MODE=''
  typeset -g II_PICK_PRINT_ENTRIES=()
  typeset -g II_PICK_METHOD_LABEL=''
  REPLY=''
  local -a candidates=("$@") subset=() one=()
  (( ${#candidates} )) || return 2
  if [[ ! -t 0 && -z "${II_PICK_PROMPTS:-}" ]]; then
    II_PICK_PATH_MODE=print
    II_PICK_PRINT_ENTRIES=("${candidates[@]}")
    return 0
  fi
  local line kw='' pick=0 action entry
  ii_pick_read_line 'pick a path? [Enter=all / KW=fuzz / y=pick]: ' || return 1
  line="$REPLY"
  if [[ "$line" == *' y' ]]; then
    kw="${line% y}"
    pick=1
  elif [[ "$line" == 'y' ]]; then
    pick=1
  else
    kw="$line"
  fi
  if [[ -n "$kw" ]]; then
    ii_pick_filter_entries "$kw" "${candidates[@]}"
    subset=("${II_PICK_FILTERED[@]}")
    (( ${#subset} )) || { print -u2 -- "ii: $module: no transfer method matches '$kw'"; return 2; }
  else
    subset=("${candidates[@]}")
  fi
  if (( pick )); then
    ii_pick_command_select "$module" "${subset[@]}" || return 1
    action="$II_PICK_CMD_ACTION"
    case "$action" in
      y|i)
        II_PICK_PATH_MODE=copy
        ;;
      *)
        II_PICK_PATH_MODE=print
        for entry in "${subset[@]}"; do
          [[ "${entry%%$'\t'*}" == "$II_PICK_METHOD_LABEL" ]] && one+=("$entry")
        done
        II_PICK_PRINT_ENTRIES=("${one[@]}")
        ;;
    esac
    return 0
  fi
  if (( ${#subset} == 1 )); then
    entry="${subset[1]}"
    II_PICK_METHOD_LABEL="${entry%%$'\t'*}"
    REPLY="${entry#*$'\t'}"
    II_PICK_PATH_MODE=copy
    return 0
  fi
  II_PICK_PATH_MODE=print
  II_PICK_PRINT_ENTRIES=("${subset[@]}")
  return 0
}

ii_pick_read_line() {
  # Prompt for one line. Non-tty shells consume II_PICK_PROMPTS (newline-separated)
  # so contracts can drive prompts deterministically without a terminal.
  local prompt="$1" answer=''
  REPLY=''
  if [[ -n "${II_PICK_PROMPTS:-}" ]]; then
    REPLY="${II_PICK_PROMPTS%%$'\n'*}"
    if [[ "$II_PICK_PROMPTS" == *$'\n'* ]]; then II_PICK_PROMPTS="${II_PICK_PROMPTS#*$'\n'}"; else II_PICK_PROMPTS=''; fi
    return 0
  fi
  if [[ -t 0 ]]; then
    print -n -- "$prompt"
    read -r answer || return 1
  elif [[ -r /dev/tty && -w /dev/tty ]]; then
    # Open /dev/tty on fd 3 first: a failed open (ENXIO, no controlling tty)
    # is detected quietly instead of leaking a redirection error.
    { exec 3</dev/tty; } 2>/dev/null || return 1
    print -n -- "$prompt" >&3
    if ! read -r answer <&3; then exec 3>&-; return 1; fi
    exec 3>&-
  else
    return 1
  fi
  REPLY="$answer"
}

ii_pick_state_dir() {
  # $1 = namespace; state lives under II_PICK_STATE_DIR (default ~/.config/ii/module).
  local ns="$1"
  REPLY="${II_PICK_STATE_DIR:-${HOME}/.config/ii/module}/${ns}"
}

ii_pick_bins_load() {
  local state_dir bins_file line
  typeset -g II_PICK_BINS_LINES=()
  ii_pick_state_dir "$II_PICK_NAMESPACE"
  state_dir="$REPLY"
  bins_file="${state_dir}/bins.tsv"
  if [[ -f "$bins_file" ]]; then
    while IFS= read -r line; do
      [[ -n "$line" ]] && II_PICK_BINS_LINES+=("$line")
    done <"$bins_file"
  fi
}

ii_pick_bins_save() {
  local state_dir bins_file temp
  ii_pick_state_dir "$II_PICK_NAMESPACE"
  state_dir="$REPLY"
  mkdir -p -- "$state_dir" || return 1
  bins_file="${state_dir}/bins.tsv"
  temp="$(mktemp "${state_dir}/.bins.XXXXXXXX")" || return 1
  if (( ${#II_PICK_BINS_LINES} )); then
    print -rl -- "${II_PICK_BINS_LINES[@]}" >"$temp" || { command rm -f -- "$temp"; return 1; }
  else
    : >"$temp" || { command rm -f -- "$temp"; return 1; }
  fi
  command mv -f -- "$temp" "$bins_file" || { command rm -f -- "$temp"; return 1; }
}

ii_pick_build_entries() {
  # Entries are LABEL<TAB>KIND<TAB>DATA with KIND bin or kw. Keywords come from
  # II_PICK_KEYWORDS (array of "label:pattern").
  local bins_line label bin_path entry label_part pattern_part
  typeset -g II_PICK_ENTRIES=()
  for bins_line in "${II_PICK_BINS_LINES[@]}"; do
    label="${bins_line%%$'\t'*}"
    bin_path="${bins_line#*$'\t'}"
    [[ -n "$label" && -n "$bin_path" ]] && II_PICK_ENTRIES+=("$label"$'\t'"bin"$'\t'"$bin_path")
  done
  for entry in "${II_PICK_KEYWORDS[@]}"; do
    label_part="${entry%%:*}"
    pattern_part="${entry#*:}"
    [[ -n "$label_part" && -n "$pattern_part" ]] && II_PICK_ENTRIES+=("$label_part"$'\t'"kw"$'\t'"$pattern_part")
  done
}

ii_pick_dir_file() {
  # Usage: ii_pick_dir_file [start_dir]
  # nnn-like file browser built on fzf (no new dependencies): lists start_dir
  # (default $PWD) with directories first (trailing /), then files, plus a
  # ../ entry once you have descended. Enter on a directory descends into it;
  # Enter on a file selects it — REPLY = absolute path. Esc/quit aborts with
  # return 1, as does an empty directory or missing fzf.
  # Separate statements: under set -u, a same-statement self-reference like
  # `local dir=X start_dir=$dir` aborts with "parameter not set".
  local dir="${1:-$PWD}" selected entry
  local start_dir=''
  local -a entries=() names=() dir_names=() file_names=() up=()
  # null_glob: a class with no matches (e.g. no dotfiles) expands to nothing
  # instead of aborting the loop with "no matches found".
  setopt localoptions null_glob
  (( $+commands[fzf] )) || { print -u2 -- 'ii: pick: required command not found: fzf'; return 1; }
  [[ -d "$dir" ]] || dir="$PWD"
  start_dir="$dir"
  while true; do
    entries=()
    for entry in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
      [[ -e "$entry" ]] && entries+=("$entry")
    done
    (( ${#entries} )) || { print -u2 -- "ii: pick: empty directory: $dir"; return 1; }
    dir_names=()
    file_names=()
    for entry in "${entries[@]}"; do
      if [[ -d "$entry" ]]; then dir_names+=("${entry##*/}/"); else file_names+=("${entry##*/}"); fi
    done
    up=()
    [[ "$dir" == "$start_dir" ]] || up=('../')
    names=("${up[@]}" "${dir_names[@]}" "${file_names[@]}")
    selected="$(cd "$dir" && printf '%s\n' "${names[@]}" | \
      fzf --sync --layout=reverse --prompt="ii file> " \
        --height='60%' --border \
        '--preview=read -r sel; case "$sel" in */*) ls -lh -- "${sel%/}";; *) head -n 20 -- "${sel}";; esac' \
        --preview-window=up,30%,nowrap,noinfo)" || return 1
    [[ -n "$selected" ]] || return 1
    if [[ "$selected" == '../' ]]; then
      dir="${dir%/*}"
      [[ -n "$dir" ]] || dir='/'
      continue
    fi
    if [[ "$selected" == */ ]]; then
      dir="${dir}/${selected%/}"
      continue
    fi
    REPLY="$dir/$selected"
    return 0
  done
}

ii_zsh_pick_local_file() {
  # Usage: ii_zsh_pick_local_file <namespace> [label:pattern ...]
  # REPLY = selected path on success (0); returns 1 if cancelled or fzf is missing.
  local ns="$1"; shift
  typeset -g II_PICK_NAMESPACE="$ns"
  typeset -g II_PICK_KEYWORDS=("$@")
  local result action line label rest kind data new_label new_path other located selected
  local -a entries=() result_lines=() updated=() remaining=()
  (( $+commands[fzf] )) || { print -u2 -- 'ii: pick: required command not found: fzf'; return 1; }
  ii_pick_bins_load
  ii_pick_build_entries
  entries=("${II_PICK_ENTRIES[@]}")
  while true; do
    result="$(printf '%s\n' "${entries[@]}" | \
      fzf --sync --layout=reverse --prompt="ii ${ns} file> " \
        --height='60%' --border \
        --border-label=' Enter select | a add bin | e edit path | d delete | q quit ' \
        $'--delimiter=\t' --with-nth=1 \
        --expect=enter,a,e,d \
        '--preview=cut -f2-' \
        --footer='Enter select  a add bin  e edit path  d delete  q quit' --no-separator)" || return 1
    [[ -n "$result" ]] || return 1
    result_lines=("${(@f)result}")
    if [[ "${result_lines[1]:-}" == (enter|a|e|d) ]]; then
      action="${result_lines[1]}"
      line="${result_lines[2]:-}"
    else
      action=enter
      line="${result_lines[1]}"
    fi
    # Add needs no selection; every other action does.
    [[ -z "$line" && "$action" != a ]] && return 1
    label="${line%%$'\t'*}"
    rest="${line#*$'\t'}"
    kind="${rest%%$'\t'*}"
    data="${rest#*$'\t'}"
    case "$action" in
      enter)
        if [[ "$kind" == bin ]]; then
          REPLY="$data"
          return 0
        fi
        located="$(locate -- "$data" 2>/dev/null | head -n 500)" || true
        if [[ -z "$located" ]]; then
          print -u2 -- "ii: pick: locate found no matches for: $data"
          continue
        fi
        selected="$(printf '%s\n' "$located" | \
          fzf --sync --prompt='ii locate> ' --height='60%' --border)" || return 1
        [[ -n "$selected" ]] || return 1
        REPLY="$selected"
        return 0
        ;;
      a)
        if ii_pick_read_line 'new bin label> '; then
          new_label="$REPLY"
          if [[ -n "$new_label" ]] && ii_pick_read_line "path for $new_label> "; then
            new_path="$REPLY"
            if [[ -n "$new_path" ]]; then
              II_PICK_BINS_LINES+=("$new_label"$'\t'"$new_path")
              ii_pick_bins_save || return 1
              ii_pick_build_entries
              entries=("${II_PICK_ENTRIES[@]}")
              continue
            fi
          fi
        fi
        print -u2 -- 'ii: pick: add cancelled'
        continue
        ;;
      e)
        if [[ "$kind" != bin ]]; then
          print -u2 -- 'ii: pick: keywords are passed by the caller, not editable here'
          continue
        fi
        if ii_pick_read_line "new path for $label [$data]> "; then
          new_path="$REPLY"
          if [[ -n "$new_path" ]]; then
            updated=()
            for other in "${II_PICK_BINS_LINES[@]}"; do
              if [[ "${other%%$'\t'*}" == "$label" ]]; then
                updated+=("$label"$'\t'"$new_path")
              else
                updated+=("$other")
              fi
            done
            II_PICK_BINS_LINES=("${updated[@]}")
            ii_pick_bins_save || return 1
            ii_pick_build_entries
            entries=("${II_PICK_ENTRIES[@]}")
            continue
          fi
        fi
        print -u2 -- 'ii: pick: edit cancelled'
        continue
        ;;
      d)
        if [[ "$kind" != bin ]]; then
          print -u2 -- 'ii: pick: keywords are passed by the caller, not removable here'
          continue
        fi
        remaining=()
        for other in "${II_PICK_BINS_LINES[@]}"; do
          [[ "${other%%$'\t'*}" == "$label" ]] || remaining+=("$other")
        done
        II_PICK_BINS_LINES=("${remaining[@]}")
        ii_pick_bins_save || return 1
        ii_pick_build_entries
        entries=("${II_PICK_ENTRIES[@]}")
        continue
        ;;
    esac
  done
}
