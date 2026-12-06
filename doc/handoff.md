# Agent handoff

Read [architecture.md](architecture.md) first, then the feature page indexed in
[README.md](README.md). This handoff describes `VERSION=0.2.13` at source commit
`2de6283`, reviewed 2026-09-10; the bundled modules carry the `--os`/pick-path,
`--pic`/`--connect` work described in [modules.md](modules.md). The earlier
documentation refresh modified only `doc/`; source, static runtime help, payloads,
build definitions and other repos remain untouched. Current validation and its
limits are in [testing.md](testing.md).

## Source-of-truth order

1. Current `src/zsh/` and `src/go/` determine runtime behavior.
2. `Makefile`, `VERSION` and `.github/workflows/release.yml` determine packaging.
3. `help/`, `test/contract/`, `test/fixtures/` and Go tests encode supporting
   contracts; read the harness/mocks before interpreting their coverage.
4. `doc/` explains those sources. Historical audits and ignored output are not
   specifications for the current implementation.

Do not edit `export/ii` or `build/ii-go` to implement a feature.
`make package` reconstructs `export/ii` from tracked roots. The former local
`export/wn` tree (with its nested `ii/`) was removed as a stale artifact; if a
similar directory reappears it has no build target and does not establish another
repo dependency or supported runtime. Rebuild `export/ii` before deployment when
tracked source is ahead of the packaged copy.

## Cross-repository and external context

No submodule or local Go replacement is declared. `go.mod` has no third-party
module dependencies; imports with `github.com/curtyuan/equipment-ii/src` resolve
inside the module at `src/go`. Make copies payloads from this repository.

The review searched local repo names under `/mnt/d/4_L-Repo` for ii, tmux and
shell-related context, and read the related checkout
`7_MiscDevelop/kali-tmux-set-host`. Its HEAD is `3ad0685`, but `set-host.sh`,
`tmux-conf.sh` and README have local changes. The comparison below reflects the
**observed working files**, not an assertion about that commit or remote HEAD.
No other checkout was modified; this was not an audit of every repo in the tree.

| Boundary | `kali-tmux-set-host` working files | Current ii source |
| --- | --- | --- |
| Variables | tmux **global** `lhost`, `rhost`, label variables | tmux **session** `ii_lhost`, `ii_rhost`, custom `ii_*` |
| Shell sync | `precmd` hook `_update_tmux_vars` reads global state | Explicit set/load; no prompt hook |
| UI ownership | Replaces `PROMPT`, updates `host_i_set`, tmux titles | Does not own prompt or host-label/title formatting |
| Remote host change | `set-host` validates IP, detects tun0, updates globals | Explicit set writes session/caller; optional interface detection |
| Integration | Shell snippet plus tmux title options | Packaged plugin plus native `:ii` popup |

No current ii source calls `set-host`, `_update_tmux_vars` or imports that repo.
Similar use cases are not evidence of automatic migration. When both are loaded,
the old hook can overwrite lowercase shell `lhost/rhost`; ordinary ii rendering
prefers those shell values, while workflows/native popup still use session
`ii_*`. This consequence follows from the two implementations and was not tested
as a combined installation. Any migration must explicitly decide which hook
owns shell state; ii does not import the old global namespace automatically.

Other integration boundaries established from this repo:

| Component | What ii owns / what remains external |
| --- | --- |
| Antidote | Root README registers an already downloaded local plugin directory; Antidote installation/configuration lives elsewhere |
| tmux configuration | ii owns its native alias and migration markers; `doc/conf/tmux.conf` is an optional user example |
| Clipboard bridge | ii invokes selected transports; terminal/SSH/VM host delivery remains external |
| `/www` or `II_WWW_ROOT` | ii writes ordinary output or creates links; it does not provision an HTTP server |
| powercat, nc, nmap, msfvenom, PowerShell | Templates refer to these commands; binaries are not bundled or installed |
| GitHub release | Tag workflow packages tracked source into Linux-amd64 archives; no other repo publishes ii through this Makefile |

Remote service state and external project versions were not verified; these are
local source integration boundaries, not claims about latest releases.

## Current limitations

These are existing implementation observations, not changes made by the doc
refresh. Follow the linked owner if a later task explicitly asks for a fix.

| Observation | Source / consequence |
| --- | --- |
| Workflow `-o` parsed then ignored | [ordinary_payload.zsh](../src/zsh/lib/ordinary_payload.zsh): workflow branch returns before ordinary output |
| Malformed/unsupported flow marker may stay ordinary | [schema boundary](payload-schema.md#workflow-opt-in-and-grammar): Zsh detector is narrower than Go candidate detection |
| Workflow source preview is not validation | `ii_zsh_payload_select` previews with `cat`; real parser runs after handoff |
| Workflow first copy has no second prompt | [presentation.go](../src/go/internal/cli/presentation.go): prompt starts at stage 2 |
| Alias upgrade can be treated as conflict | [tmux integration](tmux-integration.md#installation-and-refresh-rules): exact current match or legacy ownership patterns; current-name stale aliases need inspection |
| Confirmation defaults differ | [payload actions](payloads.md#ordinary-execution-and-confirmation): ordinary Enter accepts; popup/workflow require `y` |
| Stored execution does not show full rendered body first | `ii_zsh_cmd_payload` reports variables then confirms; use render mode to review full result |
| Stored output path can leave a stale note | `II_PAYLOAD_OUTPUT_PATH` is not reset at start of `ii_zsh_cmd_payload`; later ordinary render can print an earlier output path without writing again |
| Output precedes confirmation/copy | Ordinary `-o` may write even when subsequent execution is cancelled |
| `auto` plus custom clipboard command differs by route | [clipboard policy](clipboard.md#configuration): ordinary copy versus effective-backend/combo handoff |
| Get copy failure is not failure status | [ordinary_get.zsh](../src/zsh/lib/ordinary_get.zsh) still prints the selected value and normally returns success |
| Legacy Go input helper is not the public popup runtime | `ReadPayloadInput`/`InputRenderer` remain in Go source/tests; native popup is Zsh |
| Release CI is only build/smoke/archive | [release.md](release.md): tests must be run separately |

Do not turn these into silently changed behavior during a documentation-only
task. The archived v0.2.5 audit mentioned a `sh` alias, but current dispatch has
only `ss`/`sha`; use the current command reference.

## Starting a follow-up task

1. Inspect `git status --short`, `VERSION` and applicable local instructions.
   Preserve work already present.
2. Find the owning Zsh route and implementation. For workflows, follow the
   handoff into the Go CLI/domain/adapter rather than moving public parsing.
3. Read the matching contract, including mocks and source/package selection.
   For token changes, check both renderers and the shared fixture.
4. Make the authorized change in tracked source and its owned documentation/help.
   Configuration examples are executable Zsh; keep them aligned with source.
5. Run focused checks and the required broader matrix from [testing.md](testing.md).
   State which checks were actually run, skipped or blocked.
6. For deployment work, rebuild and smoke `export/ii`; do not infer correctness
   from an old binary. Review changes before any release/tag publication.

Keep one maintained page per topic. Fold current facts into the appropriate
page and retain historical evidence in Git instead of accumulating audit,
plan, scratch or duplicate handoff files.
