# Native tmux integration

Sourcing ii inside tmux installs three server-level items automatically, each
independently:

1. A native command alias named `ii` for tmux's `Prefix + :` prompt. Enter
   exactly `ii` to open the execute popup; enter `ii pic` to open the copy
   popup. The normal `Prefix + :` binding stays native or user-defined, except
   when migrating an explicitly recognized old ii adapter.
2. A shortcut leader key in the prefix table, `Prefix + u` by default, bound to
   `switch-client -T ii-shortcuts`.
3. The `ii-shortcuts` key table: `p` opens the copy popup, `e` opens the
   execute popup.

The popups use the same input editor as shell `ii pie`, but resolve only session
variables and act on the originating pane instead of evaluating inside the
popup. Execute mode requires `y` confirmation and never copies; copy mode
renders and copies without touching the pane. Shell `ii pie` uses current-shell
rendering/eval and accepts Enter too; the entrypoints are not behaviorally
identical.

## Configuration and scope

```zsh
export II_TMUX_INTEGRATION=1        # enabled unless 0
export II_TMUX_INTEGRATION_FORCE=0  # replace conflicting items only with 1
export II_TMUX_LEADER_KEY=u         # single key name, no spaces
```

Set these before loading. Setting integration to `0` skips setup; it does not
remove already installed items. There is no per-session enable/disable command.
All three items are server-wide; session `ii_*` variables are session-scoped,
and workflow lane memory is a separate session option.

## Installation and refresh rules

[ii_zsh_tmux_ensure](../src/zsh/lib/ordinary_tmux.zsh) checks tmux availability
and an executable `${II_ZSH_ROOT}/script/ii-tmux-popup`, scans all
`command-alias[]` entries, reads the marker:

```text
@ii_integration_marker = version=4 index=INDEX leader=KEY helper=ABSOLUTE_HELPER_PATH
```

and inspects the leader key and both shortcut-table bindings. `version=4` is
the integration schema, not product version `0.2.14`. The plugin repairs a
missing executable bit on that helper (and on `ii-go`) while sourcing, before
this check runs; when repair is impossible, for example on a read-only install,
the check fails with its notice.

An exact match of marker, alias value, leader binding and both shortcut
bindings keeps everything and performs legacy cleanup only. Otherwise each item
is handled separately:

| Item | Observed state | Source-time behavior |
| --- | --- | --- |
| Alias | No alias named `ii` | Install at first unused index starting at 100 |
| Alias | Alias at marker index recognized as ii-owned | Replace with current helper path/title |
| Alias | Other `ii` alias and force `1` | Replace that alias at its existing index |
| Alias | Other `ii` alias without force | Preserve; issue one conflict notice per schema/helper/item |
| Leader | Key unbound, or bound to the owned `switch-client -T ii-shortcuts`, or force `1` | Bind `switch-client -T ii-shortcuts` |
| Leader | Bound to a foreign command without force | Preserve; issue one conflict notice |
| Leader | Configured key changed since marker | Unbind the previously owned leader key |
| Shortcuts | `p`/`e` match, or are unbound/owned, or force `1` | Bind the display-popup commands |
| Shortcuts | Foreign binding without force | Preserve; issue one conflict notice |

The generated alias includes the product version in its title and ends at the
absolute helper path. Current ownership detection recognizes legacy strings
`__tmux_popup`, `ii-tmux-input`, or `ii-tmux-pice`; it does **not** generally
recognize an outdated alias using the current `ii-tmux-popup` name. A version
or path change can therefore show `conflict` rather than refresh automatically.
Inspect `ii tmux status`; use explicit force on reload only if replacing that
alias is intended. The marker alone does not authorize arbitrary overwrites.

`@ii_integration_conflict_notice` suppresses repeated notices for a
schema/helper/item triple. Setup failure is reported but does not prevent the
plugin from loading. Multiple installs on one server share the same alias name;
there is no automatic per-pane choice of plugin installation.

## Alias, bindings and popup process

Installed forms (flattened package layout in releases):

```text
ii=display-popup -EE -T 'ii payload VERSION' -w 90% -h 90%
   -d '#{pane_current_path}' ABSOLUTE_HELPER
Prefix + u: switch-client -T ii-shortcuts
ii-shortcuts p: display-popup -EE -T "ii pic VERSION" -d "#{pane_current_path}"
   -h "90%" -w "90%" ABSOLUTE_HELPER pic
ii-shortcuts e: display-popup -EE -T "ii pie VERSION" ... ABSOLUTE_HELPER pie
```

`display-popup` format-expands only its `-d` and `-T` arguments, never its
command arguments, so the helper path is passed bare with no pane/session
formats. `src/zsh/script/ii-tmux-popup` is the source helper; release packages
install it at `script/ii-tmux-popup`. `--version` prints the helper version. On
terminal stdin it re-execs interactive Zsh with `-f` when needed, sources ii
with automatic integration disabled, then enters `ii_zsh_tmux_popup [mode]
[pane_id] [session_id]`. Modes are `pic`/`copy` (copy) and `pie`/`execute`
(default); an unknown mode is rejected before input is read.

In execute mode without explicit pane/session arguments, the helper resolves its
origin from the popup process's own tmux context: the session number comes from
the `TMUX` environment variable (`socket,pid,session-number`) and the pane is
the active window's active pane of that session. An explicitly supplied pane
must match `%N`; a missing or dead target aborts before input.

Input uses ZLE (`Enter` submit, `Alt-Enter` newline, Esc or complete `:q`/`:q!`
cancel); streamed input supports EOF/`:w`. It does not read a prior tmux buffer.
Editor cancellation returns success from the popup, empty input is rejected,
and a declined send returns failure. Details of input are in
[payloads.md](payloads.md#pasted-input).

The execute popup displays target pane/window, foreground command, render report
and body. Missing values remain visible and produce an execute-anyway warning.
`Send and execute? [y/N]` accepts only `y`/`Y`. The copy popup shows the same
report/body and ends with a success line after the clipboard write.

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
installed/missing/stale/conflict state, command name, helper path, shortcut
leader state with its key, shortcut table state, and Prefix binding
classification. Calling status is read-only; loading the plugin beforehand
can already have performed setup. Tests are mapped in [testing.md](testing.md).
