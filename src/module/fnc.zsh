# ii-module: fnc
# description: Netcat file delivery; generates target nc commands and runs a local listener

ii_fnc_resolve_var() {
  # Non-empty lowercase shell parameter first, then the live tmux ii_ value.
  local name="$1" val=''
  val="${(P)name:-}"
  if [[ -z "$val" && -n "${TMUX:-}" && $+commands[tmux] -eq 1 ]]; then
    val="$(tmux show-environment "ii_${name}" 2>/dev/null)" || val=''
    val="${val#ii_${name}=}"
  fi
  REPLY="$val"
}

ii_fnc_port_status() {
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

ii_fnc_pick_port() {
  # status is a read-only zsh special parameter; use port_status instead. The nc
  # default list is intentionally non-contiguous (common nc/reverse-shell ports).
  local wanted="${1:-}" port port_status=0 reasons=''
  if [[ -n "$wanted" ]]; then
    ii_fnc_port_status "$wanted" || port_status=$?
    case "$port_status" in
      0) REPLY="$wanted"; return 0 ;;
      2) print -u2 -- "ii: fnc: port $wanted is already in use"; return 1 ;;
      3) print -u2 -- "ii: fnc: cannot bind port $wanted (permission denied)"; return 1 ;;
      *) print -u2 -- "ii: fnc: cannot bind port $wanted"; return 1 ;;
    esac
  fi
  for port in 443 1234 4444 8000 8888 9000 9001 9002 9003 9004; do
    port_status=0
    ii_fnc_port_status "$port" || port_status=$?
    case "$port_status" in
      0) REPLY="$port"; return 0 ;;
      2) reasons+="${reasons:+, }$port in use" ;;
      3) reasons+="${reasons:+, }$port permission denied" ;;
      *) reasons+="${reasons:+, }$port unavailable" ;;
    esac
  done
  print -u2 -- "ii: fnc: no free port in 443,1234,4444,8000,8888,9000-9004 (${reasons})"
  return 1
}

# Payload set root: <module dir>/fnc/payloads, overridable with
# II_FNC_SET_DIR. Layout: <dir>/<mode>/<os>/<shell>/<method>, one command
# template per file using ${ncbin}/${lhost}/${port}/${file} tokens. kl = target
# connects to Kali (download adds -q 0 so the sender quits on stdin EOF); tl =
# target listens and is shell-agnostic, so it lives under the "any" segment.
ii_fnc_set_root() {
  REPLY="${II_FNC_SET_DIR:-${II_MODULE_FILE:A:h}/fnc/payloads}"
}

ii_fnc_shell_default_rdir() {
  # $1 shell segment from a payload label, $2 os; REPLY = default target dir.
  # Unknown segments (e.g. "any") fall back to the os-level default.
  case "$1" in
    powershell) REPLY='$env:temp' ;;
    cmd) REPLY='%TEMP%' ;;
    *) if [[ "${2:-}" == win ]]; then REPLY='%TEMP%'; else REPLY='/tmp'; fi ;;
  esac
}

ii_fnc_join_rfile() {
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

ii_fnc_entry_file() {
  # $1 os, $2 explicit rdir (may be empty), $3 file value, $4 bare flag,
  # $5 label; REPLY = the ${file} value rendered for that entry. Shared by
  # build_catalog and the post-selection variable report so both agree.
  local os="$1" rdir_explicit="$2" file_value="$3" bare="$4" label="$5" rest shell_seg rdir
  if (( bare )); then
    rest="${label#*/}"
    shell_seg="${rest%%/*}"
    if [[ -n "$rdir_explicit" ]]; then rdir="$rdir_explicit"
    else ii_fnc_shell_default_rdir "$shell_seg" "$os"; rdir="$REPLY"; fi
    ii_fnc_join_rfile "$os" "$rdir" "$file_value"
    rdir="$REPLY"
  else
    rdir="$file_value"
  fi
  REPLY="$rdir"
}

ii_fnc_resolve_os() {
  # $1 = explicit --os value (may be empty). Sets REPLY to win|lin. Prompts when
  # interactive (tty or II_PICK_PROMPTS); requires the flag otherwise.
  local val="${(L)${1:-}}"
  if [[ -n "$val" ]]; then
    case "$val" in
      win|w) REPLY=win; return 0 ;;
      lin|l) REPLY=lin; return 0 ;;
      *) print -u2 -- "ii: fnc: unsupported os: $1 (use win or lin)"; return 2 ;;
    esac
  fi
  if [[ -t 0 || -n "${II_PICK_PROMPTS:-}" ]]; then
    if ii_pick_read_line 'target os (win/lin): '; then
      val="${(L)REPLY}"
      case "$val" in
        win|w) REPLY=win; return 0 ;;
        lin|l) REPLY=lin; return 0 ;;
        *) print -u2 -- "ii: fnc: unsupported os: $REPLY (use win or lin)"; return 2 ;;
      esac
    fi
    return 1
  fi
  print -u2 -- 'ii: fnc: --os is required in non-interactive shells'
  return 2
}

# Build the transfer-method catalog for an os, direction and mode from the
# module payload set. $1 os, $2 dir (up|down), $3 mode (kl|tl), $4 ncbin,
# $5 lhost, $6 port, $7 file value (basename when $8 bare=1, full target path
# when 0), $9 explicit rdir (may be empty). Sets II_FNC_CATALOG to
# LABEL<TAB>COMMAND entries sorted by label; each entry renders ${file} with
# the explicit rdir or its own shell's default.
ii_fnc_build_catalog() {
  local os="$1" dir="$2" mode="$3" ncbin="$4" lhost="$5" port="$6" file_value="$7" bare="${8:-0}" rdir_explicit="${9:-}"
  local set_root entry label template
  typeset -g II_FNC_CATALOG=()
  ii_fnc_set_root
  set_root="$REPLY"
  [[ -d "$set_root" ]] || { print -u2 -- "ii: fnc: payload set not found: $set_root"; return 1; }
  ii_pick_set_load "$set_root" "${dir}/${mode}/${os}" "${dir}/${mode}" || {
    print -u2 -- "ii: fnc: no transfer methods for ${dir} ${mode} ${os}"; return 1; }
  # zsh 5.9 list-init of an assoc array collapses to one pair; assign per key.
  typeset -gA II_PICK_VARS=()
  II_PICK_VARS[ncbin]="$ncbin"
  II_PICK_VARS[lhost]="$lhost"
  II_PICK_VARS[port]="$port"
  for entry in "${II_PICK_SET_ENTRIES[@]}"; do
    label="${entry%%$'\t'*}"
    template="${entry#*$'\t'}"
    ii_fnc_entry_file "$os" "$rdir_explicit" "$file_value" "$bare" "$label"
    II_PICK_VARS[file]="$REPLY"
    ii_pick_render "$template"
    II_FNC_CATALOG+=("$label"$'\t'"$REPLY")
  done
}

# $1 os, $2 file value, $3 bare flag, rest = candidate labels. REPLY = distinct
# "shell=default" pairs (joined target paths when bare) in label order.
ii_fnc_default_summary() {
  local os="$1" fname="$2" bare="$3"; shift 3
  local -a segs=()
  local label rest seg rdir out=''
  for label in "$@"; do
    rest="${label#*/}"
    seg="${rest%%/*}"
    [[ " $segs " == *" $seg "* ]] && continue
    segs+=("$seg")
    ii_fnc_shell_default_rdir "$seg" "$os"
    rdir="$REPLY"
    if (( bare )); then
      ii_fnc_join_rfile "$os" "$rdir" "$fname"
      rdir="$REPLY"
    fi
    out+="${out:+ }$seg=$rdir"
  done
  REPLY="$out"
}

# Run the Kali-side backend. $1 dir, $2 mode, $3 port, $4 lhost, $5 rhost,
# $6 lfile, $7 outfile, $8 bytes, $9 base (target filename). KLTC listens; TLKC
# dials rhost and retries until the target listener accepts (a refused connect
# fails before any data flows, so the wait is safe).
ii_fnc_run_backend() {
  local dir="$1" mode="$2" port="$3" lhost="$4" rhost="$5" lfile="$6" outfile="$7" bytes="$8" base="$9"
  (( $+commands[nc] )) || { print -u2 -- 'ii: fnc: required command not found: nc'; return 1; }
  if [[ "$mode" == kl ]]; then
    if [[ "$dir" == up ]]; then
      # -q 0: quit after the file is fully sent (stdin EOF); the target receiver
      # exits on the resulting EOF. Ctrl-C aborts at any time.
      print -r -- "sending ${lfile##*/} (${bytes} bytes) on 0.0.0.0:${port}; listener auto-exits after transfer; verify the target file is ${bytes} bytes"
      nc -l -p "$port" -q 0 <"$lfile"
    else
      # The target command carries -q 0 so the sender quits after sending; this
      # listener then exits on the resulting EOF. Ctrl-C aborts at any time.
      print -r -- "receiving ${base} into ${outfile} on 0.0.0.0:${port}; both sides auto-exit when the transfer finishes"
      nc -l -p "$port" -q 0 >"$outfile"
    fi
    return $?
  fi
  if [[ "$dir" == up ]]; then
    print -r -- "connecting to ${rhost}:${port} (waiting for target listener; Ctrl-C to abort)..."
    until nc -q 0 "$rhost" "$port" <"$lfile" 2>/dev/null; do sleep 1; done
    print -r -- "sent ${bytes} bytes to ${rhost}:${port}"
  else
    print -r -- "connecting to ${rhost}:${port} (waiting for target listener; Ctrl-C to abort)..."
    until nc -q 0 "$rhost" "$port" >"$outfile" 2>/dev/null; do sleep 1; done
    print -r -- "received ${base} into ${outfile}"
  fi
}

ii_fnc_loot_name() {
  # $1 dir, $2 base filename; REPLY = next free path using uploadserver's "(N)" scheme.
  local dir="$1" base="$2" stem ext candidate n=0
  stem="${base%.*}"
  ext="${base##*.}"
  [[ "$stem" == "$base" ]] && ext=''
  candidate="${dir}/${base}"
  while [[ -e "$candidate" ]]; do
    n=$((n+1))
    if [[ -n "$ext" && "$ext" != "$base" ]]; then
      candidate="${dir}/${stem} (${n}).${ext}"
    else
      candidate="${dir}/${base} (${n})"
    fi
  done
  REPLY="$candidate"
}

ii_fnc_upload() {
  # Storage locals use _val suffixes so they do not shadow the globals that
  # ii_fnc_resolve_var looks up dynamically.
  local os_val='' shell_kw='' nc_path_val='' lfile_val='' rdir_val='' lport_val='' pic=0 pic_keyword='' connect=0 picked=''
  while (( $# )); do
    case "$1" in
      --os) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --os needs a value'; return 2; }; os_val="$2"; shift ;;
      --shell) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --shell needs a value'; return 2; }; shell_kw="$2"; shift ;;
      --nc-path) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --nc-path needs a value'; return 2; }; nc_path_val="$2"; shift ;;
      --lfile) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --lfile needs a value'; return 2; }; lfile_val="$2"; shift ;;
      --rdir) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --rdir needs a value'; return 2; }; rdir_val="$2"; shift ;;
      --lport) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --lport needs a value'; return 2; }; lport_val="$2"; shift ;;
      --pic|-pc) pic=1; if (( $# > 1 )) && [[ "$2" != --* ]]; then pic_keyword="$2"; shift; fi ;;
      --connect) connect=1 ;;
      *) print -u2 -- "ii: fnc: unknown upload option: $1"; return 2 ;;
    esac
    shift
  done
  local mode=kl
  (( connect )) && mode=tl

  # KLTC: target connects to Kali, so lhost is required. TLKC: Kali dials the
  # target, so rhost (target IP) is required instead.
  local lhost_val='' rhost_val=''
  if [[ "$mode" == kl ]]; then
    ii_fnc_resolve_var lhost
    lhost_val="$REPLY"
    [[ -n "$lhost_val" ]] || { print -u2 -- 'ii: fnc: lhost is not set; use ii s lhost <ip>'; return 1; }
  else
    ii_fnc_resolve_var rhost
    rhost_val="$REPLY"
    [[ -n "$rhost_val" ]] || { print -u2 -- 'ii: fnc: rhost is not set (target IP for --connect); use ii s rhost <ip>'; return 1; }
  fi

  ii_fnc_resolve_os "$os_val" || return $?
  local os="$REPLY"

  # nc_path is optional; default by os. Only the nc/powershell-nc methods
  # reference it (as ${ncbin}); powercat/dev-tcp/busybox use their own binary.
  if [[ -z "$nc_path_val" ]]; then
    ii_fnc_resolve_var nc_path
    nc_path_val="$REPLY"
  fi
  if [[ -z "$nc_path_val" ]]; then
    if [[ "$os" == win ]]; then nc_path_val='nc.exe'; else nc_path_val='nc'; fi
  fi

  if [[ -z "$lfile_val" ]]; then
    ii_fnc_resolve_var lfile
    lfile_val="$REPLY"
  fi
  if [[ -z "$lfile_val" ]]; then
    if ii_zsh_pick_local_file fnc 'nc64:nc64*.exe' 'nc32:nc32*.exe' 'kerberoas:kerberoast*'; then
      lfile_val="$REPLY"
    else
      print -u2 -- 'ii: fnc: no file selected'
      return 1
    fi
  fi
  [[ -f "$lfile_val" ]] || { print -u2 -- "ii: fnc: lfile is not a regular file: $lfile_val"; return 1; }
  local file_name="${lfile_val##*/}"

  if [[ -z "$rdir_val" ]]; then
    ii_fnc_resolve_var rdir
    rdir_val="$REPLY"
  fi

  # KLTC probes the local port (Kali listens). TLKC: the listener is on the
  # target, so a local bind test is meaningless; use an explicit lport or 443.
  local port
  if [[ "$mode" == tl ]]; then
    if [[ -n "$lport_val" ]]; then port="$lport_val"; else port=443; fi
  else
    ii_fnc_pick_port "$lport_val" || return 1
    port="$REPLY"
  fi

  # picked is already declared at the top of this function; a second `local`
  # redeclaration makes zsh print its value to stdout.
  local bytes header entry
  bytes="$(wc -c <"$lfile_val" | tr -d '[:space:]')"
  if [[ "$os" == win ]]; then header='[ Windows ]'; else header='[ Linux ]'; fi

  ii_fnc_build_catalog "$os" up "$mode" "$nc_path_val" "$lhost_val" "$port" "$file_name" 1 "$rdir_val" || return 1
  local -a candidates=("${II_FNC_CATALOG[@]}")
  ii_pick_filter_entries "$shell_kw" "${candidates[@]}"
  candidates=("${II_PICK_FILTERED[@]}")
  (( ${#candidates} )) || { print -u2 -- "ii: fnc: no transfer methods match '$shell_kw' for $os"; return 2; }

  # Without an explicit rdir each candidate renders with its own shell default;
  # confirm the distinct defaults once when interactive.
  if [[ -z "$rdir_val" ]] && [[ -t 0 || -n "${II_PICK_PROMPTS:-}" ]]; then
    ii_fnc_default_summary "$os" "$file_name" 1 "${candidates[@]%%$'\t'*}"
    print -r -- "target rdir defaults: $REPLY"
    if ii_pick_read_line 'confirm [Enter] or type new value> '; then
      if [[ -n "$REPLY" ]]; then
        rdir_val="$REPLY"
        ii_fnc_build_catalog "$os" up "$mode" "$nc_path_val" "$lhost_val" "$port" "$file_name" 1 "$rdir_val" || return 1
        candidates=("${II_FNC_CATALOG[@]}")
        ii_pick_filter_entries "$shell_kw" "${candidates[@]}"
        candidates=("${II_PICK_FILTERED[@]}")
      fi
    fi
  fi

  if (( pic )); then
    ii_pick_method fnc "$pic_keyword" "${candidates[@]}" || return $?
    picked="$REPLY"
    ii_fnc_entry_file "$os" "$rdir_val" "$file_name" 1 "$II_PICK_METHOD_LABEL"
    II_PICK_VARS[file]="$REPLY"
    ii_pick_report_vars
    if ii_zsh_clip_copy "$picked"; then print -r -- "copied ${II_PICK_METHOD_LABEL} to clipboard"
    else print -u2 -- 'ii: fnc: clipboard copy failed; command follows'; print -r -- "$picked"; fi
  else
    ii_pick_path_flow fnc "${candidates[@]}" || return $?
    if [[ "$II_PICK_PATH_MODE" == copy ]]; then
      picked="$REPLY"
      ii_fnc_entry_file "$os" "$rdir_val" "$file_name" 1 "$II_PICK_METHOD_LABEL"
      II_PICK_VARS[file]="$REPLY"
      ii_pick_report_vars
      if ii_zsh_clip_copy "$picked"; then print -r -- "copied ${II_PICK_METHOD_LABEL} to clipboard"
      else print -u2 -- 'ii: fnc: clipboard copy failed; command follows'; print -r -- "$picked"; fi
    else
      if ii_zsh_color_enabled; then
        print -r -- $'\e[35m'"$header"$'\e[0m'
      else
        print -r -- "$header"
      fi
      for entry in "${II_PICK_PRINT_ENTRIES[@]}"; do print -r -- "${entry#*$'\t'}"; done
    fi
  fi

  ii_fnc_run_backend up "$mode" "$port" "$lhost_val" "$rhost_val" "$lfile_val" '' "$bytes" "$file_name"
}

ii_fnc_download() {
  local os_val='' shell_kw='' nc_path_val='' rfile_val='' ldir_val='' lport_val='' pic=0 pic_keyword='' connect=0 picked=''
  while (( $# )); do
    case "$1" in
      --os) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --os needs a value'; return 2; }; os_val="$2"; shift ;;
      --shell) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --shell needs a value'; return 2; }; shell_kw="$2"; shift ;;
      --nc-path) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --nc-path needs a value'; return 2; }; nc_path_val="$2"; shift ;;
      --rfile) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --rfile needs a value'; return 2; }; rfile_val="$2"; shift ;;
      --ldir) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --ldir needs a value'; return 2; }; ldir_val="$2"; shift ;;
      --lport) [[ $# -gt 1 ]] || { print -u2 -- 'ii: fnc: --lport needs a value'; return 2; }; lport_val="$2"; shift ;;
      --pic|-pc) pic=1; if (( $# > 1 )) && [[ "$2" != --* ]]; then pic_keyword="$2"; shift; fi ;;
      --connect) connect=1 ;;
      *) print -u2 -- "ii: fnc: unknown download option: $1"; return 2 ;;
    esac
    shift
  done
  local mode=kl
  (( connect )) && mode=tl

  local lhost_val='' rhost_val=''
  if [[ "$mode" == kl ]]; then
    ii_fnc_resolve_var lhost
    lhost_val="$REPLY"
    [[ -n "$lhost_val" ]] || { print -u2 -- 'ii: fnc: lhost is not set; use ii s lhost <ip>'; return 1; }
  else
    ii_fnc_resolve_var rhost
    rhost_val="$REPLY"
    [[ -n "$rhost_val" ]] || { print -u2 -- 'ii: fnc: rhost is not set (target IP for --connect); use ii s rhost <ip>'; return 1; }
  fi

  ii_fnc_resolve_os "$os_val" || return $?
  local os="$REPLY"

  if [[ -z "$nc_path_val" ]]; then
    ii_fnc_resolve_var nc_path
    nc_path_val="$REPLY"
  fi
  if [[ -z "$nc_path_val" ]]; then
    if [[ "$os" == win ]]; then nc_path_val='nc.exe'; else nc_path_val='nc'; fi
  fi

  if [[ -z "$rfile_val" ]]; then
    ii_fnc_resolve_var rfile
    rfile_val="$REPLY"
  fi
  [[ -n "$rfile_val" ]] || { print -u2 -- 'ii: fnc: rfile is required (target file path); use --rfile PATH'; return 1; }

  # A bare filename (no / and no \) is joined per candidate with its shell
  # default target dir; a full path is used as-is.
  local bare=0
  if [[ "$rfile_val" != */* && "$rfile_val" != *\\* ]]; then bare=1; fi

  local base="${rfile_val##*/}"
  base="${base##*\\}"

  if [[ -z "$ldir_val" ]]; then
    ii_fnc_resolve_var ldir
    ldir_val="$REPLY"
  fi
  if [[ -z "$ldir_val" ]]; then
    ldir_val="$(pwd)/ii-loot"
  fi

  local port
  if [[ "$mode" == tl ]]; then
    if [[ -n "$lport_val" ]]; then port="$lport_val"; else port=443; fi
  else
    ii_fnc_pick_port "$lport_val" || return 1
    port="$REPLY"
  fi

  mkdir -p -- "$ldir_val" || { print -u2 -- "ii: fnc: cannot create ldir: $ldir_val"; return 1; }
  ii_fnc_loot_name "$ldir_val" "$base"
  local outfile="$REPLY"

  # picked is already declared at the top of this function; a second `local`
  # redeclaration makes zsh print its value to stdout.
  local header entry
  if [[ "$os" == win ]]; then header='[ Windows ]'; else header='[ Linux ]'; fi

  ii_fnc_build_catalog "$os" down "$mode" "$nc_path_val" "$lhost_val" "$port" "$rfile_val" "$bare" '' || return 1
  local -a candidates=("${II_FNC_CATALOG[@]}")
  ii_pick_filter_entries "$shell_kw" "${candidates[@]}"
  candidates=("${II_PICK_FILTERED[@]}")
  (( ${#candidates} )) || { print -u2 -- "ii: fnc: no transfer methods match '$shell_kw' for $os"; return 2; }

  if (( bare )) && [[ -t 0 || -n "${II_PICK_PROMPTS:-}" ]]; then
    ii_fnc_default_summary "$os" "$base" 1 "${candidates[@]%%$'\t'*}"
    print -r -- "target rfile defaults: $REPLY"
    if ii_pick_read_line 'confirm [Enter] or type new value> '; then
      if [[ -n "$REPLY" ]]; then
        rfile_val="$REPLY"
        bare=0
        ii_fnc_build_catalog "$os" down "$mode" "$nc_path_val" "$lhost_val" "$port" "$rfile_val" 0 '' || return 1
        candidates=("${II_FNC_CATALOG[@]}")
        ii_pick_filter_entries "$shell_kw" "${candidates[@]}"
        candidates=("${II_PICK_FILTERED[@]}")
      fi
    fi
  fi

  if (( pic )); then
    ii_pick_method fnc "$pic_keyword" "${candidates[@]}" || return $?
    picked="$REPLY"
    ii_fnc_entry_file "$os" '' "$rfile_val" "$bare" "$II_PICK_METHOD_LABEL"
    II_PICK_VARS[file]="$REPLY"
    ii_pick_report_vars
    if ii_zsh_clip_copy "$picked"; then print -r -- "copied ${II_PICK_METHOD_LABEL} to clipboard"
    else print -u2 -- 'ii: fnc: clipboard copy failed; command follows'; print -r -- "$picked"; fi
  else
    ii_pick_path_flow fnc "${candidates[@]}" || return $?
    if [[ "$II_PICK_PATH_MODE" == copy ]]; then
      picked="$REPLY"
      ii_fnc_entry_file "$os" '' "$rfile_val" "$bare" "$II_PICK_METHOD_LABEL"
      II_PICK_VARS[file]="$REPLY"
      ii_pick_report_vars
      if ii_zsh_clip_copy "$picked"; then print -r -- "copied ${II_PICK_METHOD_LABEL} to clipboard"
      else print -u2 -- 'ii: fnc: clipboard copy failed; command follows'; print -r -- "$picked"; fi
    else
      if ii_zsh_color_enabled; then
        print -r -- $'\e[35m'"$header"$'\e[0m'
      else
        print -r -- "$header"
      fi
      for entry in "${II_PICK_PRINT_ENTRIES[@]}"; do print -r -- "${entry#*$'\t'}"; done
    fi
  fi

  ii_fnc_run_backend down "$mode" "$port" "$lhost_val" "$rhost_val" '' "$outfile" '' "$base"
}

ii_module_fnc_run() {
  local subcommand="${1:-}"
  if [[ -z "$subcommand" ]]; then
    print -r -- 'usage: ii m fnc upload   [--os win|lin] [--shell KW] [--nc-path PATH] [--lfile P] [--rdir D] [--lport N] [--pic|-pc [KEYWORD]] [--connect]'
    print -r -- '       ii m fnc download [--os win|lin] [--shell KW] [--nc-path PATH] [--rfile P] [--ldir D] [--lport N] [--pic|-pc [KEYWORD]] [--connect]'
    return 0
  fi
  shift
  case "$subcommand" in
    upload) ii_fnc_upload "$@" ;;
    download) ii_fnc_download "$@" ;;
    *) print -u2 -- "ii: fnc: unknown subcommand: $subcommand"; return 2 ;;
  esac
}
