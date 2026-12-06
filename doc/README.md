# ii documentation

Current implementation: **0.2.14** at commit `ca27ab7`, reviewed on 2026-12-06,
including the renamed fhttp/fnc payload-set flows (`--os`/pick-path plus the
lfile dir picker), the `ii ve` variable editor and the tmux leader-key shortcut
table. Source code determines behavior; help text and tests are supporting
contracts, and generated packages are build outputs. Start a new agent with
[handoff.md](handoff.md).

## Reading map

| Need | Document |
| --- | --- |
| Guided feature tour to start with | [intro.md](intro.md) |
| Install or update the release package | [Root README](../README.md) |
| Commands, variables, import/export, interactive editing | [usage.md](usage.md) |
| Select, render, copy, execute, write files, use web helpers | [payloads.md](payloads.md) |
| Load and invoke feature modules | [modules.md](modules.md) |
| Author stored templates and understand token grammar | [payload-schema.md](payload-schema.md) |
| Run and maintain multi-pane workflows | [workflow.md](workflow.md) |
| Configure or diagnose clipboard transport | [clipboard.md](clipboard.md) |
| Native tmux `:ii` alias, shortcut keys and input popups | [tmux-integration.md](tmux-integration.md) |
| Runtime ownership, configuration, source map | [architecture.md](architecture.md) |
| Why a Go layer exists and its replacement options | [research/go-replace.md](research/go-replace.md) |
| Public help routing and maintenance | [help.md](help.md) |
| Validation commands and coverage limits | [testing.md](testing.md) |
| Package, version, release workflow | [release.md](release.md) |
| Cross-repository context, current limitations, agent checklist | [handoff.md](handoff.md) |
| Interactive static feature demos (open in a browser) | [demo/index.html](demo/index.html) |
| Shell configuration example | [conf/ii.conf](conf/ii.conf) |
| Optional tmux clipboard configuration | [conf/tmux.conf](conf/tmux.conf) |

## Maintenance rules

Each topic has one owning page; link to it instead of copying its full behavior
into other pages. Record implementation limitations separately from intended
future changes. Keep runtime examples consistent with the current dispatcher,
not just `help/*.txt` or historical release notes.

`asset/ii-icon2.png` is retained because the root README uses it. `conf/` holds
examples, not configuration automatically installed by the package. Historical
audit evidence remains in Git: the former `audit-v0.2.5.md` can be read at commit
`62df861`; it is not a current compatibility guarantee. Do not add dated audit
or planning files to the maintained reading map.
