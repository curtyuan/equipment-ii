# Go helper layer — ownership, latency data and replacement options

Status 2026-12-06: **decision = keep the compiled Go layer.** Nothing changes in
the tree; this note records what the binary owns today, the measured latency
facts behind the decision, and the alternatives to revisit if a trigger below
ever fires.

## What the Go binary does today

`build/ii-go` is one static linux-amd64 executable (~2.4 MB, CGO off) whose
entry accepts three internal verbs only — `__combo-render`, `__combo-copy` and
`__combo-run`; anything else exits with "Go helper accepts internal combo
commands only". It owns the **combo payload workflow** end to end:

- document parsing of the `# stage:` / `# lane:` / `# advance:` header format;
- `${token}` rendering plus variable resolution (shell parameters first, then
  live tmux `ii_` store) and sorted report output with colors;
- clipboard backend dispatch/validation for copy-stages mode;
- the popup workflow runner: stage-by-stage confirmation driven by plain line
  reads (`bufio`, **not** a raw-mode TUI), sending keys to origin/lane panes
  through thin `display-message`/`send-keys` wrappers.

Everything else is zsh: public parsing, help/version, variables, ordinary
single-template payloads, both bundled modules' routes, tmux alias install and
the leader-shortcut popups (`ii_zsh_tmux_popup`), web helpers and clipboard
decisions — [architecture.md](../architecture.md) states the split, including
"Ordinary commands, the native input popup, and all module routes do not invoke
Go." Runtime call sites are exactly two seams: `ii_zsh_combo_direct` (one exec
per render/copy action on a combo payload) and the `display-popup` command that
`ii_zsh_combo_launch` builds for execute mode (one process per popup session).

## Measured latency

Dev box WSL2, 2026-12-06; repository under `/mnt/d` (drvfs), warm-cache loops:

| spawn | ms/call |
| --- | --- |
| `sh -c true` (base) | 0.54 |
| the same ii-go copied to native fs (/tmp) | **0.91** |
| `fzf --version` | 1.06 |
| `python3 -c pass` | 9.42 |
| build/ii-go under /mnt/d (drvfs, two runs disagreed) | 12–40, cold first exec ~40 |

Reading: the feared slowdown is a **drvfs page-in artifact, not Go** — on any
native path the binary is indistinguishable from the spawn base. Combo actions
pay one exec per user action; the popup runner amortizes its startup over the
whole session. Also note `GO_LDFLAGS=-s -w` carries no version stamp: a rebuild
after a VERSION bump produces an identical executable (verified byte-identical
with `cmp` when packaging v0.2.14 without a local toolchain).

## Options if it is ever removed

**A. Pure zsh port — the recommended shape.** Most of the 2,561 production LOC
is parallel plumbing for capabilities zsh already has: stage-header parsing is
awk/zsh regex territory; rendering/resolution/reporting can reuse the existing
ordinary-payload engine (consolidating today's two token-renderer
implementations — a maintenance smell this port would remove); clipboard
backends and tmux pane helpers exist on the zsh side already. The 1,068 LOC of
Go unit tests move to contract coverage — arguably an upgrade, because
`payload-routing` exercises Go through a fake helper today and no contract
drives the real `__combo-run`. Migration can be incremental: all three verbs sit
behind the single `ii_zsh_combo_direct` seam, so they can swap one at a time.
Risks to audit first: token-grammar parity edge cases (`${file:t}`, uppercase
`${FILE}` passthrough) and faithful porting of the workflow selector's prompt
strings. Estimate 200–400 LOC of zsh plus contracts over one or two rounds.

**B. Prebuilt binary without a toolchain.** B1: commit `build/ii-go` to git so
every checkout can package; CI still rebuilds canonically on tag push. B2:
bootstrap-download the asset from GitHub releases when missing. Both freeze the
toolchain friction instead of removing it, and add drift risk between source and
committed artifact (release.md already warns against treating stale binaries as
evidence).

**C. Hybrid — render/copy in zsh, runner stays Go.** Dominated by A: A can also
migrate verb-by-verb through the same seam, so C only adds a mixed-language
endpoint without saving work.

**D. Another language / awk monolith.** Excluded: same toolchain class or worse;
fzf already covers interactive needs, so no new dependency appears either way.

## Revisit triggers

1. Combo templates become daily drivers and the per-action exec cost turns into
   a felt latency complaint on native-fs deployments too.
2. A missing Go toolchain repeatedly blocks feature work in an environment that
   matters (the current dev box cannot run `make build/package/vet/fmt-check`).
3. `src/go` must change for some future feature anyway — port instead of edit at
   that point, while the seam inventory above is still fresh.
