# Public help contract

[ordinary_runtime.zsh](../src/zsh/lib/ordinary_runtime.zsh) classifies routes;
[ordinary_help.zsh](../src/zsh/lib/ordinary_help.zsh) resolves them to static
files in root [help/](../help/). No help/version route starts Go.

Each help file starts with usage, then an `Aliases:` section and a `Help:`
section. Alias names are cyan when the ordinary color policy enables ANSI.
Version output reads `${II_ROOT}/VERSION` rather than binary build metadata.

## Routing details

`ii`, `ii help`, `ii h`, `ii -h`, and `ii --help` show top-level help. A command
with `-h` or `--help` is routed to a topic. Payload flag combinations distinguish
copy, execute and input help; `v --out` uses output help. Topic names such as
`payload-input` are help identifiers, not necessarily executable commands.

Unknown ordinary commands print a stderr diagnostic plus top-level help and
return 2. Unknown **help topics** instead fall back to top-level help and return
success: `ii help no-such-topic` is not an error. Colon forms such as `s:rhost`
and `g:rhost` do not have dedicated cases in the help-topic resolver and can
fall back to top-level help despite having valid command dispatch routes.

The static help is a maintained interface fixture, but code is authoritative
when it disagrees. Do not infer working aliases from a historical audit:
`sh` is absent from current dispatch, whereas `ss` and `sha` are implemented.

## Updating a command

When a future source change adds or changes a public route, review together:

1. `II_ORDINARY_COMMAND_SPEC` and `ii_ordinary_resolve`.
2. The owning Zsh command implementation and its validation/status behavior.
3. `ii_zsh_help_topic` and the corresponding `help/*.txt`.
4. [usage.md](usage.md) or [payloads.md](payloads.md).
5. [test/contract/run](../test/contract/run) and the relevant feature contract.

The current documentation-only refresh leaves runtime help files untouched.
The public contract runner compares stdout against selected help files, checks
stderr/status for unknown commands and removed web spellings, and verifies
alias color and version. It is representative coverage, not an exhaustive
argument or alias matrix. `test/harness/invoke` always sources the source plugin;
its `both` argument does not select a second implementation.
