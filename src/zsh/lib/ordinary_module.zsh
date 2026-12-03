# Zsh-owned loadable module framework. Modules are plain Zsh feature packages
# under II_MODULE_DIR; this route never starts the Go combo helper.

typeset -gA II_MODULE_LOADED=()
# Absolute path of the module file currently being sourced; modules use it to
# locate data directories (payload sets) next to their .zsh file.
typeset -g II_MODULE_FILE=''

ii_zsh_module_root() {
  local root="${II_MODULE_DIR:-${II_ROOT}/module}"
  [[ -d "$root" ]] || {
    print -u2 -- "ii: module directory not found: $root"
    return 1
  }
  print -r -- "${root:A}"
}

ii_zsh_module_names() {
  local root="$1"
  (cd "$root" && find . -maxdepth 1 -type f -name '*.zsh' ! -name '.*' -print \
    | sed 's#^\./##; s#\.zsh$##' | LC_ALL=C sort)
}

ii_zsh_module_name_valid() {
  [[ "$1" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]]
}

ii_zsh_module_path() {
  local root="$1" name="$2" absolute
  ii_zsh_module_name_valid "$name" || {
    print -u2 -- "ii: invalid module name: $name"
    return 2
  }
  absolute="${root}/${name}.zsh"
  [[ -f "$absolute" && ! -L "$absolute" ]] || {
    print -u2 -- "ii: unknown module: $name"
    return 2
  }
  print -r -- "${absolute:A}"
}

ii_zsh_module_identity() {
  local file="$1" name="$2" first
  first="$(head -n 1 -- "$file")"
  [[ "$first" == "# ii-module: $name" ]] || {
    print -u2 -- "ii: invalid module identity: $name"
    return 2
  }
}

ii_zsh_module_description() {
  awk '
    NR == 1 { next }
    $0 !~ /^#/ { exit }
    $0 ~ /^# description:[[:space:]]*/ {
      sub(/^# description:[[:space:]]*/, "")
      print
      exit
    }
  ' "$1"
}

ii_zsh_module_entry() {
  REPLY="ii_module_${1//-/_}_run"
}

ii_zsh_module_load() {
  # Local names must avoid zsh special parameter pairs (path, module_path).
  local root="$1" name="$2" module_file
  [[ -n "${II_MODULE_LOADED[$name]:-}" ]] && return 0
  module_file="$(ii_zsh_module_path "$root" "$name")" || return
  ii_zsh_module_identity "$module_file" "$name" || return
  II_MODULE_FILE="$module_file"
  source "$module_file"
  ii_zsh_module_entry "$name"
  (( $+functions[$REPLY] )) || {
    print -u2 -- "ii: module entry missing: $name"
    return 2
  }
  II_MODULE_LOADED[$name]=1
}

ii_zsh_module_list() {
  local pattern="${(L)${1:-}}" name description root
  root="$(ii_zsh_module_root)" || return
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    [[ -z "$pattern" || "${(L)name}" == *"$pattern"* ]] || continue
    ii_zsh_print_key "$name"
    description="$(ii_zsh_module_description "${root}/${name}.zsh")"
    print -r -- "$description"
  done < <(ii_zsh_module_names "$root")
}

ii_zsh_module_invoke() {
  local name="$1" root
  shift
  [[ -n "$name" ]] || return 2
  root="$(ii_zsh_module_root)" || return
  ii_zsh_module_load "$root" "$name" || return
  ii_zsh_module_entry "$name"
  "$REPLY" "$@"
}

ii_zsh_cmd_module() {
  local command="${1:-}"
  shift 2>/dev/null || true
  case "$command" in
    ml)
      ii_zsh_module_list "$@"
      ;;
    m|module)
      if (( $# == 0 )); then
        ii_zsh_help_print module
      elif [[ "$1" == ls ]]; then
        shift
        ii_zsh_module_list "$@"
      else
        ii_zsh_module_invoke "$@"
      fi
      ;;
    *)
      print -u2 -- "ii: unsupported module command: $command"
      return 2
      ;;
  esac
}
