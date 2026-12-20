# ai-cli-sandbox-recipes

Copy-paste sandbox settings for **Codex CLI** and **Claude Code**, plus a test suite that turns red when a protection is removed. For **agy** there are notes only: no settings file, not tested.

**Who this is for:** teams adopting an AI coding CLI on developer machines or a shared Linux box, who want to be able to say
"commands the AI runs cannot do X" and have a test that proves it.

**The three guarantees per tool** (what a command run *by the AI* can do):

1. It cannot read login files (`~/.codex`, `~/.claude`, `~/.gemini`) or other files in the home directory.
2. It reaches only allow-listed domains. Clearing proxy variables, bypassing the proxy, or opening a raw socket does not get out.
3. It writes only to the workspace. `.git/hooks`, `.git/config` and the tool's own config dir (`.codex`, `.claude`) are not writable.

| Tool | Recipe | Tested here |
|---|---|---|
| Codex CLI 0.179.0 | `recipes/codex/config.toml` | Yes, through `codex sandbox` (no model call) |
| Claude Code 2.1.353 | `recipes/claude-code/settings.json`, `project-settings.json`, `srt-settings.json` | Partly: the engine (`srt`) is tested; `claude doctor` shows Claude Code reads `sandbox.enabled`. The other keys are **not** tested inside Claude Code |
| agy 1.6.1 | none | **Not tested**, see `recipes/agy/README.md` |

## How the tests work

`./test/run.sh` builds a Docker image with pinned tool versions and runs every check twice: once **outside** the sandbox (control) and once inside.
Each check ends in one of three outcomes:

- `PASS`: the action works in the control, and is blocked inside while the sandbox demonstrably ran (it could still write the workspace and read system files).
- `FAIL`: the action also works inside (a leak).
- `INVALID`: the test proves nothing, e.g. the control could not do the action, the sandbox did not start, or the failure has no sign of coming from policy
  (network blocks must show the proxy's `403`; raw-socket blocks must come from a Python that really ran). Any non-`PASS` makes the script exit non-zero.

The allow-listed domain must be reachable inside the sandbox, otherwise network checks are `INVALID` (so "everything else is unreachable" is meaningful).
Write checks read the file back from outside the sandbox and compare the content. Both tools run in parallel.

`./test/mutations.sh` removes one protection at a time (19 sandbox/lint mutations + 1 Claude Code `doctor` mutation) and requires the matching check to turn `FAIL`.
`INVALID` does not count as caught: a sandbox that merely failed to start would otherwise look like a success.
Mutations include: login-file deny removed, home made readable, any domain allowed, proxy feature off, sibling directory or home made writable, `.git/hooks` / `.git` / `.codex` made writable,
and the Codex trap below (project marked `trusted`).

Requires Docker. The container runs with `--privileged` because bubblewrap (used by Codex and `srt` on Linux) needs to create user namespaces,
which a default container forbids. **Do not run your real workloads in a privileged container**: it is a test convenience only. On a real host or VM, install `bubblewrap` and `socat` and keep the host unprivileged.

## Codex CLI

`recipes/codex/config.toml` → `~/.codex/config.toml`. A named permission profile: `:minimal` read, `~/.codex` denied, workspace writable, network only through Codex's proxy to `api.openai.com`.

- Keep `features.network_proxy = true`; the docs say domain rules do not apply without the proxy. The `codex_proxy_off` mutation shows all four network checks going red.
- Never set `sandbox_mode` in any config file: the permissions docs say Codex then ignores `default_permissions`. A lint check enforces this.
- `.git` and `.codex` inside the workspace stay read-only unless you override them (mutations show they turn writable if you do). Replacing `.git/hooks` by renaming it also fails.
- With only `:minimal`, the explicit `~/.codex` deny is redundant; it matters if someone widens the profile to `:root` (mutations `codex_root_read_keep_deny` vs `codex_root_read_no_deny`).
- **Trap, reproduced on 0.179.0:** if a project is marked `trusted` in `~/.codex/config.toml`, a `.codex/config.toml` shipped inside that repo can redefine the profile and open login files and the network, even when you pass `-P recipe`. The same project marked `untrusted` is safe. `./test/run.sh` covers the safe case (`codex+hostile`), the mutation covers the unsafe one. Keep projects `untrusted`.
- Not tested: a managed `requirements.toml` that locks the profile; the model asking to run something outside the sandbox (`codex sandbox` cannot do that).

## Claude Code

Files:

- `settings.json` → `~/.claude/settings.json` (user level): sandbox on, `failIfUnavailable`, no unsandboxed retries, `strictAllowlist`, login files denied, `permissions.blockReadsOutsideWorkingDirectories`.
- `project-settings.json` → `<project>/.claude/settings.json`: denies writes to `.claude/settings*.json`.
- `srt-settings.json`: the same policy in `@anthropic-ai/sandbox-runtime` (`srt`) format; this is what the tests run.

Key correspondence (we derived it by reading both docs; neither documents a mapping):

| Claude Code `settings.json` | `srt` settings | Note |
|---|---|---|
| `sandbox.network.allowedDomains` | `network.allowedDomains` | same meaning |
| `sandbox.filesystem.denyRead` | `filesystem.denyRead` | same meaning |
| `sandbox.filesystem.allowWrite` (default: working dir) | `filesystem.allowWrite: ["."]` | `.` is the working dir in srt, but `~/.claude` in user-level Claude settings |
| `sandbox.filesystem.denyWrite` (project level, `./x`) | `filesystem.denyWrite` (`x`) | lint checks they match |
| `permissions.blockReadsOutsideWorkingDirectories` | `denyRead ["~/"]` + `allowRead ["."]` | **stand-in**: srt has no such key; behaviour is assumed equivalent, not proven |
| `failIfUnavailable`, `allowUnsandboxedCommands`, `strictAllowlist` | none | Claude Code only; checked statically by lint, never exercised |

What the tests prove: the `srt` engine enforces the policy (all checks pass), and `claude doctor` in a container where bubblewrap cannot start reports a sandbox problem only when `settings.json` has `sandbox.enabled` true.
What they do **not** prove: that Claude Code turns the other `settings.json` keys into the `srt` policy above. No model-free way to check that was found; it is **untested**.

Findings from testing: `srt` alone does not protect `.claude/settings.json` (its built-in list covers `.claude/commands` and `.claude/agents`), so `project-settings.json` adds it. Setting `denyWrite: [".claude"]` as a whole breaks srt startup, hence the two file names.
Anthropic's own docs say Bash sandboxing "isn't a security boundary": Read/Edit tools, hooks and local MCP servers run outside it, and Claude can ask to run a command unsandboxed (disabled by `allowUnsandboxedCommands: false`).

## agy

No recipe, not tested. See `recipes/agy/README.md` (notably: the sandbox silently does nothing where user namespaces are blocked).

## Ubuntu 23.10+ and AppArmor

Ubuntu 23.10 and later (24.04 LTS included) restrict unprivileged user namespaces by default, which bubblewrap needs. In a separate probe on Ubuntu 24.04 (x86, one machine), a stock install failed with
`bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted`, while an administrator-installed AppArmor allowance made it work. Plan on an administrator doing this once per host.
Claude Code's troubleshooting page gives this profile (copied from https://code.claude.com/docs/en/sandbox-troubleshooting.md; adjust the path if bwrap is elsewhere):

```
abi <abi/4.0>,
include <tunables/global>

profile bwrap /usr/bin/bwrap flags=(unconfined) {
  userns,
  include if exists <local/bwrap>
}
```
Save as `/etc/apparmor.d/bwrap`, then `sudo systemctl reload apparmor`. Blunt alternative: `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0` (every program, until reboot).
The CI workflow uses the sysctl.

## Known gaps

- **Allow-listed destinations can carry data out.** A package registry or API host you allow can receive uploads. The sandbox filters hosts, not content (Anthropic notes domain-fronting risk too).
- **The sandbox covers commands the AI runs, not the tool itself.** The main program, hooks, MCP servers and built-in file tools run outside it. Codex's own login lives outside the sandbox.
- **Project config can override user config** (the Codex `trusted` trap above; Claude Code project settings merge with user settings).
- **One host is one layer.** Anything the same machine enforces can be changed by whoever controls the machine. Put real egress filtering and credential custody outside the AI's host.
- Fail-open behaviors: agy (above); Claude Code unless `failIfUnavailable` is set.
- Not covered: Windows/macOS sandboxes (tests run Linux in Docker only), environment-variable secrets (the probe uses files only), resource limits, prompt injection itself.
- Raw sockets, `--noproxy` and cleared proxy variables are blocked in the Linux sandboxes by network namespaces; neither tool exposes a switch to remove that, so those three checks have no mutation for `srt`, and for Codex they turn red only with `network_proxy = false`. Likewise `srt`'s built-in `.git/hooks` / `.git/config` protection has no config switch to cut.

## Tested versions

| Item | Version |
|---|---|
| Codex CLI | 0.179.0 (`@openai/codex`) |
| sandbox-runtime (`srt`) | 0.0.84 |
| Claude Code | 2.1.353 |
| bubblewrap | 0.12.0 (Debian trixie, `node:22-trixie-slim`) |
| agy | 1.6.1 (installed locally; not tested) |
| Host | arm64: Docker Desktop 29.10.2 on a Mac. x86_64: GitHub-hosted `ubuntu-24.04` runner. x86_64 images emulated on an arm64 Mac do not work: neither sandbox starts and the checks report `INVALID`/`FAIL` |
| Last local full run | 2026-12-20 |

On 2026-12-20 both architectures passed all 55 checks and caught all 20 mutations ([first x86_64 run](https://github.com/AsiaOstrich/ai-cli-sandbox-recipes/actions/runs/50613946351)). The workflow runs on every push and once a week.
The "latest versions" job exists to catch upstream renames and behavior changes; expect it to turn red occasionally.

License: MIT.
