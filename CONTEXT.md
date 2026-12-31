# Zsh Configuration — Domain Model

## Bootstrap chain

This config lives in `~/.config/zsh/` but depends on a **one-liner in `~/.zshenv`** to redirect `ZDOTDIR`:

```zsh
# ~/.zshenv (the only file outside this directory)
export ZDOTDIR="${XDG_CONFIG_HOME:-$HOME/.config}/zsh"
[[ -f "$ZDOTDIR/.zshenv" ]] && source "$ZDOTDIR/.zshenv"
```

Without this file, zsh reads its default `~/.zshrc` and never finds this config.

### Full bootstrap sequence

| Step | File | What happens |
|------|------|-------------|
| 1 | `~/.zshenv` | Zsh starts, reads `~/.zshenv` (default `ZDOTDIR` = `~`). Sets `ZDOTDIR` to `~/.config/zsh`, then sources `~/.config/zsh/.zshenv`. |
| 2 | `.zshenv` | Sets XDG env vars, constructs `PATH` (Linux + WSL paths), exports `GPG_TTY`. |
| 3 | `.zshrc` | Sets up `fpath` and autoload, registers ZLE widgets, then sources `conf.d/` files in lexical order (`00-util.zsh` defines `command_is_available`). |
| 4 | `conf.d/` | Modular config files: shell options, history, highlighting, aliases, and finally Zim framework bootstrap. |

## Architecture

**Orchestrator** — `.zshrc` owns the bootstrap sequence: sets up autoload paths and ZLE widget bindings, then sources `conf.d/` files in lexical order. It is the single entry point for all configuration **within this directory**.

**Self-guarding module** — a module that returns early when its environment precondition is not met, so it is a no-op elsewhere. `10-wsl2.zsh` is the canonical example: on non-WSL systems the whole file is skipped.

## External dependency

- **`~/.zshenv`** — the only file outside `~/.config/zsh/`. Required for `ZDOTDIR` redirection. If someone clones this repo, they **must** create this file or the config won't load.

## Module taxonomy

| Prefix | File | Responsibility |
|--------|------|---------------|
| `00-` | `util.zsh` | `command_is_available` predicate; must stay lexically first — no consumer may precede it |
| `05-` | `tools.zsh` | Shared tool availability flags (`EZA_AVAILABLE`); resolves each tool once per session |
| `10-` | `wsl2.zsh` | WSL2-specific env (d3d12, ssh-agent); self-guards, no-op elsewhere |
| `20-` | `options.zsh` | Shell options, keybindings |
| `22-` | `history.zsh` | History options & file storage |
| `24-` | `syntax-highlight.zsh` | zsh-syntax-highlighting styles (styles are read by the module when Zim loads it in `99-zim.zsh`) |
| `26-` | `fzf-tab.zsh` | Fzf-tab completion UI |
| `28-` | `title.zsh` | Terminal title sync (cwd + running command) |
| `30-` | `env-tools.zsh` | Editor, pager defaults |
| `40-` | `aliases.zsh` | Command aliases & fallbacks |
| `99-` | `zim.zsh` | Zim framework bootstrap |

Files are sourced in lexical order by `.zshrc`'s glob loop. Numbering leaves room for insertion: `00-util` is the utility tier, `05-tools` resolves shared tool availability (lexically before its consumers at 26/40), `10/20/30/40` are primary tiers, `22/24/26/28` are sub-concerns within the options tier.

## Key concepts

- **terminal title** — the text shown in the terminal emulator's window/tab header, updated via OSC 0. While idle it mirrors the tildified current directory (precmd); while a command runs it mirrors the command line (preexec, with control characters stripped). Terminals without title support silently ignore the sequence. Distinct from `keep_current_path`, which is Windows Terminal-only working-directory tracking (OSC 9;9) and invisible.
- **command_is_available** — a predicate function `(( $+commands[$1] ))` used by all modules and autoloaded functions to conditionally enable features. Defined once in `conf.d/00-util.zsh` (the utility tier, sourced first), available to everything that runs later. Semantics: probes PATH executables only — builtins, aliases and functions are not matched.
- **Autoloaded functions** — `extract`, `sudo-command-line`, `pac`, `open` and the internal guard `zim-bootstrap-check` live in `functions/` and are loaded on first invocation (unconditional registration in `.zshrc`).
  - **Lazy-load ordering** — `.zshrc` registers these in `$fpath`/`autoload` *before* the `conf.d/` loop runs, but registration does not execute the body. The function body runs only on first call, by which point `command_is_available` is already defined; `extract`, `open` and `pac` route all availability checks through it.
  - **`open` preconditions** — `open` guards its own `xdg-open` dependency at runtime (checks `command_is_available xdg-open` on first call). Registration is unconditional; the function self-guards.

## Zim module ordering constraints

`.zimrc` order is load-bearing: the `completion` module (compinit) must load **before** any module whose activation may trigger compinit/compdef. Keep `zmodule completion` early (currently right after `fzf`) and place any new tool-activation module **after** it.

`zim-bootstrap-check` (called first by `99-zim.zsh`) validates this at bootstrap: it prints a red `[error]` when `zmodule completion` does not precede `zmodule hu3rror/zim-mise`, or when `completion` is missing. The check's denylist is mise-only — extend it when a new tool-activation module is added. It also warns when `$ZDOTDIR/.zcompdump` reappears — the compinit-without-`-d` signature that catches *any* premature compinit, not just mise.

**Why (2026-09 incident).** `hu3rror/zim-mise` sources `mise hook-env` output during activation. Newer mise versions inject usage-completion registration into that output:

```zsh
if ! (( $+functions[compdef] )); then autoload -Uz compinit; compinit -i; fi
```

With mise loading before `completion`, compinit ran early; the completion module then printed `warning: completion was already initialized ...` on every startup. That warning is console output during init, which also tripped Powerlevel10k's instant-prompt warning. Fix: move `zmodule completion` ahead of `zim-mise` (2026-09-25). Side benefit: compinit now runs exactly once, with the full fpath in place.

**Why (2026-09-26 incident).** The 09-25 fix was necessary but not sufficient. Every WSL boot starts a console login shell (`login -- hue` on pts/1) that inherits no `TERM` from Windows; zsh falls back to `TERM=dumb`, and the `completion` module early-returns on dumb terminals (`[[ ${TERM} == dumb ]] && return 1`). compinit never runs, `compdef` stays undefined, so mise's hook-env guard (`if ! (( $+functions[compdef] )); then compinit -i; fi`) fires during activation and writes the default dumpfile `$ZDOTDIR/.zcompdump` — three seconds after boot, on a console nobody sees. Every real terminal then printed the `[error]`, whose stderr during init also tripped Powerlevel10k's instant-prompt warning on later startups. `.zimrc` order was correct all along. Fix (2026-09-26): `10-wsl2.zsh` promotes a dumb terminal to `TERM=xterm-256color`, so the completion module initializes normally (compinit with `-d`) and the mise fallback never fires.

**Dumpfile.** The only compinit dumpfile is `$XDG_CACHE_HOME/zsh_dumpfile` (set in `99-zim.zsh`). The default `~/.config/zsh/.zcompdump` is written only by a compinit call without `-d`: a premature activation (mise before `completion`, 09-25) or a TERM=dumb shell that skipped the completion module (WSL boot console, 09-26). If it reappears, `zim-bootstrap-check` flags it at bootstrap; its message now distinguishes both causes.

**Deliberately excluded module.** `zsh-history-substring-search` is absent from `.zimrc` by choice: it is a performance heavyweight (性能大户). It was removed entirely (not kept as a commented-out line) during the 2026-09 comment cleanup; re-add it only when the trade-off is acceptable.

## Tool selection

- **EDITOR as the tool-selection interface** — `30-env-tools` resolves the editor once (`winc` > `nvim` > `vim` > `nano`; `winc` is invoked with `--wait`) and exports the result via `EDITOR`/`VISUAL`. `40-aliases` binds `vi`/`v`/`vim`/`edit` to the resolved `EDITOR` instead of re-probing. Invariant: `30-env-tools` always sets `EDITOR`, and its lexical position before `40-aliases` is load-bearing.
- **EZA_AVAILABLE** — the eza availability flag, resolved once in `05-tools.zsh` (lexically before `26-fzf-tab`). Consumers (`26-fzf-tab` preview style, `40-aliases` ls aliases) branch on the flag; they never re-probe eza.
- **paru: two decisions, different timing** — the `p` alias is a startup-time decision in `40-aliases`; `pac`'s helper selection is a call-time decision inside a lazy function. Both probe `command_is_available paru`, deliberately: `pac` must reflect system state at call time. Do not consolidate into a startup flag.
- **MANPAGER asymmetry** — `MANPAGER` is set whenever `nvim` is available, independent of the chosen `EDITOR`; it is nvim-only by design (`let paging=1` is nvim-specific syntax). Without nvim, man falls back to `PAGER`. Intentional, not a bug.