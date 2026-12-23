# Commands and variables

Install using the [root README](../README.md). For a source checkout, source
`src/zsh/ii.plugin.zsh` in Zsh. Variable commands require a running tmux session.
Help and version do not require Go or tmux. Payload actions are described in
[payloads.md](payloads.md).

## Command reference

| Command | Aliases / forms | Behavior |
| --- | --- | --- |
| `ii set NAME VALUE` | `ii s NAME VALUE` | Set one value |
| `ii set NAME=VALUE ...` | `ii s NAME=VALUE ...`, `ii s:NAME=VALUE,NAME=VALUE` | Set assignments in order |
| `ii set NAME[,NAME...] --from-shell` | `ii ss NAME[,NAME...]`, `ii s:NAME --from-shell` | Import named shell variables |
| `ii set --from-shell --all` | `ii sha` | Import non-empty defaults only |
| `ii set --from-file [PATH]` | `ii sf [PATH]` | Import a dotenv file; default `.env` |
| `ii set -d [INTERFACE]` | `ii s:lhost -d [INTERFACE]` | Detect IPv4; default `tun0` |
| `ii set rhost VALUE` | `ii sr VALUE`, `ii s:rhost=VALUE` | Set rhost, optionally auto-detect lhost |
| `ii load` | `ii l` | Export session values into this shell |
| `ii load --all-pane` | `ii la` | Review and dispatch loads to panes in this window |
| `ii unset NAME ...` | `ii u NAME ...` | Remove tmux entries and both shell case forms |
| `ii unset -a` | `ii u -a` | Confirm removal of all session `ii_` entries |
| `ii list [PATTERN]` | `ii ls`, `ii variable`, `ii vars`, `ii var`, `ii v` | List non-empty entries, optionally filtering names |
| `ii v --out [PATH]` | `ii vo [PATH]`, `ii voc [PATH]` | Write or merge a shell-sourceable file; default `.env` |
| `ii get FILTER` | `ii g FILTER`, `ii g:FILTER`, `ii gr`, `ii gl` | Select, copy and print a value; `gr`/`gl` mean rhost/lhost |
| `ii ve` | — | fzf variable selector, edit, add and copy (variable edit) |
| `ii clip backend [auto\|BACKEND]` | `ii clipboard backend ...` | Inspect or configure clipboard policy |
| `ii clip doctor` | `ii clipboard doctor` | Interactive clipboard diagnostic |
| `ii m [NAME] [ARGS...]` | `ii module ...` | Invoke a loadable module; no arguments prints module help |
| `ii ml [PATTERN]` | `ii m ls [PATTERN]` | List modules with descriptions |
| `ii tmux status` | `ii tmux` | Read-only alias, shortcut leader and table status |
| `ii version` | `ii -v`, `ii --version` | Read root/package `VERSION` |
| `ii help [TOPIC]` | `ii h`, `ii -h`, `ii --help` | Static public help |

`ii` with no arguments prints top-level help. `ii sh` is not a current alias;
use `ii ss` or `ii sha`. Unknown commands return status 2. See [help.md](help.md)
for help-topic fallback, which differs from unknown-command handling. Module
file contracts and state locations are documented in [modules.md](modules.md).

## State and names

The shared store is the **current tmux session** environment, with names such
as `ii_rhost`. `ii s` writes that store and exports the value into its calling
shell. Other existing shells retain their values until explicitly loaded.
There is no daemon, automatic prompt synchronization, or persistent state file.

Names normalize to lowercase; `r` maps to `rhost`, `l` to `lhost`, `d` to
`domain`, `user`/`username` to `usert`, and `passwd`/`password` to `passt`.
The normalized name must match `[a-z_][a-z0-9_]*`. Use public names without
`ii_`; internal namespace handling is not an uppercase `II_` alias contract.

Default names shown by the selector and used by `--from-shell --all`:

```text
domain lhost rhost lport rport
user1 pass1 user2 pass2 user3 pass3 user4 pass4 user5 pass5
cuser cpass tuser tpass directs
```

Custom names are supported. Defaults are not exported merely by loading the
plugin. `II_EXPORT_CASE=lower` (default), `upper`, or `both` controls export
names for set/load. Unset removes both lowercase and uppercase shell names.

```zsh
ii s lhost 192.0.2.10
ii s rport 443
ii s domain example.test
ii s usert=alice passt='example value'
ii ls
ii ls host
ii l
```

Empty values unset entries. `NAME VALUE` preserves a literal comma in VALUE;
the assignment form splits comma-separated pieces, even if the shell argument
was quoted. Multiple changes are sequential, not transactional: an error can
leave earlier writes applied.

Explicitly setting non-empty `rhost` or `rhosts` optionally detects `lhost`
using `ip -4 -o addr show dev INTERFACE`. Automatic detection defaults to `tun0`
and can be disabled with `II_AUTO_DETECT_LHOST=0`. A detection failure leaves
the already-set remote host in place; in an interactive terminal ii then
prompts for `lhost`, and an empty answer (or no terminal) leaves `lhost`
unchanged. Import paths do not invoke this automatic
detection; explicit `ii s -d` reports detection failure directly.

## Import and load

```zsh
usert=alice ii ss usert
ii ss usert,passt
ii sha
ii sf ./target.env
ii l
ii la
```

`--from-shell` chooses an existing lowercase parameter before uppercase,
including when the lowercase value is empty. An empty lowercase value therefore
does not fall through to a non-empty uppercase value. Missing named parameters
produce a stderr diagnostic and failure status. `--all` skips absent/empty
defaults and does not import arbitrary shell variables.

File import parses data without sourcing or evaluating it. It accepts blank
lines, comments, optional `export`, and single-line unquoted/single-quoted/
double-quoted assignments. It does not support multiline dotenv values. Missing
files and malformed entries are reported on stdout. Imports can partially
succeed before an error; inspect the result with `ii ls`.

`ii l` loads non-empty stored entries and does not clear unrelated or stale
shell-only values. `ii la` shows panes in the current window. Alive Zsh panes
outside tmux modes are preselected as `likely ready`; this is only a hint.
Space toggles, Enter accepts, and q/Esc cancels. The current pane loads directly;
other selected panes receive literal `ii l` plus Enter and must already have
ii loaded. The summary distinguishes local loads, dispatched commands, skips,
and failures. Delivery does not prove execution in a destination shell.

## Read, copy and remove

`ii ls [PATTERN]` matches a case-insensitive substring of the key, sorted by
internal name. It prints two lines per non-empty entry, with no blank separator:

```text
lhost
192.0.2.10
rport
443
```

Key lines are blue when colors are enabled. `ii get` matches internal names
case-insensitively and expands the filters
`r`, `l`, and `d` to rhost, lhost, and domain. It requires fzf even for one
match. Multiple matches open plain fzf: Enter accepts and Esc/Ctrl-C cancels;
letters and Space are query input, not custom copy/quit bindings. Getting
copies and prints the value without loading or mutating variables. Clipboard
failure is printed but does not make get return failure. See [clipboard.md](clipboard.md).

`ii u NAME ...` removes the named tmux entries and both shell case forms.
`ii u -a` asks for `y`; aborting leaves state intact. Removal from one shell
does not erase values already loaded into other shells.

## Variable file output

```zsh
ii vo ./target.env
source ./target.env
```

The parent directory must already exist. A new file contains sorted non-empty
session entries, lowercase names without `ii_`, and shell-quoted values. An
existing file is compared to current values before prompting:

| Response | Result |
| --- | --- |
| `Y` | Update current entries, append missing ones, retain file-only entries |
| `C` | Replace ii-managed entries, removing managed names absent from tmux |
| `N`, Enter, EOF, other | Abort without replacing the file |

Managed names are the defaults plus custom names **currently stored** in tmux.
An old custom file-only name is consequently treated as unrelated and survives
cover mode. Comments and unrelated dotenv settings are preserved. Identical
values do not trigger a rewrite; successful writes replace the file atomically.
The diff uses red `-` for old/file-only values and blue `+` for current values.

## Interactive variables

`ii ve` lists populated names first, empty defaults next, and an `add new
variable` row. The value preview is reduced to one line.

| Key in normal mode | Action |
| --- | --- |
| `j` / `k` | Move |
| `/` | Enter search mode |
| `i` / `l` | Edit selected value, or enter the add flow |
| Enter | Copy value and close |
| `y` | Copy value and keep selecting |
| `h` / `q` / Esc / Ctrl-C | Abort |

In search mode, Esc clears the query and returns to normal mode; a second Esc
aborts. Edit/add prompts use fzf input; Enter accepts, cancellation preserves
the original value, and confirming empty unsets it. Editing uses the same
session-and-current-shell store operation as set. The selector does not load
all session values; use `ii l` for that.

Configuration is indexed in [architecture.md](architecture.md#configuration)
and illustrated in [conf/ii.conf](conf/ii.conf). Implementation owners:
[variables](../src/zsh/lib/ordinary_variables.zsh),
[read/output](../src/zsh/lib/ordinary_read.zsh),
[get](../src/zsh/lib/ordinary_get.zsh),
[interactive](../src/zsh/lib/ordinary_interactive.zsh).
