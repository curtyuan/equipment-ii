# Clipboard policy and diagnostics

Ordinary get, variable selection and payload copying call
[ii_zsh_clip_copy](../src/zsh/lib/ordinary_clipboard.zsh). Go workflow copying
uses its [clipboard adapter](../src/go/internal/adapter/clipboard/clipboard.go)
with the backend passed by Zsh. These are separate transport implementations.

## Configuration

Each setting is read from a non-empty shell variable first, then the current
tmux session environment. Prefer configuring one backend:

```zsh
ii clip backend
ii clip backend tmux
ii clip backend xclip-both
ii clip backend auto
```

The public `clip`/`clipboard` command requires tmux. Setting a backend exports
it into this shell, writes it into the session and clears `II_CLIP_CMD`.
`auto` clears both settings from this shell and session; other existing shells
may retain their own exports. Detection itself does not export the chosen value.
Backend setting accepts a string without validating tool availability; an
unsupported value fails later during copying.

For stable configuration, set `II_CLIP_BACKEND` in [ii.conf](conf/ii.conf).
A custom shell pipeline uses `II_CLIP_CMD` with `II_CLIP_BACKEND` unset. Do not
set both as if they compose: a non-auto backend wins. There is a current edge
case with explicit `II_CLIP_BACKEND=auto` plus `II_CLIP_CMD`: ordinary copy
ignores the custom command, while effective-backend reporting/combo handoff can
select `cmd:COMMAND`. Use `ii clip backend auto` to clear both before configuring.

## Detection order

The Zsh detector follows these conditions in order:

1. SSH context and available `base64`: `osc52`.
2. tmux plus `DISPLAY` and `xclip`: `xclip-both`.
3. tmux plus `base64`: `osc52`.
4. Available `clip.exe`, then `wl-copy`, `xclip`, `xsel`, `pbcopy`.
5. tmux with the executable available: `tmux` buffer only.
6. Otherwise detection fails.

SSH context means non-empty `SSH_CONNECTION`, or non-empty `SSH_CLIENT` with
empty `DISPLAY`. A stale `SSH_CONNECTION` still wins over local X detection;
ii does not validate whether that connection is alive. Tool names for other
platforms in the detector do not expand the Linux-amd64 package support scope.

## Transports

| Backend | Ordinary Zsh action |
| --- | --- |
| `tmux` | `tmux load-buffer -` |
| `osc52` | Try `tmux load-buffer -w -`, then buffer-only `tmux load-buffer -`; only if both fail, emit base64 OSC52 |
| `xclip` | `xclip -selection clipboard` |
| `xclip-both` | `xclip -i -f -selection primary` piped into `xclip -i -selection clipboard` |
| `xsel` | `xsel --clipboard --input` |
| `wl-copy`, `pbcopy`, `clip.exe` | Pipe bytes to the named command |
| Custom command | Pipe to `sh -c "$II_CLIP_CMD"`; literal `osc52` uses the ordinary OSC52 helper |

Outside tmux, OSC52 is emitted directly to writable `/dev/tty` or stdout.
Inside tmux, the raw fallback is wrapped for tmux passthrough. A successful
buffer-only fallback returns success even if the host clipboard is unchanged.
Backend success reports transport status, not proof that the desired desktop
clipboard received the value.

Payload copy-only errors stop the operation. Get is an exception: it reports
copy failure, still prints the value and normally returns success. Confirmed
ordinary copy-and-execute and
workflow copy-and-send report clipboard failure but continue execution/send.
The native tmux `:ii` popup does not copy.

## Diagnosis

```zsh
ii clip backend
ii clip doctor
```

Doctor prints the context, display/SSH values, configured and effective backend;
copies a test token; asks whether it arrived; then can configure a suggested
backend for the shell/session. Its prompts require `y`; they default to abort.
Suggested backend is OSC52 for SSH, xclip-both for local X with xclip, otherwise
tmux. Run it interactively because it changes clipboard content and can update
session policy.

To isolate transport, manually compare a tmux-buffer copy and X selection copy:

```zsh
printf 'ii-tmux-test' | tmux load-buffer -w -
tmux show-buffer
printf 'ii-x-test' | xclip -i -f -selection primary | xclip -i -selection clipboard
```

The [tmux example](conf/tmux.conf) includes optional clipboard settings and the
matching copy-mode binding. Terminal, SSH client and VM clipboard bridges are
external to ii. For VMware/Kali, testing xclip-both can distinguish an X-selection
path from OSC52; ii's automated contracts do not verify guest-to-host delivery.
