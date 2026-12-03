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
    print -n -- "$prompt" >/dev/tty
    read -r answer </dev/tty || return 1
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
