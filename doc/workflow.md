# Executable workflows

A selected stored payload with canonical `# flow: 1` enters the Go helper.
The [stored format](payload-schema.md) owns parser rules and the classification
caveat; [payload actions](payloads.md) owns public selection syntax.

## Entry and rendering

| Public selection | Internal operation |
| --- | --- |
| Enter in `ii p` | `__combo-render PATH` |
| `y`, or Enter in `ii pc` | `__combo-copy PATH CLIPBOARD` |
| `e`, or Enter in `ii pe` | Zsh launch confirmation, popup `__combo-run` |
| Enter in `ii pce` | Same execution with stage copying enabled |

Render and copy invoke the helper directly. Execution asks
`Execute this combo workflow? [y/N]`; only `y`/`Y` opens the popup. Zsh passes
relative path, origin pane, session, copy flag and resolved clipboard policy.
The helper reads the payload, validates it, and renders each stage using a
snapshot of session `ii_*` values. Shell-local overrides are not used and
values are not re-rendered between stages.

Ordinary templates execute in the calling Zsh. Workflows send stages to assigned
panes and never evaluate a flattened multi-lane body in the caller. Workflow
`-o` currently has no effect.

## Copy behavior

Copy does not assign or send to panes. Stage 1 copies immediately after the
selection action; each later stage waits for `y`/`Y`. Each copy replaces the
clipboard, so the operator should paste the previous stage before proceeding.
Other keys abort with status 1. Clipboard failure stops copy-only operation.

During copy-and-execute, every stage first receives execution confirmation.
A clipboard failure is reported but does not prevent sending the confirmed
stage to its pane.

## Pane assignment

The helper verifies its origin against the passed pane and session, loads panes
in that session and reads session option `@ii_workflow_lane_bindings`. Each full
lane name is assigned to a distinct pane. One window's spatial layout is shown
at a time; panes in other windows of the same session can also be assigned.

| Key | Action |
| --- | --- |
| `j` / `l` | Next pane |
| `k` / `h` | Previous pane |
| `[` / `]` | Previous / next window |
| `1` / `2` / `3` | Activate that lane ordinal and assign the cursor pane |
| Space | Toggle the active lane on the cursor pane |
| Enter | Accept only a complete, distinct assignment |
| `q` / Esc | Abort without sending stages |

The implementation handles these character keys; arrow navigation is not a
maintained selector contract. Assigning an occupied pane swaps bindings.
Initial suggestions use valid remembered bindings, then role hints, then
available panes. They are advisory. Full-name bindings are saved when assignment
is accepted, even if execution is subsequently cancelled.

## Stage execution

The stage screen shows index/count, lane, pane identity, shell/title metadata,
foreground command, notes and rendered text. Missing variables are reported.
Every stage requires `y`/`Y`; Enter does not authorize a send. Later prompts
also ask whether the previous stage is ready. This is operator confirmation,
not process-completion detection.

After confirmation, the coordinator validates every lane target: a pane must
still exist, be alive, belong to the pinned session and remain distinct. The
transport rechecks the target, loads literal text through a named tmux buffer,
pastes with deletion, then sends one Enter. A changed pane title, foreground
command or layout does not itself invalidate identity.

Missing/changed panes, rejected confirmation or transport failure stop pending
stages without selecting replacement targets. Already sent stages are not
rolled back. A paste can succeed before a final Enter fails; inspect the pane
before retrying. `workflow completed: N stage(s) sent` means transport completed,
not that the commands succeeded or exited.

## Maintenance map

| Area | Source |
| --- | --- |
| Public handoff and popup launch | [ordinary_payload_render.zsh](../src/zsh/lib/ordinary_payload_render.zsh) |
| CLI, render snapshot, copy | [workflow.go](../src/go/internal/cli/workflow.go), [presentation.go](../src/go/internal/cli/presentation.go) |
| Assignment/coordinator | [workflow_assignment.go](../src/go/internal/payload/workflow_assignment.go), [workflow_session.go](../src/go/internal/payload/workflow_session.go) |
| Ordered stage loop | [workflow_runner.go](../src/go/internal/payload/workflow_runner.go) |
| Selector and prompts | [terminal/](../src/go/internal/terminal/) |
| Memory, panes and literal send | [tmux adapter](../src/go/internal/adapter/tmux/) |

Go unit tests cover parser, assignments, runner, terminal and adapter behavior;
Zsh routing/launch contracts cover the boundary with mocks. Neither alone proves
remote-shell readiness. See [testing.md](testing.md). Automatic completion,
branching, rollback, retries, parallel stages and control-key stages are not
implemented.
