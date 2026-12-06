# Stored payload format

A payload is a plain text file below `II_PAYLOAD_DIR`. Its catalog identity is
its relative path. There is no implemented JSON schema file, `$schema` protocol,
or JSON import/export API. The previous documentation-only logical object is
not a runtime contract; agents should work with the actual file parser.

## Ordinary files

```text
# description: Display a configured host
echo ${rhost}
```

Only a first line starting exactly with `# description:` is removed from the
emitted ordinary body. Source preview still shows it. Body lines starting with
`# stage:` become `# --- LABEL ---`; an empty label becomes `stage`. Other
comments remain content. Ordinary extraction strips trailing newlines through
Zsh command substitution. Pasted input does not use this metadata conversion.

The catalog lists regular files whose basename does not start with a dot,
sorted by path. Zsh validates non-absolute paths, rejects `..` components,
rejects a symlink as the selected file and checks canonical containment.
Hidden parent directories are not explicitly pruned by its `find` command.
Go has its own catalog adapter; do not assume every filesystem edge case is
identical between the two implementations.

## Token grammar

| Token | Meaning |
| --- | --- |
| `%name%`, `$name`, `${name}` | Resolve a lowercase variable |
| `${name:t}` | Resolve, then use basename, treating slash and backslash as separators |
| Uppercase or mixed-case names, `II_NAME` | Leave unchanged |
| `$env:`, `$script:`, `$global:`, `$local:`, `$private:` | Preserve PowerShell scope prefix |

Renderable names match `[a-z_][a-z0-9_]*`. Ordinary resolution uses a non-empty
shell parameter with that lowercase name first, then its normalized tmux
`ii_` name. Go workflow rendering and the native popup use tmux values only.
Missing values preserve the original token. Report colors and action output
are specified in [payloads.md](payloads.md).

This is textual substitution, not a shell parser: tokens can be replaced inside
quotes or comments, values are not automatically shell-escaped, and unsupported
expressions stay in the text. Uppercase variables are useful for expressions
that the destination shell must evaluate. Use ordinary public names such as
`rhost` and `file`; legacy uppercase `II_` forms are not resolved.

## Workflow opt-in and grammar

```text
# description: Two confirmed local displays
# flow: 1
# note: Assign two existing test panes.

# stage: zsh | Display host
# lane: kali-display
# advance: confirm
printf '%s\n' '${rhost}'

# stage: zsh | Display domain
# lane: remote-display
# advance: confirm
printf '%s\n' '${domain}'
```

The role name is a routing hint; it does not prove what shell or machine is
behind the pane. The parser does not translate commands according to `SHELL`.
Author commands for the actual destination and review rendered text.

| Element | Validation by `ParseWorkflow` |
| --- | --- |
| `# flow: 1` | Exactly once, before the first stage |
| `# description:` | Optional on first line |
| `# note:` | Non-empty; after flow, before first stage; repeatable |
| `# stage: SHELL \| TITLE` | Exactly two non-empty fields separated by `\|` |
| `# lane:` | Immediately after stage; matches `^(kali\|remote)-[[:alnum:]][[:alnum:]_-]*$` |
| `# advance: confirm` | Immediately after lane; only supported advance value |
| Stage body | At least one nonblank, non-comment line |
| Lanes | At most three distinct complete names; repeated names reuse one pane |

Go normalizes CRLF and trims metadata indentation. Executable text before the
first stage, unknown comments after the flow marker but before the first stage,
and misplaced metadata inside a body are rejected. Ordinary comments in stage
bodies are retained. Markdown fences are not a supported wrapper: the parser
can treat them as command text rather than rejecting them.

**Classification boundary:** Zsh hands off only when a line matches its
whitespace-tolerant `# flow: 1` detector. A file containing only `# flow: 2`
or a nonmatching malformed marker can remain on the ordinary route. Conversely,
`#flow:1` matches the Zsh detector but not Go's trimmed `# flow:` candidate
detector, so it hands off and is then rejected as not an executable workflow.
Go rejects unsupported versions once parsed. Use the canonical spelling above;
strict parser rejection is not a universal protection for malformed files before
Zsh handoff.

The fzf source preview does not validate workflow syntax. After handoff, Go
validates the whole selected workflow before render, copy or execution and
reports source-line errors. There is no ordinary-eval fallback after that
handoff. `-o` is currently ignored on the workflow branch.

## Bundled layout and naming

Bundled categories include `shell/linux`, `shell/windows`, `script/config`,
`script/tools`, `script/combo` and `probe/xss`. For example,
`script/config/add-hosts` is the actual filename. The `sqli` filter is recognized
but no sqli template is bundled. Probe-style payloads live under the top-level
`probe/` category (currently `probe/xss`).

Transfer workflows use `script/combo/trans/TOOL-DIRECTION-FLOW`:

| Part | Meaning |
| --- | --- |
| `K2T` / `T2K` | Kali/operator sends to target / target sends to Kali |
| `KLTC` | Kali listens, target connects |
| `TLKC` | Target listens, Kali connects |

The four `powercat-*` templates assume powercat already exists on the target.
Other templates may invoke `nc`, `nmap`, `msfvenom`, PowerShell or system tools;
ii packages template text, not those tools. The local demonstration is
`script/combo/test/local-nc-test`. See [workflow.md](workflow.md) for interaction.

Sources: [Zsh catalog/body](../src/zsh/lib/ordinary_payload.zsh),
[Zsh renderer](../src/zsh/lib/ordinary_payload_render.zsh),
[Go document classification](../src/go/internal/payload/document.go),
[Go workflow parser](../src/go/internal/payload/workflow.go),
[shared token fixture](../test/fixtures/payload-render.tsv).
