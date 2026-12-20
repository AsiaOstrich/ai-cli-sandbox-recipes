# agy (Google Antigravity CLI): not tested, no config file shipped

We found no way to exercise agy's sandbox without calling a model. `agy --help` (v1.6.1 locally) lists
`--sandbox` and `--settings` but no sandbox-only subcommand (compare `codex sandbox`). Running `agy -p` calls the
model, which this repo never does. There is **no recipe file here on purpose**: a config we never ran would
look tested.

What the official docs say (https://antigravity.google/docs/sandbox, CLI section; read 2026-12-20, not verified by us):

- Enable with `"enableTerminalSandbox": true` in `~/.gemini/antigravity-cli/settings.json`, or `agy --sandbox`, or `agy --mode=auto`.
- Linux uses kernel namespaces. Network is off by default; domains allowed under `read_url` permission rules form the allowlist.
- Filesystem: the workspace and `write_file`-allowed paths are read-write, `read_file`-allowed paths read-only, the rest invisible.
- **Fail-open**: since v1.4.4, if the sandbox is unavailable (for example hosts or containers that block unprivileged
  user namespaces), `enableTerminalSandbox` and `--sandbox` "have no effect" and `proceed-in-sandbox` behaves like `request-review`.
  No documented setting makes agy refuse to run in that case (Claude Code has `failIfUnavailable`).

Do not rely on agy's sandbox for the three guarantees in the main README until someone tests it.
