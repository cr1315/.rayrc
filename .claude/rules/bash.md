---
paths:
  - "src/**"
---

# src/ Module System

The control plane `src/` is shared by every dialect (`<phase>.sh` = bash, `<phase>.zsh` = zsh, `<phase>.ps1` = PowerShell; see I1–I8 in `.claude/CLAUDE.md`). This file describes the module system with bash as the reference dialect; zsh follows the same conventions with `.zsh`.

## Module System (Numbered Prefix Convention)

Modules are directories under `src/` with a numbered prefix that controls load order:

| Prefix | Purpose | Examples |
|--------|---------|---------|
| `00_` | Bootstrap: `libs/bin` on PATH, prerequisite tools, base toolchain (group) | `00_bootstrap` (path, prereq, mise) |
| `04_` | Text tools: view, diff, process, format, edit (group) | `04_text` (bat, delta, jq, shfmt, yq, vim) |
| `06_` | File search tools: find, list, disk usage (group) | `06_filesearch` (eza, fd, gdu, navi, rg, stu) |
| `08_` | Shell itself: prompt, aliases, env, sudo (group) | `08_shell` (common, sudo, ohmyzsh) |
| `10_` | Interactive UI: fuzzy finder, prompt, history, file manager, multiplexer (group) | `10_viewer` (fzf, git, atuin, yazi, lf, tmux) |
| `18_` | Desktop GUI apps: at least their settings live in `libs/gui/` (group) | `18_gui` (iterm2, vscode, windows_terminal) |
| `20_`+ | Language/platform tools | `20_python`, `20_nodejs` |
| `40_`–`63_` | Infrastructure tools | `40_devops` (netrc, veracode, docker), `60_iac` |
| `80_`–`90_` | Misc/specialized | `80_hulft`, `90_misc` |

`02`, odd numbers (`01`, `03`, `05`, `07`, `09`) and `11`–`17` / `19` are left free for future groups. Group names must not collide under `--filter` substring matching with any other top-level name.

Each module can contain:
- **`install.sh`** — one-time setup. Only runs during `source ./install`.
- **`main.sh`** — sourced on every shell startup. Appended to `.bashrc`/`.zshrc`.
- **`disabled`** — sentinel file; if present, the module is skipped.

## Two-Level Module Hierarchy

Modules can contain subdirectories with numeric prefixes (e.g. `04_text/10_bat/`, `20_python/02_pipx/`). The parent module's `install.sh`/`main.sh` acts as a delegate:

```bash
#!/usr/bin/env bash
__rayrc_install() {
    __rayrc_module_common_setup    # sets __rayrc_ctl_dir to parent dir
    __rayrc_source_facade install  # scans subdirs and sources their install.sh in order
}
__rayrc_install
unset -f __rayrc_install
```

Subdirectory `install.sh`/`main.sh` follow the same define-call-unset pattern. `__rayrc_install` in parent and child can share the name — parent unsets before child runs.

PowerShell groups need their own delegate too (same semantics, I8); without it the children are not loaded. The loop must stay at the script's top level:

```powershell
foreach ($__rayrc_m in @(__rayrc_list_modules main)) {
    __rayrc_module_enter $__rayrc_m
    try { . $__rayrc_m.Script } catch { __rayrc_module_error $_ } finally { __rayrc_module_leave }
}
```

When adding a child in a dialect, check that every ancestor group has that dialect's delegate (`.ci/load_order.sh --ext <sh|zsh|ps1>` shows what is reachable).

## Control Plane vs Data Plane (libs/)

`src/` is the **control plane** (logic, aliases, functions). `libs/` is the **data plane** (binaries, configs). The mapping strips the numeric prefix: `__rayrc_data_dir = libs/<name_without_prefix>`. Binaries go to `libs/bin/` which is added to PATH. `libs/bin/` is no module's data plane: the entries (`src/{install,main,uninstall}.*`) define and create it, so it exists even when `--filter` skips `00_bootstrap`.

Two-level hierarchy mirrors into `libs/` as well: `src/04_text/10_bat/` → `libs/text/bat/`, `src/08_shell/10_common/` → `libs/shell/common/`. When moving or renumbering a module, use `.ci/mv_util.sh --from <module> --to <module>` (not for a module whose data dir is not its own, as `00_bin` was with `libs/bin`: mv_util would move that dir too): it moves the control plane (every dialect) and data plane together (including ignored runtime data), creates missing groups with their `.sh` / `.zsh` delegates, and warns about broken symlinks and stale path references.

Some `libs/` subdirs contain tracked config files (e.g. `libs/text/bat/config/`, `libs/viewer/lf/config/`). Do NOT add these directories wholesale to `.gitignore` — only ignore download artifacts (`.tar.gz` etc.) if needed.

## Key Internal Functions (defined in `src/core/*.sh`)

`src/core/` is the library the entries source first (I9). Each file ends by appending the functions it defines to `__rayrc_core_fns`; the entries unset that list at the end (`__rayrc_github_downloader` is left on purpose). When you add a core function, add it to its file's list; never unset by the `__rayrc_` prefix (modules keep some, e.g. `__rayrc_fnm_cleanup`).

- `core/logger.sh`
  - `__rayrc_log_info <message>` / `__rayrc_log_warn` — depth-aware logger; indents by 2 spaces per `__rayrc_source_facade` nesting level
- `core/facade.sh` — the module system, the install options, the rc file
  - `__rayrc_module_common_setup` — sets `__rayrc_ctl_dir` and `__rayrc_data_dir` for the current module
  - `__rayrc_source_facade <phase>` — scans `__rayrc_ctl_dir` subdirs and sources `<phase>.sh` in numeric order
  - `__rayrc_list_modules <dir> <phase>` — the facade's one-level listing rule (has `<phase>.sh`, no `disabled`, ordinal). `install --fzf` builds its candidates with it too, so keep the rule here only. bash prints one name per line; zsh fills `reply` (no fork at shell startup)
  - `__rayrc_parse_args` (`--filter` / `--fzf`), `__rayrc_sed_inplace`, `__rayrc_rc_block` (the managed block in `~/.bashrc` / `~/.zshrc`)
- `core/detect.sh`
  - `__rayrc_determine_os_type` / `__rayrc_determin_os_distribution` — populate the OS facts and how to call the pm (`__rayrc_package_manager` / `__rayrc_pm_update_repo` / `__rayrc_pm_install`, without sudo; all empty on macOS and Synology). No side effects: it runs on every shell start
- `core/installer.sh` — same bodies in `installer.sh` and `installer.zsh`
  - `__rayrc_github_downloader <repo> <target> <filters...>` — (legacy) downloads latest GitHub release via HTML scraping
  - `__rayrc_cqi_downloader <crate> <target> <file>` — downloads cargo-quickinstall's build of a crate, for targets upstream ships no binary for (macOS eza / navi). The version comes from cqi's own tags (`git ls-remote`, no API rate limit), newest first, so a lagging cqi build never 404s
  - `__rayrc_install_binary <file> <pattern>[=<name>]...` — extracts a downloaded asset (or takes a raw binary) and places the binaries into `libs/bin/`
  - `__rayrc_require <cmd>[=<pkg>]...` — installs missing prerequisite commands with the system pm: nothing when all are there; as root directly, otherwise only when `sudo -n true` passes; else prints what is missing and the command to run, and returns 8. Used by `bootstrap/prereq` only (the prerequisites are listed there, per dialect)
  - `__rayrc_backup_dir` — creates and prints `~/.local/rayrc/backup/<data path>/` (e.g. `gui/iterm2`): where a module keeps the user's settings it is about to replace. New backups go here (the older `<path>_rayrc_bkup_<ts>` ones in claude / vim are to be moved here later)
- `core/async.sh` — same bodies in `async.sh` and `async.zsh`
  - `__rayrc_run_async <name> <command> [<arg>...]` — for a `main.sh` that waits on the network at every shell start (`devops/netrc`'s pull, `claude update`): runs `<command>` (a shell function is fine: the child is a fork) detached by a double fork `( ... & )` with stdin / stdout / stderr off the terminal, so neither job notices nor output reach the prompt. While the rc files load there is no job control yet, even on a terminal, so the job stays in the starting shell's process group. Hence: it does nothing when stdin is not a terminal (such a shell is an env probe, e.g. Orca's hourly `bash -ilc` / `zsh -ilc` or VS Code's env resolution, not a person's shell, and its caller may kill the whole group when done: Orca does, by SIGKILL, which nothing can survive), and the job ignores SIGHUP (like nohup; the kernel sends it to the foreground group, the job included, when the terminal closes right after the shell starts). One run at a time per `<name>` (`${__rayrc_data_dir}/<name>.lock`, mkdir, with the owner's pid inside; a lock whose owner is dead is taken over at once, one with no pid yet after 60 min). A failed run (non-zero exit) leaves its output in `<name>.err`; so does a killed one (the next run moves its leftover `<name>.err.<pid>` there); the next shell warns once, the next success removes it. Gate the call on interactive shells yourself (`[[ $- == *i* ]]` / `[[ -o interactive ]]`)

## Binary Acquisition Strategy (priority order)

Core principle: every tool's binary — or a symlink to it — lives in rayrc's own dedicated location. Binaries land in `libs/bin/` (added to PATH); rayrc manages them itself, self-contained, so keep the external dependency and host footprint minimal. Favor plain `curl`/`tar` over anything that mutates the host system.

When adding a module, pick the acquisition method in this order of preference:

1. **Official install script (highest priority)** — if the tool ships its own installer, read its source first. If it robustly auto-detects OS/arch (glibc vs musl, macOS, etc.), pipe it and point its output at `libs/bin/` instead of hand-rolling a GitHub download. The uv module is the reference implementation (`python/uv`'s `install.sh`):
   ```bash
   curl -LsSf https://astral.sh/uv/install.sh \
       | env UV_INSTALL_DIR="${__rayrc_bin_dir}" UV_NO_MODIFY_PATH=1 sh
   ```
   - Use the installer's own env vars to (a) target `libs/bin/`, (b) stop it from editing shell rc files (rayrc owns PATH), (c) keep a flat layout with no extra env script.
   - Wrap the pipe in a subshell with `set -o pipefail` so a mid-pipe failure is caught, then `return 8` on failure.

2. **Direct GitHub release download** — use when the tool ships no install script, or the one it ships relies on a system package manager. Download the release asset directly, extract it if it's a zip/tar, and move only the binary into `libs/bin/`. See the mechanics per asset type in "Adding a New Tool Module" below.

3. **System package manager (last resort)** — only when neither of the above is possible, and only through `__rayrc_require` (today: the prerequisite tools in `bootstrap/prereq`). Avoid when you can: it updates package-manager caches and pulls in transitive dependencies, which bloats the image and couples rayrc to the host's package state. The whole point is to stay lean and self-managed.

## Load-Order Constraints

`__rayrc_source_facade` sources modules in `ls -1` order: by number, and **alphabetically when numbers are equal**.

Principle: things that depend on nothing, or that others depend on, get small numbers; things that combine others get large numbers. Only two of the three kinds of dependency actually constrain the order:

| Kind | Meaning | Constrains order? |
|------|---------|-------------------|
| ① Install-time | an `install.sh` runs another tool installed earlier in the same session | **Yes** |
| ② Load-time | a `main.sh` sets or overwrites shell state (`PROMPT_COMMAND`, `bind`, aliases, env vars); the later one wins | **Yes** |
| ③ Run-time | a command calls another tool from PATH when the user runs it (navi → fzf, fzf preview → bat) | **No** — all binaries are in the flat `libs/bin/`, which `bootstrap/path` puts on PATH first |

Current ①② constraints (modules named without `NN_`; check the actual order with `.ci/load_order.sh`, and re-check this table when renumbering):

| # | Constraint | Reason |
|---|------------|--------|
| C1 | `bootstrap/path` < everything | adds `libs/bin` to PATH; later `command -v` guards rely on it |
| C6 | `bootstrap/prereq` < `bootstrap/mise` (①) | the mise installer needs curl, which prereq makes sure of |
| C7 | `filesearch/fd` < `devops/netrc` (①) | netrc finds `~/.ssh/**/*.netrc` with `libs/bin/fd` (full path) at install and at every shell start |
| C8 | `bootstrap/mise` < `claude` (①) | claude's install probes Bedrock with `mise exec aws` when no aws v2 is on hand; mise's install exports `MISE_*` for it. Not on `iac/aws`: an aws it installed earlier is used, never required |
| C9 | `devops/netrc` < `devops/veracode` (②) | veracode's main reads the `machine api.veracode.com` entry of the `~/.netrc` that netrc's main rebuilds at every shell start. That rebuild is synchronous (from `~/.ssh` as it is); the `git pull` of `~/.ssh` and the rebuild after it run in the background, so what a pull brings reaches veracode from the next shell |
| C2 | `shell/common` < `viewer/git` | gitstatus overwrites `PROMPT_COMMAND=smile_prompt` by assignment |
| C3 | `viewer/git` < `viewer/atuin` | gitstatus assigns (not appends) `PROMPT_COMMAND`; if it ran after atuin, atuin's bash-preexec hook would be lost and history would stop being recorded |
| C4 | `viewer/fzf` < `viewer/atuin` | both bind **Ctrl-R**; atuin must win |
| C5 | `viewer/yazi` < `viewer/lf` | both want **Ctrl-O**; lf wins for now (yazi's bind is commented out) |

## Adding a New Tool Module

1. Pick the group:
   - `text` / `filesearch` — single-purpose CLIs whose `main.sh` only sets env vars or aliases (no ②)
   - `shell` — the shell itself (prompt, aliases, env, sudo)
   - `viewer` — interactive tools that bind keys or touch `PROMPT_COMMAND` (②), or that combine tools from the other groups
2. Pick the number inside the group:
   - `0x` — base that other tools in the group need at install time (①), e.g. `00_bootstrap/00_prereq`
   - `1x` — independent single-purpose CLI, or the base of the group. Order does not matter, so the same number is fine
   - `2x`+ — modules that touch shell state (②) or combine others. The later it must load, the larger the number; leave gaps
   - When two modules compete for a key, give the one that should win the larger number
   - **Never give the same number to modules with a ② "later wins" relation** — alphabetical order would decide (e.g. `20_atuin` < `20_git` would break C3)
3. Create `src/<group>/<NN>_<tool>/install.sh` following the define-call-unset pattern. Its data dir is `libs/<group without prefix>/<tool>/`
4. Check GitHub releases for asset naming (`curl -s https://api.github.com/repos/<owner>/<repo>/releases/latest | grep '"name"'`)
5. Post-download handling: `__rayrc_install_binary "${__rayrc_data_dir}/<tool>.tar.gz" <tool> || return 8` (`src/core/installer.{sh,zsh}`). It extracts .tar.gz / .tar.xz / .tar.bz2 / .zip into a temp dir, finds the binary by name at any depth (flat or nested archives alike, no GNU `--transform` / BSD `--strip-components` split), places it into `${__rayrc_bin_dir}` atomically, and removes the download. A raw binary asset (jq) is placed as is; rename with `'<pattern>=<name>'` (gdu: `'gdu_*=gdu'`)
6. Tools without macOS releases: if cargo-quickinstall has a build, use `__rayrc_cqi_downloader <crate> <aarch64|x86_64>-apple-darwin <file>` (eza / navi). Avoid Homebrew bottles: they may link to brew's own dylibs (eza's links `@@HOMEBREW_PREFIX@@/opt/libgit2`). Otherwise the `*)` fallback warns and returns 8

## Conventions

- All internal functions/variables use `__rayrc_` prefix to avoid namespace collisions
- Functions are `unset -f` after use to keep the shell environment clean
- Modules should call `__rayrc_module_common_setup` at the start of both `install.sh` and `main.sh`
- `main.sh` files should guard with `command -v <tool> >/dev/null 2>&1 || { return; }` if they depend on an optional binary
- Use exit/return code `8` for failures (project convention)
- During `install`, `libs/bin/` is not yet in PATH; guard sub-modules that depend on a tool installed earlier in the same session using the exported env var (e.g. `[[ -x "${PIPX_BIN_DIR}/pipx" ]]` instead of `command -v pipx`) and invoke via full path (`"${PIPX_BIN_DIR}/pipx" install ...`)
- zsh: rayrc does not run `compinit`; load completions only when it has already run (`(( ${+functions[compdef]} )) && ...`). Never use `path` as a local name (it is tied to `$PATH`)

### PowerShell (`*.ps1`)

- UTF-8 with BOM (`.editorconfig`; Windows PowerShell 5.1 reads BOM-less files as ANSI)
- Module scripts are dot-sourced at the top level by the delegates: no `__rayrc_install` / `__rayrc_main` wrapper; guard with `if (Get-Command <tool> -CommandType Application -ErrorAction SilentlyContinue) { ... }` or `return`
- `$__rayrc_ctl_dir` / `$__rayrc_data_dir` / `$__rayrc_bin_dir` are valid only while loading; everything named `__rayrc_*` is removed at the end, so name module-local leftovers `$__rayrc_<module>_*` and never reference them from deferred scriptblocks (key handlers)
- Install output: only the facade's indented `[rayrc] setting up for <module>..` lines, plus a warning when something finally fails. Discard tool output (`*> $null`)
- A tool that `main.ps1` runs at every shell start is run through `__rayrc_resolve_exe <name>` (`& $exe ...`), not by name: a Scoop shim relaunches the real exe as a child process (about +0.35 s per call), and the resolver returns the real exe from `<scoop>\shims\<name>.shim` (falls back to `Get-Command -CommandType Application`; nothing when absent, so it doubles as the guard)
- Helpers in `src/core/facade.ps1` (`__rayrc_path_prepend`, `__rayrc_resolve_exe`) and `src/core/installer.ps1` (the rest): `__rayrc_retry { <returns $true/$false> }` (retries a failed download 3 times, 1 / 2 / 3 s apart), `__rayrc_scoop_install <app> [-Bucket]` (quiet, retried), `__rayrc_run_installer <url> [-Environment @{}]` (official `irm | iex` installers in a child process, so their `exit` cannot end the session; quiet, retried), `__rayrc_path_prepend`, `__rayrc_backup_dir` (the same `~/.local/rayrc/backup/<data path>/` as bash / zsh), `__rayrc_link_dir` / `__rayrc_backup_item` (ad-hoc backup + junction; to be replaced by the uninstall story's backup helper)
- `src/core/async.ps1`: `__rayrc_run_async <Name> <FilePath> [<Argument>...]` — the bash / zsh `__rayrc_run_async` without fork: `<FilePath>` (an exe, or a `.ps1` that loads what it needs and returns its result by `exit`) runs in a window-less child PowerShell (`-NoProfile`, `core/async_child.ps1`), so no shell function can be passed. Same `<Name>.err` / `<Name>.lock` (an open file with FileShare None; the OS releases it when the child dies). Arguments may contain no `"` and may not start with `-`
- Guard Windows-only code with `$env:OS -eq 'Windows_NT'` (`$IsWindows` is undefined in 5.1)
