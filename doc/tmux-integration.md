# Native tmux integration

Sourcing ii inside tmux installs a server-level native command alias named
`ii`. Use `Prefix + :`, then enter exactly `ii` in tmux's command prompt.
The normal `Prefix + :` binding stays native or user-defined, except when
migrating an explicitly recognized old ii adapter.

The alias opens the Zsh input popup. It uses the same input editor as shell
`ii pie`, but resolves only session variables and sends to the originating pane
instead of evaluating inside the popup. It requires `y` confirmation and never
copies. Shell `ii pie` uses current-shell rendering/eval and accepts Enter too;
the two entrypoints are not behaviorally identical.

## Configuration and scope

```zsh
export II_TMUX_INTEGRATION=1        # enabled unless 0
export II_TMUX_INTEGRATION_FORCE=0  # replace conflicting ii alias only with 1
```

Set these before loading. Setting integration to `0` skips setup; it does not
remove an already installed alias. There is no per-session enable/disable
command. The alias is server-wide, session `ii_*` variables are session-scoped,
and workflow lane memory is a separate session option.

## Installation and refresh rules

[ii_zsh_tmux_ensure](../src/zsh/lib/ordinary_tmux.zsh) checks tmux availability
and an executable `${II_ZSH_ROOT}/script/ii-tmux-popup`, scans all
`command-alias[]` entries and reads the marker:

```text
@ii_integration_marker = version=3 index=INDEX helper=ABSOLUTE_HELPER_PATH
```

`version=3` is the integration schema, not product version `0.2.12`. The plugin
repairs a missing executable bit on that helper (and on `ii-go`) while sourcing,
before this check runs; when repair is impossible, for example on a read-only
install, the check fails with its notice.

| Observed state | Source-time behavior |
| --- | --- |
| Outside tmux or integration disabled | Skip |
| Marker and generated alias exactly match | Keep alias; perform legacy cleanup |
| No alias named `ii` | Install at first unused index starting at 100 |
| Alias at marker index recognized as legacy ii-owned | Replace with current helper |
| Other `ii` alias and force `1` | Replace that alias at its existing index |
| Other `ii` alias without force | Preserve; issue one conflict notice per schema/helper |

The generated alias includes the product version in its title and the absolute
helper path. Current ownership detection recognizes legacy strings
`__tmux_popup`, `ii-tmux-input`, or `ii-tmux-pice`; it does **not** generally
recognize an outdated alias using the current `ii-tmux-popup` name. A version
or path change can therefore show `conflict` rather than refresh automatically.
Inspect `ii tmux status`; use explicit force on reload only if replacing that
alias is intended. The marker alone does not authorize arbitrary overwrites.

`@ii_integration_conflict_notice` suppresses repeated notices for a schema/helper
pair. Setup failure is reported but does not prevent the plugin from loading.
Multiple installs on one server share the same alias name; there is no automatic
per-pane choice of plugin installation.

## Alias and popup process

Conceptual alias expansion (installed paths use the flattened package layout):

```text
ii=display-popup -EE -T 'ii pie VERSION' -w 90% -h 90%
   -d '#{pane_current_path}' ABSOLUTE_HELPER
   execute '#{pane_id}' '#{session_id}'
```

`src/zsh/script/ii-tmux-popup` is the source helper; release packages install it
at `script/ii-tmux-popup`. `--version` prints the helper version. On terminal
stdin it re-execs interactive Zsh with `-f` when needed, sources ii with automatic
integration disabled, then enters `ii_zsh_tmux_popup`. `execute` is the only
supported popup mode. No legacy copy-mode popup helper is packaged.

Input uses ZLE (`Enter` submit, `Alt-Enter` newline, Esc or complete `:q`/`:q!`
cancel); streamed input supports EOF/`:w`. It does not read a prior tmux buffer.
Editor cancellation returns success from the popup, empty input is rejected,
and a declined send returns failure. Details of input are in
[payloads.md](payloads.md#pasted-input).

The popup displays target pane/window, foreground command, render report and
body. Missing values remain visible and produce an execute-anyway warning.
`Send and execute? [y/N]` accepts only `y`/`Y`.

Before sending, the helper verifies the pane ID, pinned session and alive state.
It loads body bytes into a named tmux buffer, pastes with buffer deletion, and
sends one final Enter. Payload bytes are not embedded in `send-keys` arguments.
A missing/changed pane or failed load/paste/Enter aborts with a diagnostic.
A paste can succeed before Enter fails; `-EE` keeps unsuccessful popups visible.
Pane identity checks do not establish prompt readiness or command completion.

## Legacy migration and status

After successful setup (including an exact existing match), ii restores the
native command prompt only if the existing binding matches its old
`ii pice`/`ii-tmux-pice` dispatcher signature. It removes global
`@ii_colon_binding`, `@ii_colon_binding_saved`, and session `@ii_dispatch_enabled`
options. Unrelated custom bindings are preserved.

```zsh
ii tmux status
```

Status reports server socket, configured default/disabled/force mode, alias
installed/missing/stale/conflict state, command name, helper and Prefix binding
classification. Calling status is read-only; loading the plugin beforehand
can already have performed setup. Tests are mapped in [testing.md](testing.md).
