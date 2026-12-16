# Machine

Machine configuration: what it takes to make a new machine work like this one.

Not a context module. No agent session needs to read this folder: it sits at the
second level, next to `skills/` and `hooks/`, which is why it has a `README.md` and
not a `MACHINE.md`. On purpose it does **not** appear in `machine/claude/CLAUDE.md`,
even though that file lives here: that file is the global instructions file, linked
into every installed client (table below) and loaded in every session, forever,
while provisioning is a once-per-machine job.

## What goes in here

Shipped with the template:

| Path | Deploy | Ends up in |
|---|---|---|
| `claude/CLAUDE.md` | **symlink**, per installed client | the global instructions path of each client (table below) |
| `claude/settings-owned.json` | key-level merge, only if Claude Code is installed | `~/.claude/settings.json` |

Where each client reads the global instructions and the skills. `setup.sh` links only
the clients it finds:

| Client | Global instructions | Skills dir |
|---|---|---|
| Claude Code | `~/.claude/CLAUDE.md` | `~/.claude/skills/` |
| Codex CLI | `~/.codex/AGENTS.md` | `~/.agents/skills/` |
| Gemini CLI / Antigravity CLI (`agy`) | `~/.gemini/GEMINI.md` | `~/.agents/skills/` |
| Copilot CLI | `~/.copilot/copilot-instructions.md` | `~/.agents/skills/` |
| OpenCode | `~/.config/opencode/AGENTS.md` | `~/.agents/skills/` |
| Cursor | not linked: add it in Cursor's rules settings by hand | `~/.agents/skills/` (unverified) |

Optional, add your own (every step skips a missing file):

| Path | Deploy | Ends up in |
|---|---|---|
| `Brewfile` | opt-in (`--install-brew`) | `brew bundle` |
| `node-versions` | opt-in (`--node`) | `fnm install` (one version per line, `default` after the default one) |
| `macos/defaults.sh` | opt-in (`--macos-defaults`) | `defaults` domains |
| `dotfiles/{zshrc,zprofile,bashrc,gitconfig}` | **symlink** | `~/.zshrc` and friends |
| `claude/commands/*.md` | **symlink**, per file (Claude Code) | `~/.claude/commands/` |
| `claude/scripts/*.sh` | **symlink**, per file (Claude Code) | `~/.claude/scripts/` |
| `vscode/{settings,keybindings}.json` | **copy** | `~/Library/Application Support/Code/User/` (macOS), `~/.config/Code/User/` (Linux), `%APPDATA%\Code\User\` (Windows) |

## Why symlink for the shell and copy for VS Code

A symlink turns the repo into a **live drift detector**: edit `~/.zshrc` at 2am and
tomorrow `git status` tells you. That is the most useful property of the mechanism,
and copying loses it.

VS Code is different: it rewrites its own `settings.json` every time you toggle
something in the UI. A symlink there would commit on your behalf for every changed
preference, or be replaced by a regular file depending on the version. So: copy,
and update the brain copy when you decide to.

## How to use it

```bash
bash setup.sh                 # skills, hooks, global instructions, dotfiles, commands, vscode
bash setup.sh --install-brew  # + Homebrew packages (slow)
bash setup.sh --macos-defaults --node
```

The opt-in steps exist because `setup.sh` is what you re-run to pick up a new skill,
and it must not start a long brew run or reset your Dock every time.

### Adopting an existing file

Deployment never overwrites a real file: it warns and stops. Handing one over to
the brain is an explicit act, one file at a time:

```bash
bash agents/scripts/sync_machine.sh --adopt ~/.zshrc
```

It makes a dated backup in `~/.ai-brain-adopt-backup/`, shows the diff between the
file on disk and the brain copy, then replaces it with a symlink. It is the only
irreversible operation in the whole mechanism, which is why `setup.sh` cannot reach it.

## Rules this folder must follow

**No absolute home paths.** Use `$HOME` in shell and `~` in gitconfig. Not a good
intention: `validate_paths()` in `agents/scripts/watch_and_push.sh` aborts the push
if one shows up under `machine/`, `agents/scripts/` or `hooks/`.

**No secrets, ever.** Not even in a private repo, for a structural reason: the
daemon commits and pushes within 30 seconds with no human review. Reference what
you need by variable name and read it from an unversioned file (e.g.
`~/.zshrc.local`, sourced at the end of `zshrc`). `validate_secrets()` aborts the
push on credential-like patterns.

**Generate, don't mirror.** No exported plists in here. They are binary, the OS
rewrites them underneath you, and they produce no readable diff: in an auto-push
repo every moved window would become a new commit. The canonical form is a
`macos/defaults.sh` script.

## Things no script fixes

They survive only if you redo them by hand, and they are listed so you don't find
out on the wrong day:

- **Authentication**: the login of your agent client (e.g. `claude login`, `codex login`),
  `gh auth login`, other CLIs you use, and OAuth MCP servers inside your client
  (e.g. `/mcp` in Claude Code).
- **Login items**: on recent macOS they go through `SMAppService`; no `defaults`
  domain touches them.
- **Opaque plists** (e.g. `com.apple.symbolichotkeys`): export them from the old
  machine *before* retiring it.
- **SSH keys** and credentials: in a password manager, not here.
- **Unpushed work**: the most at-risk thing on the machine, and not configuration.
