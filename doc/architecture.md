# Architecture and configuration

The public entrypoint is the `ii` function sourced from
[src/zsh/ii.plugin.zsh](../src/zsh/ii.plugin.zsh). Deployment targets Linux amd64;
`ii-go` is an internal workflow helper, not a public CLI or daemon.

## Ownership and data flow

```text
Zsh ii function
  -> ordinary public commands in the calling shell
  -> tmux session ii_* variables
  -> selected # flow: 1 document
       -> ii-go __combo-render / __combo-copy
       -> confirmation -> tmux popup -> ii-go __combo-run

tmux native :ii
  -> popup -> Zsh script/ii-tmux-popup execute ORIGIN SESSION
  -> input -> tmux-only render -> confirmation -> originating pane
```

Zsh owns public argument parsing, help/version, variables, ordinary payloads,
loadable modules, clipboard decisions, web helpers, and alias installation.
Keeping ordinary execution in Zsh permits direct mutation of caller variables,
cwd and functions. Go owns workflow parsing, rendering, assignment, stage
confirmation and transport. Ordinary commands, the native input popup, and all
module routes do not invoke Go.

Session `ii_*` values are the shared variable store. Ordinary rendering reads
lowercase shell parameters first and then live tmux values. Go constructs a
session-variable resolver for a workflow run and renders its stages before
assignment/execution; later tmux edits are not a per-stage refresh. There is no
shell-state file, parent-shell operation protocol, prompt synchronization or
background worker.

## Source map

Paths below are relative to the repository root.

| Source | Responsibility |
| --- | --- |
| `src/zsh/ii.plugin.zsh` | Roots, config loading, module composition, automatic tmux setup |
| `src/zsh/lib/ordinary_runtime.zsh` | Public dispatch table and route classification |
| `src/zsh/lib/ordinary_variables.zsh` | Name normalization, set/import/load/unset, pane loads |
| `src/zsh/lib/ordinary_read.zsh` | Color policy, listing, file comparison/merge/cover |
| `src/zsh/lib/ordinary_get.zsh` | Filter, selection and get/copy |
| `src/zsh/lib/ordinary_interactive.zsh` | Variable fzf interaction |
| `src/zsh/lib/ordinary_clipboard.zsh` | Ordinary clipboard policy and diagnostics |
| `src/zsh/lib/ordinary_payload.zsh` | Catalog, fzf, body extraction, input, output, actions |
| `src/zsh/lib/ordinary_payload_render.zsh` | Ordinary/tmux token rendering and combo popup launch |
| `src/zsh/lib/ordinary_web.zsh` | Web-root links and inspection |
| `src/zsh/lib/ordinary_tmux.zsh` | Native alias, migration/status, popup and literal send |
| `src/zsh/lib/ordinary_module.zsh` | Module discovery, lazy load, listing and invocation |
| `src/zsh/lib/ordinary_help.zsh` | Static help routing and version |
| `src/zsh/script/ii-tmux-popup` | Zsh popup process entrypoint |
| `src/go/cmd/ii/main.go` | Go dependency composition |
| `src/go/internal/cli/` | Three internal commands, reports and workflow copy |
| `src/go/internal/payload/` | Documents, catalog, rendering, workflow parser/coordinator/runner |
| `src/go/internal/terminal/` | Linux terminal input, pane selector, stage confirmation |
| `src/go/internal/port/` | Environment, payload store, panes and clipboard interfaces |
| `src/go/internal/adapter/` | Filesystem, tmux and clipboard implementations |
| `help/`, `test/fixtures/`, `test/contract/` | Static public help and checked behavioral contracts |
| `payloads/` | Bundled templates; copied from here during packaging |
| `src/module/` | Bundled loadable Zsh feature packages; copied during packaging |
| `Makefile`, `.github/workflows/release.yml` | Build/test/package and tag release |

The Go module is `github.com/curtyuan/equipment-ii/src` even though its physical
root is `src/go`; imports are internal to that module. `go.mod` declares
`go 1.26.5` and no third-party module dependencies or local replacements.

`build/` and `export/` are ignored generated output. The maintained deployment
unit is `export/ii`. Other directories such as a local `export/wn` are stale
artifacts, not another source tree or supported package target.

## Root resolution and loading

The plugin sets `II_ZSH_ROOT` from its own path. If that directory contains
`RELEASE`, it is a flattened package; otherwise the default root is two levels
above `src/zsh`. `II_ROOT` takes precedence over the compatibility `II_GO_ROOT`
override, which is then assigned back to `II_ROOT`. `II_PLUGIN_DIR` also equals
`II_ROOT`.

Before resolving `II_GO_BIN`, the plugin repairs executable bits that
permission-stripping transfers (rsync without `-p`, zip extraction,
Windows-side copies) drop from `${II_ROOT}/ii-go` and
`${II_ZSH_ROOT}/script/ii-tmux-popup`. A failed repair (for example a read-only
install) leaves the existing runtime notices in place.

Without `II_GO_BIN`, the plugin picks executable `${II_ROOT}/ii-go`, otherwise
`${II_ROOT}/build/ii-go`. It sets the default payload/config paths, sources the
readable configuration file, then loads all Zsh libraries and attempts tmux
integration. Configuration is executable Zsh, not an INI parser. Failure of
automatic tmux setup does not abort the plugin load.

## Configuration

| Setting | Default / effect |
| --- | --- |
| `II_CONFIG_FILE` | `$HOME/.config/ii/ii.conf`; set before sourcing; `/dev/null` isolates tests |
| `II_PAYLOAD_DIR` | `${II_ROOT}/payloads`; source templates |
| `II_MODULE_DIR` | `${II_ROOT}/module`; module discovery root, replaced not merged |
| `II_EXPORT_CASE` | `lower`; `upper` or `both` changes set/load shell exports |
| `II_COLOR` | `auto`; Zsh colors when stdout is a terminal; `always` / `never` override |
| `NO_COLOR` | Any non-empty value disables colors; Go also disables for `TERM=dumb` |
| `II_AUTO_DETECT_LHOST` | `1`; set to `0` to disable detection after explicit rhost/rhosts writes |
| `II_AUTO_DETECT_LHOST_INTERFACE` | `tun0`; automatic detection interface |
| `II_WWW_ROOT` | `/www`; web helpers only, not payload `-o` defaults |
| `II_CLIP_BACKEND`, `II_CLIP_CMD` | Optional clipboard policy; see [clipboard.md](clipboard.md) |
| `II_TMUX_INTEGRATION` | Enabled unless `0`; source-time alias installation |
| `II_TMUX_INTEGRATION_FORCE` | Replace a conflicting `ii` alias only when `1` |
| `II_ROOT`, `II_GO_ROOT`, `II_GO_BIN` | Development/package overrides; set before sourcing |

`XDG_CONFIG_HOME` does not change the default ii config file; the root README's
installation directory does use it. `II_INTERACTIVE_KEY`, `II_PAYLOAD_KEY`,
`II_*_FILTER` and fzf plumbing variables are internal test/interaction hooks,
not normal user configuration. Do not export confirmation overrides in a real
operator shell. See the [configuration example](conf/ii.conf).

## Internal invocation boundary

```text
ii-go __combo-render PATH
ii-go __combo-copy PATH CLIPBOARD
ii-go __combo-run PATH ORIGIN SESSION COPY CLIPBOARD
```

`PATH` is relative to `II_PAYLOAD_DIR`; `COPY` is `0` or `1`. The clipboard
argument is a supported backend, `cmd:COMMAND`, or `none` when copy is disabled.
Go rejects unknown/public commands, invalid argument counts and invalid backend
values. Both layers check catalog containment; Go re-parses the selected workflow.
Zsh selects and confirms the workflow before launching one popup process.

Both popup execution paths pin tmux pane/session identities and recheck them
before literal buffer transport followed by one Enter. This proves destination
identity, not shell readiness or process completion. Workflow assignments are
stored in session option `@ii_workflow_lane_bindings`; native alias metadata is
server/global option state. Details: [workflow.md](workflow.md),
[tmux-integration.md](tmux-integration.md).
