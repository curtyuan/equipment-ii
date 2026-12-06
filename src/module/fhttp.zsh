# ii-module: fhttp
# description: Fast HTTP file delivery; generates target commands and runs a local server

ii_fhc_resolve_var() {
  # Non-empty lowercase shell parameter first, then the live tmux ii_ value.
  local name="$1" val=''
  val="${(P)name:-}"
  if [[ -z "$val" && -n "${TMUX:-}" && $+commands[tmux] -eq 1 ]]; then
    val="$(tmux show-environment "ii_${name}" 2>/dev/null)" || val=''
    val="${val#ii_${name}=}"
  fi
  REPLY="$val"
}

ii_fhc_url_encode() {
  local text="$1" out='' char i
  for (( i = 0; i < ${#text}; i++ )); do
    char="${text:$i:1}"
    case "$char" in
      [a-zA-Z0-9._~-]) out+="$char" ;;
      ' ') out+='%20' ;;
      '#') out+='%23' ;;
      '?') out+='%3F' ;;
      '&') out+='%26' ;;
      *) out+="$char" ;;
    esac
  done
  REPLY="$out"
}

ii_fhc_port_status() {
  # Exit codes: 0 free, 2 in use (EADDRINUSE), 3 permission denied (EACCES), 4 other.
  python3 -c '
import socket, sys
sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
try:
    sock.bind(("0.0.0.0", int(sys.argv[1])))
except OSError as exc:
    if exc.errno == 98:
        sys.exit(2)
    if exc.errno == 13:
        sys.exit(3)
    sys.exit(4)
finally:
    sock.close()
' "$1"
}

ii_fhc_pick_port() {
  # status is a read-only zsh special parameter; use port_status instead.
  local wanted="${1:-}" port port_status=0 reasons=''
  if [[ -n "$wanted" ]]; then
    ii_fhc_port_status "$wanted" || port_status=$?
    case "$port_status" in
      0) REPLY="$wanted"; return 0 ;;
      2) print -u2 -- "ii: fhttp: port $wanted is already in use"; return 1 ;;
      3) print -u2 -- "ii: fhttp: cannot bind port $wanted (permission denied)"; return 1 ;;
      *) print -u2 -- "ii: fhttp: cannot bind port $wanted"; return 1 ;;
    esac
  fi
  for port in 81 82 83 84 85 86 87 88 89 90 91; do
    port_status=0
    ii_fhc_port_status "$port" || port_status=$?
    case "$port_status" in
      0) REPLY="$port"; return 0 ;;
      2) reasons+="${reasons:+, }$port in use" ;;
      3) reasons+="${reasons:+, }$port permission denied" ;;
      *) reasons+="${reasons:+, }$port unavailable" ;;
    esac
  done
  print -u2 -- "ii: fhttp: no free port in 81-91 (${reasons})"
  return 1
}

# Payload set root: <module dir>/fhttp/payloads, overridable with
# II_FHC_SET_DIR. Layout: <dir>/<os>/<shell>/<method>, one command template per
# file using ${url}/${file} tokens.
ii_fhc_set_root() {
  REPLY="${II_FHC_SET_DIR:-${II_MODULE_FILE:A:h}/fhttp/payloads}"
}

ii_fhc_shell_default_rdir() {
  # $1 shell segment from a payload label, $2 os; REPLY = default target dir.
  # Unknown segments (e.g. "any") fall back to the os-level default.
  case "$1" in
    powershell) REPLY='$env:temp' ;;
    cmd) REPLY='%TEMP%' ;;
    *) if [[ "${2:-}" == win ]]; then REPLY='%TEMP%'; else REPLY='/tmp'; fi ;;
  esac
}

ii_fhc_join_rfile() {
  # $1 os, $2 rdir, $3 filename; REPLY = joined target path (backslash on win).
  local os="$1" rdir="$2" name="$3" rd
  if [[ "$os" == win ]]; then
    REPLY="${rdir%\\}\\$name"
  else
    rd="${rdir%/}"
    [[ -n "$rd" ]] || rd='/'
    REPLY="$rd/$name"
  fi
}

ii_fhc_entry_file() {
  # $1 os, $2 explicit rdir (may be empty), $3 file value, $4 bare flag,
  # $5 label; REPLY = the ${file} value rendered for that entry. Shared by
  # build_catalog and the post-selection variable report so both agree.
  local os="$1" rdir_explicit="$2" file_value="$3" bare="$4" label="$5" rest shell_seg rdir
  if (( bare )); then
    rest="${label#*/}"
    shell_seg="${rest%%/*}"
    if [[ -n "$rdir_explicit" ]]; then rdir="$rdir_explicit"
    else ii_fhc_shell_default_rdir "$shell_seg" "$os"; rdir="$REPLY"; fi
    ii_fhc_join_rfile "$os" "$rdir" "$file_value"
    rdir="$REPLY"
  else
    rdir="$file_value"
  fi
  REPLY="$rdir"
}

ii_fhc_resolve_os() {
  # $1 = explicit --os value (may be empty). Sets REPLY to win|lin. Prompts when
  # interactive (tty or II_PICK_PROMPTS); requires the flag otherwise.
  local val="${(L)${1:-}}"
  if [[ -n "$val" ]]; then
    case "$val" in
      win|w) REPLY=win; return 0 ;;
      lin|l) REPLY=lin; return 0 ;;
      *) print -u2 -- "ii: fhttp: unsupported os: $1 (use win or lin)"; return 2 ;;
    esac
  fi
  if [[ -t 0 || -n "${II_PICK_PROMPTS:-}" ]]; then
    if ii_pick_read_line 'target os (win/lin): '; then
      val="${(L)REPLY}"
      case "$val" in
        win|w) REPLY=win; return 0 ;;
        lin|l) REPLY=lin; return 0 ;;
        *) print -u2 -- "ii: fhttp: unsupported os: $REPLY (use win or lin)"; return 2 ;;
      esac
    fi
    return 1
  fi
  print -u2 -- 'ii: fhttp: --os is required in non-interactive shells'
  return 2
}

# Build the transfer-method catalog for an os and direction from the module
# payload set. $1 os, $2 dir (up|down), $3 d_url, $4 explicit rdir (may be
# empty), $5 file value (basename when $6 bare=1, full target path when 0).
# Sets II_FHC_CATALOG to LABEL<TAB>COMMAND entries sorted by label; each entry
# renders ${file} with the explicit rdir or its own shell's default.
ii_fhc_build_catalog() {
  local os="$1" dir="$2" d_url="$3" rdir_explicit="$4" file_value="$5" bare="${6:-0}"
  local set_root entry label template
  typeset -g II_FHC_CATALOG=()
  ii_fhc_set_root
  set_root="$REPLY"
  [[ -d "$set_root" ]] || { print -u2 -- "ii: fhttp: payload set not found: $set_root"; return 1; }
  ii_pick_set_load "$set_root" "${dir}/${os}" "$dir" || {
    print -u2 -- "ii: fhttp: no transfer methods for ${dir} ${os}"; return 1; }
  # zsh 5.9 list-init of an assoc array collapses to one pair; assign per key.
  typeset -gA II_PICK_VARS=()
  II_PICK_VARS[url]="$d_url"
  for entry in "${II_PICK_SET_ENTRIES[@]}"; do
    label="${entry%%$'\t'*}"
    template="${entry#*$'\t'}"
    ii_fhc_entry_file "$os" "$rdir_explicit" "$file_value" "$bare" "$label"
    II_PICK_VARS[file]="$REPLY"
    ii_pick_render "$template"
    II_FHC_CATALOG+=("$label"$'\t'"$REPLY")
  done
}

# $1 os, $2 file value, $3 bare flag, rest = candidate labels. REPLY = distinct
# "shell=default" pairs (joined target paths when bare) in label order.
ii_fhc_default_summary() {
  local os="$1" fname="$2" bare="$3"; shift 3
  local -a segs=()
  local label rest seg rdir out=''
  for label in "$@"; do
    rest="${label#*/}"
    seg="${rest%%/*}"
    [[ " $segs " == *" $seg "* ]] && continue
    segs+=("$seg")
    ii_fhc_shell_default_rdir "$seg" "$os"
    rdir="$REPLY"
    if (( bare )); then
      ii_fhc_join_rfile "$os" "$rdir" "$fname"
      rdir="$REPLY"
    fi
    out+="${out:+ }$seg=$rdir"
  done
  REPLY="$out"
}

ii_fhc_upload() {
  # Storage locals use _val suffixes so they do not shadow the globals that
  # ii_fhc_resolve_var looks up dynamically.
  local os_val='' shell_kw='' lfile_val='' rdir_val='' lport_val='' pic=0 pic_keyword='' picked=''
  while (( $# )); do
    case "$1" in
      --os) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --os needs a value'; return 2; }; os_val="$2"; shift ;;
      --shell) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --shell needs a value'; return 2; }; shell_kw="$2"; shift ;;
      --lfile) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --lfile needs a value'; return 2; }; lfile_val="$2"; shift ;;
      --rdir) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --rdir needs a value'; return 2; }; rdir_val="$2"; shift ;;
      --lport) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --lport needs a value'; return 2; }; lport_val="$2"; shift ;;
      --pic|-pc) pic=1; if (( $# > 1 )) && [[ "$2" != --* ]]; then pic_keyword="$2"; shift; fi ;;
      *) print -u2 -- "ii: fhttp: unknown upload option: $1"; return 2 ;;
    esac
    shift
  done

  local lhost_val=''
  ii_fhc_resolve_var lhost
  lhost_val="$REPLY"
  [[ -n "$lhost_val" ]] || { print -u2 -- 'ii: fhttp: lhost is not set; use ii s lhost <ip>'; return 1; }

  # Port first (probe 81-91 when unset), then the lfile prompt: the no-argument
  # flow decides the port, asks for the file, and only then does os/shell.
  if [[ -z "$lport_val" ]]; then
    ii_fhc_resolve_var lport
    lport_val="$REPLY"
  fi
  local port
  ii_fhc_pick_port "$lport_val" || return 1
  port="$REPLY"

  if [[ -z "$lfile_val" ]]; then
    ii_fhc_resolve_var lfile
    lfile_val="$REPLY"
  fi
  if [[ -z "$lfile_val" ]]; then
    # Prompt for a path; an empty answer opens the nnn-like directory browser
    # on $PWD (Esc aborts). Non-interactive shells without II_PICK_PROMPTS
    # cannot be asked, so lfile is required there.
    if ! ii_pick_read_line 'lfile path [Enter=dir picker]> '; then
      print -u2 -- 'ii: fhttp: lfile is required in non-interactive shells (use --lfile)'
      return 2
    fi
    if [[ -n "$REPLY" ]]; then
      lfile_val="$REPLY"
    elif ! ii_pick_dir_file; then
      print -u2 -- 'ii: fhttp: no file selected'
      return 1
    else
      lfile_val="$REPLY"
    fi
  fi
  [[ -f "$lfile_val" ]] || { print -u2 -- "ii: fhttp: lfile is not a regular file: $lfile_val"; return 1; }
  local file_name l_file_dir
  file_name="${lfile_val##*/}"
  l_file_dir="${lfile_val%/*}"
  [[ "$l_file_dir" == "$lfile_val" ]] && l_file_dir='.'

  ii_fhc_resolve_os "$os_val" || return $?
  local os="$REPLY"

  if [[ -z "$rdir_val" ]]; then
    ii_fhc_resolve_var rdir
    rdir_val="$REPLY"
  fi

  # picked is already declared at the top of this function; a second `local`
  # redeclaration makes zsh print its value to stdout.
  local url_name d_url header entry
  ii_fhc_url_encode "$file_name"
  url_name="$REPLY"
  d_url="http://${lhost_val}:${port}/${url_name}"
  if [[ "$os" == win ]]; then header='[ Windows ]'; else header='[ Linux ]'; fi

  ii_fhc_build_catalog "$os" up "$d_url" "$rdir_val" "$file_name" 1 || return 1
  local -a candidates=("${II_FHC_CATALOG[@]}")
  ii_pick_filter_entries "$shell_kw" "${candidates[@]}"
  candidates=("${II_PICK_FILTERED[@]}")
  (( ${#candidates} )) || { print -u2 -- "ii: fhttp: no transfer methods match '$shell_kw' for $os"; return 2; }

  # Without an explicit rdir each candidate renders with its own shell default;
  # confirm the distinct defaults once when interactive.
  if [[ -z "$rdir_val" ]] && [[ -t 0 || -n "${II_PICK_PROMPTS:-}" ]]; then
    ii_fhc_default_summary "$os" "$file_name" 1 "${candidates[@]%%$'\t'*}"
    print -r -- "target rdir defaults: $REPLY"
    if ii_pick_read_line 'confirm [Enter] or type new value> '; then
      if [[ -n "$REPLY" ]]; then
        rdir_val="$REPLY"
        ii_fhc_build_catalog "$os" up "$d_url" "$rdir_val" "$file_name" 1 || return 1
        candidates=("${II_FHC_CATALOG[@]}")
        ii_pick_filter_entries "$shell_kw" "${candidates[@]}"
        candidates=("${II_PICK_FILTERED[@]}")
      fi
    fi
  fi

  if (( pic )); then
    ii_pick_method fhttp "$pic_keyword" "${candidates[@]}" || return $?
    picked="$REPLY"
    ii_fhc_entry_file "$os" "$rdir_val" "$file_name" 1 "$II_PICK_METHOD_LABEL"
    II_PICK_VARS[file]="$REPLY"
    ii_pick_report_vars
    if ii_zsh_clip_copy "$picked"; then print -r -- "copied ${II_PICK_METHOD_LABEL} to clipboard"
    else print -u2 -- 'ii: fhttp: clipboard copy failed; command follows'; print -r -- "$picked"; fi
  else
    ii_pick_path_flow fhttp "${candidates[@]}" || return $?
    if [[ "$II_PICK_PATH_MODE" == copy ]]; then
      picked="$REPLY"
      ii_fhc_entry_file "$os" "$rdir_val" "$file_name" 1 "$II_PICK_METHOD_LABEL"
      II_PICK_VARS[file]="$REPLY"
      ii_pick_report_vars
      if ii_zsh_clip_copy "$picked"; then print -r -- "copied ${II_PICK_METHOD_LABEL} to clipboard"
      else print -u2 -- 'ii: fhttp: clipboard copy failed; command follows'; print -r -- "$picked"; fi
    else
      if ii_zsh_color_enabled; then
        print -r -- $'\e[35m'"$header"$'\e[0m'
      else
        print -r -- "$header"
      fi
      for entry in "${II_PICK_PRINT_ENTRIES[@]}"; do print -r -- "${entry#*$'\t'}"; done
    fi
  fi

  (( $+commands[python3] )) || { print -u2 -- 'ii: fhttp: required command not found: python3'; return 1; }
  print -r -- ''
  print -r -- "serving ${l_file_dir} on 0.0.0.0:${port} (Ctrl-C to stop)"
  python3 -m http.server "$port" --bind 0.0.0.0 --directory "$l_file_dir"
}

ii_fhc_download() {
  local os_val='' shell_kw='' rfile_val='' ldir_val='' lport_val='' pic=0 pic_keyword='' picked=''
  while (( $# )); do
    case "$1" in
      --os) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --os needs a value'; return 2; }; os_val="$2"; shift ;;
      --shell) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --shell needs a value'; return 2; }; shell_kw="$2"; shift ;;
      --rfile) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --rfile needs a value'; return 2; }; rfile_val="$2"; shift ;;
      --ldir) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --ldir needs a value'; return 2; }; ldir_val="$2"; shift ;;
      --lport) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fhttp: --lport needs a value'; return 2; }; lport_val="$2"; shift ;;
      --pic|-pc) pic=1; if (( $# > 1 )) && [[ "$2" != --* ]]; then pic_keyword="$2"; shift; fi ;;
      *) print -u2 -- "ii: fhttp: unknown download option: $1"; return 2 ;;
    esac
    shift
  done

  local lhost_val=''
  ii_fhc_resolve_var lhost
  lhost_val="$REPLY"
  [[ -n "$lhost_val" ]] || { print -u2 -- 'ii: fhttp: lhost is not set; use ii s lhost <ip>'; return 1; }

  if [[ -z "$rfile_val" ]]; then
    ii_fhc_resolve_var rfile
    rfile_val="$REPLY"
  fi
  [[ -n "$rfile_val" ]] || { print -u2 -- 'ii: fhttp: rfile is required (target file path); use --rfile PATH'; return 1; }

  ii_fhc_resolve_os "$os_val" || return $?
  local os="$REPLY"

  # A bare filename (no / and no \) is joined per candidate with its shell
  # default target dir; a full path is used as-is.
  local bare=0
  if [[ "$rfile_val" != */* && "$rfile_val" != *\\* ]]; then bare=1; fi

  local base="${rfile_val##*/}"
  base="${base##*\\}"

  if [[ -z "$ldir_val" ]]; then
    ii_fhc_resolve_var ldir
    ldir_val="$REPLY"
  fi
  if [[ -z "$ldir_val" ]]; then
    ldir_val="$(pwd)/ii-loot"
  fi

  if [[ -z "$lport_val" ]]; then
    ii_fhc_resolve_var lport
    lport_val="$REPLY"
  fi
  local port
  ii_fhc_pick_port "$lport_val" || return 1
  port="$REPLY"

  # picked is already declared at the top of this function; a second `local`
  # redeclaration makes zsh print its value to stdout.
  local d_url header entry
  d_url="http://${lhost_val}:${port}/upload"
  if [[ "$os" == win ]]; then header='[ Windows ]'; else header='[ Linux ]'; fi

  ii_fhc_build_catalog "$os" down "$d_url" '' "$rfile_val" "$bare" || return 1
  local -a candidates=("${II_FHC_CATALOG[@]}")
  ii_pick_filter_entries "$shell_kw" "${candidates[@]}"
  candidates=("${II_PICK_FILTERED[@]}")
  (( ${#candidates} )) || { print -u2 -- "ii: fhttp: no transfer methods match '$shell_kw' for $os"; return 2; }

  if (( bare )) && [[ -t 0 || -n "${II_PICK_PROMPTS:-}" ]]; then
    ii_fhc_default_summary "$os" "$base" 1 "${candidates[@]%%$'\t'*}"
    print -r -- "target rfile defaults: $REPLY"
    if ii_pick_read_line 'confirm [Enter] or type new value> '; then
      if [[ -n "$REPLY" ]]; then
        rfile_val="$REPLY"
        bare=0
        ii_fhc_build_catalog "$os" down "$d_url" '' "$rfile_val" 0 || return 1
        candidates=("${II_FHC_CATALOG[@]}")
        ii_pick_filter_entries "$shell_kw" "${candidates[@]}"
        candidates=("${II_PICK_FILTERED[@]}")
      fi
    fi
  fi

  if (( pic )); then
    ii_pick_method fhttp "$pic_keyword" "${candidates[@]}" || return $?
    picked="$REPLY"
    ii_fhc_entry_file "$os" '' "$rfile_val" "$bare" "$II_PICK_METHOD_LABEL"
    II_PICK_VARS[file]="$REPLY"
    ii_pick_report_vars
    if ii_zsh_clip_copy "$picked"; then print -r -- "copied ${II_PICK_METHOD_LABEL} to clipboard"
    else print -u2 -- 'ii: fhttp: clipboard copy failed; command follows'; print -r -- "$picked"; fi
  else
    ii_pick_path_flow fhttp "${candidates[@]}" || return $?
    if [[ "$II_PICK_PATH_MODE" == copy ]]; then
      picked="$REPLY"
      ii_fhc_entry_file "$os" '' "$rfile_val" "$bare" "$II_PICK_METHOD_LABEL"
      II_PICK_VARS[file]="$REPLY"
      ii_pick_report_vars
      if ii_zsh_clip_copy "$picked"; then print -r -- "copied ${II_PICK_METHOD_LABEL} to clipboard"
      else print -u2 -- 'ii: fhttp: clipboard copy failed; command follows'; print -r -- "$picked"; fi
    else
      if ii_zsh_color_enabled; then
        print -r -- $'\e[35m'"$header"$'\e[0m'
      else
        print -r -- "$header"
      fi
      for entry in "${II_PICK_PRINT_ENTRIES[@]}"; do print -r -- "${entry#*$'\t'}"; done
    fi
  fi

  local us_bin landing
  if (( $+commands[uploadserver] )); then
    us_bin="${commands[uploadserver]}"
  elif [[ -x "${HOME}/.local/bin/uploadserver" ]]; then
    us_bin="${HOME}/.local/bin/uploadserver"
  else
    print -u2 -- 'ii: fhttp: required command not found: uploadserver'
    return 1
  fi

  mkdir -p -- "$ldir_val" || { print -u2 -- "ii: fhttp: cannot create ldir: $ldir_val"; return 1; }
  landing="$ldir_val"
  print -r -- ''
  print -r -- "receiving ${base} into ${landing} on 0.0.0.0:${port}; collisions auto-rename to \"<name> (N).ext\"; Ctrl-C to stop"
  "$us_bin" "$port" --bind 0.0.0.0 --directory "$landing"
}

ii_module_fhttp_run() {
  local subcommand="${1:-}"
  if [[ -z "$subcommand" ]]; then
    print -r -- 'usage: ii m fhttp upload   [--os win|lin] [--shell KW] [--lfile PATH] [--rdir DIR] [--lport N] [--pic|-pc [KEYWORD]]'
    print -r -- '       ii m fhttp download [--os win|lin] [--shell KW] [--rfile PATH] [--ldir DIR] [--lport N] [--pic|-pc [KEYWORD]]'
    return 0
  fi
  shift
  case "$subcommand" in
    upload) ii_fhc_upload "$@" ;;
    download) ii_fhc_download "$@" ;;
    *) print -u2 -- "ii: fhttp: unknown subcommand: $subcommand"; return 2 ;;
  esac
}
