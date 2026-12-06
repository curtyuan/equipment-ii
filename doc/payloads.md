# Payload actions

Stored templates live below `II_PAYLOAD_DIR`, defaulting to `${II_ROOT}/payloads`.
See [payload-schema.md](payload-schema.md) for authoring and exact token rules.
Ordinary templates run through Zsh; opted-in `# flow: 1` templates use the
[Go workflow helper](workflow.md).

## Select and act

| Command | Action when Enter accepts the selection |
| --- | --- |
| `ii p [KEYWORD ...]` | Render and print |
| `ii pc [KEYWORD ...]`, `ii p --copy ...` | Copy |
| `ii pe [KEYWORD ...]`, `ii p --execute ...` | Confirm and execute |
| `ii pce [KEYWORD ...]`, `ii p --copy --execute ...` | Confirm, copy, execute |

One exact category argument (`all`, `shell`, `script`, `probe`, `linux`,
`windows`, `sqli`, `xss`) filters paths. Other positional arguments are joined
with spaces as an initial fzf query; they are not direct file execution paths.
`sqli` is an accepted filter but currently has no bundled payload. Probe-style
payloads (currently `probe/xss`) live under the top-level `probe/` category. fzf 0.59 or newer is
required: the selector binds `hide-input`/`show-input`, which older releases
reject with `unknown action`.

The list shows relative paths and previews the source with `cat`; preview does
not perform variable rendering or strict workflow parsing. The initial query
is applied before normal navigation becomes active.

| Key | Action |
| --- | --- |
| `j` / `k` | Move |
| `/` | Search; Esc clears the query and returns to normal mode |
| Enter | Accept using command mode above |
| `y` | Copy selection and close, including when launched in execute mode |
| `e` | Execute selection |
| `l` | Expand preview; hide search and disable `/` and `e` |
| `h` | Restore compact preview |
| `q`, normal-mode Esc, Ctrl-C | Abort |

In search mode every letter is typed into the filter, including `y` and `e`;
they act only in normal or expanded-preview mode. Esc clears the query and
returns to normal mode, re-selecting the first entry even after a zero-match
filter.

In copy mode, Enter copies too; pressing `y` is not required. Rendering follows
selection. Reports show `NAME used from shell`, `NAME used from ii`, or
`NAME unresolved: kept as TOKEN`; resolved names are bold green and missing
names bold red when colors are enabled. A stored-payload path is printed with
the report only when the report has entries. Copy success is printed before
the report; a copy failure returns 1.

## Ordinary execution and confirmation

Ordinary execution uses `eval` in the **calling Zsh**, so changes to cwd,
variables and functions persist. Stored execution prints the render report,
asks for confirmation, then prints the selected path and evaluates the body;
it does not print a full rendered body before the prompt. Review the source
preview and use render mode when you need to inspect the full result first.
Input execution prints the rendered body before confirmation.

| Surface | Confirmation |
| --- | --- |
| Ordinary stored/input execution, including shell `ii pie`/`ii pice` | `[Y/Enter]`: `y`/`Y` or Enter accepts |
| Native tmux `:ii` input popup | `[y/N]`: `y`/`Y` only |
| Launch workflow, send each workflow stage | `[y/N]`: `y`/`Y` only |
| Workflow copy | First stage copies immediately; subsequent stages require `y`/`Y` |

Missing tokens remain unchanged and trigger an execute-anyway warning. A
confirmed copy-and-execute action proceeds even if the clipboard copy fails.
A copy-only failure stops the action.

## Pasted input

```zsh
ii p --input
ii pic
ii pie
ii pice
printf '%s\n' 'echo $rhost' ':w' | ii p --input
```

`pic` means input/copy; `pie` means input/execute; `pice` means
input/copy/execute. `pie` and `pice` accept no additional arguments. Use the
long `ii p --input ...` form to combine options such as `-o`.

On a terminal, the ZLE reader prints an introductory instruction and presents
`ii input> `. Enter submits, Alt-Enter inserts a newline, Esc cancels, and
bracketed paste keeps multiline input in one edit buffer. A complete `:q` or
`:q!` cancels. A final newline plus `:w` is stripped for compatibility; `:w`
alone submits empty input. There is no persistent footer below the input buffer.

Streamed input ends at EOF or a standalone `:w`; a standalone `:q`/`:q!`
cancels. Ordinary input cancellation returns 130. Input output is a render
report when present, a `----------------------------------------` separator,
and the rendered body. It has no `[payload]` marker. Only the body is copied.
Stored-file description/stage metadata processing is not applied to pasted text.

Ordinary rendering uses non-empty lowercase shell values before tmux values:

```zsh
lhost=192.0.2.10 file=/tmp/drop/example.txt ii p --input
```

`${file:t}` becomes `example.txt`; uppercase `${FILE}` stays unchanged for the
destination shell. A line containing `.` is ordinary content, not a terminator.

## File output

Ordinary stored and input forms accept `-o` or `--output`:

| Argument | Destination |
| --- | --- |
| `-o` | `/www/p/att.txt` |
| `-o name.txt` | `/www/name.txt` |
| `-o ./` or an existing directory | `att.txt` in that directory |
| `-o ./name.txt`, `-o sub/name.txt`, absolute path | Specified path |

The next argument after `-o` is consumed as its path unless it starts with `-`.
Parent directories are created. A temporary file is atomically moved over the
destination, containing the body without an added newline. Output happens
**before** execute confirmation or copy; cancelling afterward does not undo
that write. Ordinary render/input output includes a final output-path note;
stored copy/execute branches do not guarantee that note.

`II_WWW_ROOT` does not change these `/www` defaults. Workflow selection currently
ignores `-o` after parsing it: it does not write a workflow file. A known stale
output-note state on repeated stored commands is recorded in
[handoff.md](handoff.md#current-limitations).

## Web-root helpers

These helpers require an existing `II_WWW_ROOT` directory (default `/www`):

| Command | Behavior |
| --- | --- |
| `ii p -w file PATH` | Render source for terminal display; create `ROOT/p/BASENAME` symlink to the original source |
| `ii p -w ln SOURCE [LINK_NAME]` | Choose a directory with fzf and create a symlink |
| `ii p -w ls` | List a sorted tree without following symlinks |
| `ii p -w search [FILTER]` | Select an entry with fzf and print path analysis |

`file` links the **original**, not a rendered copy. Source paths can be outside
the web root; destination directories must resolve inside it. Existing files
or links are not overwritten. `file` and `search` print `relative_file`, `file`,
and `rfile` assignment text but do not set those variables or copy it.
`relative_file` is the containing directory relative to the root, with slashes;
`rfile` is the basename. Search can return a symlink without inspecting its target.

`-w` must be the first argument after `p`/`payload`. Removed `--www` and `www`
forms return status 2. ii does not start an HTTP server or install the tools
named in templates.

Sources: [payload actions](../src/zsh/lib/ordinary_payload.zsh),
[renderer and combo handoff](../src/zsh/lib/ordinary_payload_render.zsh),
[web helpers](../src/zsh/lib/ordinary_web.zsh).
