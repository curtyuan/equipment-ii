# Development scripts (not shipped)

Throwaway/debug helpers used while developing ii. Run from the repo root.

- `ebug-drive.zsh <cmd> <key> <delay> [key delay ...]` — start a tmux pane,
  run `<cmd>` (an fzf test script), send keys with delays, capture pane state
  after each key and print fzf's stdout + mode file. State lives in
  `/tmp/opencode/ebug-{sock,out.txt,mode}`.
- `ebug-repro.zsh` — raw fzf reproducing the search-mode expect-key bug
  (e/y in --expect still accept while unbound).
- `ebug-fix.zsh` — raw fzf with the fixed binding shape (execute-silent mode
  file + accept; e/y out of --expect).
- `ebug-zero.zsh <clear-query|search-empty>` — raw fzf zero-match filter then
  Esc, to compare query-reset actions.
- `ebug-min.zsh` / `ebug-prod.zsh <variant>` — minimal and production-style
  (actions via II_FZF_ESC_NORMAL_ACTIONS) zero-match Esc tests.
- `ebug-parse.zsh <echoed-action>` — bind-time parse check in a real TTY:
  fzf alive after ~1.5s = the --bind string parses; exited rc=2 = parse error.
- `ii-interactive-debug.zsh` — drives real `ii ve` (Test A: l from normal mode;
  Test B: / y Esc l) with per-step pane captures.
