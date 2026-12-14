# AGENTS.md

Guidance for coding agents working in this repository. It is the only
instructions file on purpose: Claude Code reads `AGENTS.md` directly since
v2.1.277, but only when no `CLAUDE.md`, `.claude/CLAUDE.md` or `CLAUDE.local.md`
exists here or above — adding one silently stops it from reading this file.

## Project Overview

**marckv.dots** is a personal Linux dotfiles repo for servers: modular bash, Docker aliases with colored output and previews, a server-focused Neovim (`nvim-lite/`), plain Vim (`vim/`), and Tmux. Targets Debian/Ubuntu: Debian 11/12/13 and Ubuntu 20.04/22.04/24.04/26.04.

**Everything here must earn its place on a server.** Configuration that only
runs on a workstation — a full editor setup, a terminal emulator, build
helpers — belongs in a separate, private repo, not here.

## Commands

### Installation (run from `installer/`)

`./install.sh` runs the whole setup — 01, 02, 03, 07 and the editor (`--editor
nvim`, the default, is `04 --full`; `vim` is `06`; `none` skips it) — after one
preview and one confirmation, passing `-y` to each. It re-implements nothing:
a change to what a piece installs belongs in that piece's own installer. Its
`uninstall` uses `confirm_destructive` (it deletes TPM's plugins and Neovim's
data), so a pipe is a no there; `install` uses plain `confirm`.

Core installers — numbered prefixes define execution order. Each supports `install` (default), `status`, and `uninstall`:

```bash
./01-install-bash.sh                    # Bash modules (robbyrussell theme, aliases, functions)
./02-install-docker-aliases.sh          # Docker & Compose shortcuts (bash + zsh)
./03-install-tmux.sh                    # Tmux config (symlink) + TPM
./07-install-cli-tools.sh               # eza, sd, bat, rg, fd: pinned release + SHA-256, ~/.local/bin without root
./04-install-nvim-lite.sh [--copy]      # Server-focused Neovim config (symlink, or copy)
./06-install-vim.sh [--copy]            # vim-lite as ~/.vim — install.sh --editor vim uses it instead of 04
```

`04-install-nvim-lite.sh` also orchestrates the whole Neovim stack, because the
four scripts that used to do it separately left the user as the orchestrator:

```bash
./04-install-nvim-lite.sh --full        # deps, nvim, config, sync — in that order
./04-install-nvim-lite.sh --reinstall   # the same, after clean wipes Neovim's data
./04-install-nvim-lite.sh -d -s         # any subset; the flags compose
./04-install-nvim-lite.sh status
```

`deps` runs before `nvim` and `sync` on purpose: `gcc` has to exist before the
sync step compiles treesitter parsers. Add `-y` to skip every confirmation.

It delegates rather than duplicating — `install-nvim.sh` for the binary (it
needs root; this one does not) and `clean-nvim-data.sh` for the data dirs.

`07-install-cli-tools.sh` pins a version and a SHA-256 per tool and architecture
in a table at the top of the script (never the GitHub API), and checks the hash
and runs `--version` before installing. A tool already on the PATH, apt's
`fdfind`/`batcat` included, is left alone. Its manifest
(`~/.local/share/marckv.dots/cli-tools.tsv`) is what `uninstall` reads: it
removes only those files, and keeps one whose hash changed since install. To
bump a version, change the row and recompute the hash from the downloaded asset.
An archive already in `~/.cache/marckv.dots/cli-tools` (or `--from=<dir>`) is
used instead of downloading it, with the same hash check: that is how a host
with no internet gets the tools, and why `install.sh` works offline once the
archives are there.

Helpers (not part of the numbered lifecycle):

```bash
sudo ./install-nvim.sh [-y]             # Neovim binary, system-wide
./clean-nvim-data.sh [-y]               # Wipe ~/.local/share/nvim, ~/.cache/nvim, etc.
```

### Testing (always use Docker, never test on host)

Installers — the repo-root `docker-compose.yml`. Service names have **no dash**
(`ubuntu24`, not `ubuntu-24`):

```bash
docker compose up -d ubuntu24                   # Start primary test container
docker compose exec ubuntu24 bash               # Enter container
# Inside: cd /root/.marckv.dots/installer && ./01-install-bash.sh

for dist in ubuntu24 ubuntu22 debian12; do
    docker compose exec $dist bash -c "cd /root/.marckv.dots/installer && ./01-install-bash.sh"
done

docker compose down
```

`install-nvim.sh` has a scenario suite of its own, because what it gets wrong
is distro-specific — which Neovim binary a given GLIBC can run, and whether
what it leaves behind is reachable by anyone but root:

```bash
cd installer/tests
./run.sh                       # seven distros, every scenario file
./run.sh debian11              # one — the GLIBC 2.31 case
```

It writes to `/opt` and `/etc/profile.d`, so it only ever runs in a container.

`oneshot.test.sh` runs `install.sh` the way a person does: as a normal user
with a sudo password, answering in a terminal, twice, and in copy mode. Its
checks are the ones made by hand afterwards — the password asked once and
before step 1, nothing in the user's home owned by root, `nvim` on the PATH of
the user's next login shell. The image needs `sudo` for it.

`lifecycle.test.sh` runs alongside it and tests the *shape* rather than the
outcome (S7-S10 are the exception: they cover `07-install-cli-tools.sh` as root, with
a wrong hash, as a user with no sudo, and with no internet — curl shadowed by one
that fails and logs every call; S7 removes the image's apt ripgrep and
fd-find to test a real install, and puts them back): that every installer answers `--help`, exits 1 on an unknown flag,
never hangs on a closed stdin, survives install → status → uninstall, and that
a delete refuses to happen unattended. It is what keeps `lib/common.sh` a
contract instead of a comment.

**Answer a prompt with `script(1)`, never with a pipe.** `printf 'no\n' | ...`
does not say no: `confirm` sees a non-terminal stdin and assumes yes, so the
pipe silently became a yes and one scenario went on passing while testing
nothing. `answer n "bash $I --version v0.10.3"` in `install-nvim.test.sh` gives
it a pty, and an assertion checks the reply was actually read.

**The answers' stdin must close exactly when the command finishes** — both
other choices hang, and both were made in `oneshot.test.sh`. Left open after
the command exits, `script` never exits (40 minutes, after `install.sh` had
already printed "Cancelled"). Closed before it, `script` spins at full CPU and
stops relaying the pty, so the command blocks writing to a terminal nobody
reads. And `script`'s own exit code is 0 whenever the command ends with stdin
still open. So `as_user_tty` has the command write `$?` to a marker file, holds
stdin open until that file appears, and reads the code from it. Give every such
call a timeout sized to what it runs, so a hang fails in a minute and names its
scenario.

`nvim-lite` has one too, for the same reason — whether a parser can be built at
all depends on the distro's GLIBC, in two different ways depending on the
Neovim version:

```bash
cd nvim-lite/tests
./run.sh                       # eight distros, Debian 10 included
./run.sh debian12              # one — the GLIBC 2.36 case, the awkward one
```

The offline nvim-lite pack has its own, and every container runs with
`--network none`; curl, wget and git are wrapped to log each call, so
"offline" is measured, not inferred:

```bash
cd installer/offline/tests
PACK=~/marckv-nvim-v0.12.6.tgz ./run.sh   # five supported distros + Debian 11 (must refuse)
./run.sh ubuntu22                          # builds a pack first when PACK is unset
```

vim-lite has one as well — what changes per distro is the Vim version (8.1 on
Debian 10, 8.2 on Debian 11 and Ubuntu 20.04, 9.x after) and therefore which
features exist:

```bash
cd vim/tests
./run.sh                       # eight distros, concurrently
./run.sh debian11              # one — Vim 8.2, no live pickers
```

Docker aliases — their own harness, which also carries `bats` and `zsh`:

```bash
cd docker-aliases/tests
./run.sh                       # every case, bash + zsh
./run.sh bash dcup             # one shell, one case — the fast loop
docker compose up -d           # the 7 distro images
docker compose exec -T ubuntu24 /repo/docker-aliases/tests/run.sh
```

### Neovim Lua formatting
Follows `nvim-lite/stylua.toml`: 2-space indent, 120 column width.

## Architecture

### Deployment model
No symlinks. Installers append `source` lines to `~/.bashrc` and `~/.bash_aliases` that point into the repo (e.g., `~/.marckv.dots/bash/.bashrc`). Changes in the repo are immediately live. Backups are created with timestamps before any modification.

### Bash module load order (bash/.bashrc)
`colors.sh` → `environment.sh` → `completion.sh` → `aliases.sh` → `functions.sh` → `help.sh` → `marckv.sh` → `themes/robbyrussell.sh` → `welcome.sh` → `~/.bash_aliases` → `~/.bash_local` → `/etc/profile.d/*`

Colors must load first as other modules depend on them. The theme depends on functions from `colors.sh` and `functions.sh`.

### Installer conventions
- **`installer/lib/common.sh` is the shared ground — source it, do not re-implement it.**
  It carries colors, `info`/`success`/`warn`/`error`/`die`, `INSTALLER_DIR` /
  `MARCKV_DOTS_DIR`, `PRIV_MODE` + `_run`, the preview helpers, the two
  confirmations, and `installer_main`. It exists because eight scripts had
  copy-pasted versions of all of it, which is exactly why they had drifted into
  three different palettes, two prompt styles, and five without a preview.
- A script with flags of its own extends the shared parser instead of replacing
  it: override `installer_flag` (return 0 when the argument is consumed) and,
  if the help needs more than the three verbs, `installer_usage`
- Numbered prefixes (`01-` … `07-`) on core installers define the numbering, not
  the run order (`install.sh` runs 07 before 04). `05` is unused: a number is
  never reused or shifted, because servers and `marckv install` call these
  scripts by name
- Every core installer supports the `install` / `status` / `uninstall` lifecycle — keep parity when adding new ones
- **Every installer previews before it acts, and takes `-y`.** The preview goes
  to *stdout*, unlike docker-aliases which puts it on stderr: an installer's
  output is the record, and `./01-install-bash.sh | tee install.log` should
  capture what it was about to do
- **Two confirmations, and the difference is not stylistic.** `confirm` treats a
  non-terminal stdin as a yes, so `ssh host ./install-nvim.sh` installs instead
  of dying at a prompt nobody can answer. `confirm_destructive` refuses (exit
  **2**, so a caller can tell "declined" from "could not ask") because a delete
  has no uninstall. Deleting anything the user did not put there uses the second
- Architecture detection (x86_64/aarch64) for binary downloads
- User privilege detection: root → direct install, sudo user → sudo install, regular user → `~/.local/bin`
- `04-install-nvim-lite.sh` defaults to a symlink (live edits from repo); `--copy` snapshots the dir so the host no longer depends on the repo path

### Component layout
- `bash/` — modules loaded by `bash/.bashrc` (see load order above)
- `bash/bin/` — the repo's own commands (`ips`), appended to PATH by
  `environment.sh`. A tool goes here as an executable, not as a function in
  `functions.sh`, when it must also run from zsh (a laptop on zsh never loads
  `bash/`) — and it follows the POSIX-plus-coreutils rule below, since it ships
  to servers too
- `bash/marckv.sh` — the `marckv` command (`update [--from <bundle>] [--no-verify]`, `reload`, `help`, `cd`,
  `status`, `version`, `whatsnew`, `install`, `doctor`). A function, not a
  `bash/bin/` tool, because `update`/`reload`/`cd` must act on the calling
  shell. `install` and `status` delegate to `installer/`, never re-implement it
- `keys/` — the public keys `marckv update` checks every incoming commit
  against: `marckv.asc` (the owner; any commit) and `github-web-flow.asc`
  (GitHub; merge commits only). Read from the copy already on the host, before
  the update — so changing a key is itself checked against the old keys. A new
  signing key goes here in a commit signed by the CURRENT one, or no host will
  ever accept it. Its scenarios: `bash/tests/verify-update.test.sh`
- `installer/offline/` — nvim-lite for hosts with no internet (Ubuntu 22.04+,
  Debian 12+). `nvim-pack.sh` runs the real installers inside `ubuntu:22.04` and
  harvests what they downloaded; `nvim-unpack.sh` drops each piece where the
  installers and Neovim already look (install-nvim.sh's `/tmp` cache,
  `~/.local/share/nvim`, `/usr/local/bin`). **No installer has an offline
  mode, and none should get one** — feed the paths they read instead. Scripts
  here source `../lib/common.sh`, which is why it resolves its paths from its
  own location
- `docker-aliases/` — docker/compose shortcuts for bash and zsh. Twenty-three
  commands — the compose project (`dcup dcdown dcrestart dcx dclt dcps dcver
  dcstats dcd`), looking at the host (`dps dprj dip dnet dvol di dver dstats
  dhealth devents dlt`) and acting on it (`dx drestart dprune`) — one file each
  in `commands/`, a completion pair each in `completions/`, a doc page each in
  `docs/`, a bats case file each in `tests/cases/`. Adding a command means
  adding those four; `init.sh` and `completion.bats` glob and need no editing.
  **Read `docker-aliases/README.md` before changing anything there** — its
  design rules (mandatory preview, preview on stderr, confirmation scaled to
  blast radius, resolve files and profiles exactly as docker does) are the
  reason it exists in that shape.
- `nvim-lite/` — LazyVim trimmed for servers, with its own `stylua.toml`
- `vim/` — vim-lite: plain Vim for servers with no internet or an EDR. Installed
  as `~/.vim` (symlink, or `--copy`). **No plugins, by design**: everything is
  Vim script that ships with Vim (findfunc, wildtrigger, matchfuzzy, the
  `comment`/`hlyank`/`osc52` packages). `vimrc` is split — the part above
  `if 1` is all vim-tiny can read; the rest is skipped without +eval. State
  (swap, backup, undo, netrw) goes to `~/.local/state/vim`, never into `~/.vim`,
  which is the repo. `colors/gentleman.vim` is generated from the Neovim theme
  with `nvim_get_hl`, not picked by hand. Read `vim/README.md` before changing it
- `nvim-lite/VERSION` — plain text, semver over the CONFIG (not over Neovim).
  Bump it in the same commit as the change it describes: major when something
  in use is gone or a keymap moved, minor for new plugins/parsers/filetypes,
  patch for fixes. Plain text and not Lua because both the installer
  (`$(<VERSION)`) and `lua/config/branding.lua` read it, and one source beats
  parsing Lua from shell. It shows on the start screen and in `:LiteVersion`
- `tmux/` — multiplexer config

### Docker test environments
Two, on purpose:

- **`docker-compose.yml` (repo root)** — mounts the repo read-only at
  `/root/.marckv.dots` in 8 containers (debian10/11/12/13,
  ubuntu20/22/24/26) for exercising the **installers**. Primary target:
  `ubuntu24`. It also mounts the host's docker socket, so never run the
  aliases' suite there.
- **`docker-aliases/tests/compose.yml`** — 7 containers (adds ubuntu26),
  mounting the repo at `/repo` and carrying `bats` and `zsh`, for the aliases'
  own suite. Mounts **no docker socket**: a socket would let a test inside a
  container act on the host's real containers.

Two traps in the aliases' suite, each paid for once:

- **`tests/helpers/shim.bash` is an unquoted heredoc.** A backtick anywhere in
  it — a comment included — runs a command on the host every time the shim is
  written. It has happened twice (`images`, then `docker logs`). Quote names
  with `"…"` in its comments, never with backticks.
- **A case whose command asks for confirmation must be given its answer.**
  `declined` and `answer` pipe one in; `out_of` and `in_dir` give no stdin, so
  add `</dev/null` to the snippet. Without it the prompt reads whatever stdin
  the run inherited — EOF from a terminal, so it passed, but a run started in
  the background hung until it was killed. Run bats itself with `</dev/null`
  too.


## Shell portability (bash **and** zsh)

Everything shipped here has to behave identically in both. Every one of these
cost a real bug, found only by running the code in zsh — bash was happy in all
of them. Re-read this list before assembling any list, array or pattern.

| Trap | bash | zsh |
|---|---|---|
| `for f in $var` | splits on whitespace | does **not** split — collapses to one item |
| Array index | 0-based | 1-based |
| Expanding a variable whose *name* is in another variable | `${!v}` | `${(P)v}` — **no portable form**; pass data, not variable names |
| `${var,,}` | lowercases | syntax error |
| `IFS=, read -ra` | works | needs `read -rA` |
| `status` as a variable | ordinary | **read-only** (zsh's name for `$?`) — assigning aborts the function. `path` is tied to `PATH`: reading into it replaces the command search path. Same for `argv`, `options`. Written three times in one session; `ui.bats` now fails on any of them |
| `${d/#$HOME/\~}` — a tilde in the replacement | `~/x` | keeps the backslash: `\~/x`. Cut the prefix instead: `"~${d#"$HOME"}"` |
| `(` inside an expansion pattern — `${s%% (*}` | literal character | opens a glob group; unterminated, aborts. Quote it: `${s%%" ("*}` |
| `${var:+$'\n'}` | expands the escape | does **not** — put the newline in a plain variable first |
| `local x` on an already-local name | silent | **prints** the variable |
| `${(f)"$var"}` — splitting a VARIABLE on newlines | n/a | **parse error**, `bad substitution`. `${(f)"$(cmd)"}` is fine, the same flag over a plain variable is not. Use `${(f)var}`, which also yields **0** elements when empty instead of one blank |

The way out of most of them is the same: **iterate, never index**, and when two
values must stay paired, join them into one record (`"$a<TAB>$b"`) instead of
keeping parallel arrays. When the answers to a batch of questions come back in
order (one `date -f -` for every timestamp on screen), read them as a queue —
take the head, `${q%%$nl*}`, drop it, `${q#*$nl}` — instead of indexing.

One trap is not bash-versus-zsh but locale, and it hits both: `${#x}` counts
**characters only under a UTF-8 locale**. Under C or POSIX — a minimal Debian
with no locale configured, an ssh that does not forward `LANG`, the test
containers — it counts bytes, and every `—`, `→` or `…` in a table cell stole
columns of padding. `_pad_into` measures with the UTF-8 continuation bytes
dropped when the shell is counting bytes; anything else that measures display
width must do the same.

Nerd Font glyphs are a related trap: they live in the Unicode Private Use Area
and do not survive every editor or transfer. Write them as `\uXXXX` escapes,
never as literal characters — `docker-aliases/lib/ui.sh` once shipped with every
glyph silently emptied, and a blank icon looks exactly like one the terminal
cannot draw.

## Shipped scripts use only a POSIX shell and coreutils

`sd`, `rg`, `fd`, `bat`, `eza`, `jq` are excellent and **none of them is on a
fresh Debian server**, which is where these scripts run.

If your own tooling prefers `rg`/`fd`/`sd` over `grep`/`find`/`sed`, that
preference covers the commands *you* run while working, never what gets
written into a script here. Anything written into a script in this repo must survive on a
box with nothing installed. `docker-aliases/tests/cases/ui.bats` enforces it —
an `sd` reached `dcver.sh` once and only the distro matrix caught it.

## Conventions

- **Shell**: `#!/bin/bash` or `#!/usr/bin/env bash`, use `set -e`
- **Functions**: snake_case (`get_compact_pwd`, `git_prompt_info`)
- **Constants**: UPPERCASE (`MARCKV_DOTS_DIR`, `BASH_MODULES_DIR`)
- **Colors**: tput with ANSI fallback pattern (see `bash/colors.sh`)
- **Logging**: `info()`, `success()`, `warn()`, `error()` functions with colored `[INFO]`/`[OK]`/`[WARN]`/`[ERROR]` prefixes
- **Commits**: Conventional Commits ([conventionalcommits.org](https://www.conventionalcommits.org/en/v1.0.0/))
  - Only commit when explicitly asked by the user
  - Single line, maximum 100 characters
  - Format: `<type>[optional scope]: <description>`
  - Types: `feat`, `fix`, `refactor`, `docs`, `chore`, `style`, `test`
  - Examples: `feat(docker): add dip command to search containers by IP`
  - No body, no footer, no multi-line messages
- **Pull requests**: body in Spanish — what was decided and why, and how it was
  validated (commands and distros); `Closes #N` when there is an issue. Merged
  with a merge commit, never squashed
- **Releases**: semver over the repo; major when something in use is removed or
  renamed. A signed annotated tag on `main` after the merge, titled
  `vX.Y.Z — <summary in Spanish>`, with Spanish notes that open with anything
  a server must do before updating
- **New features**: Add as modular files in existing directories, not monolithic scripts
- **Renames in git**: stage *both* sides in the **same** commit. Staging the new
  path in one commit and the deletion in the next records create+delete instead
  of a rename, and `git log --follow` stops reaching the history
- **Pin what you download**: installers and Dockerfiles pin versions
  (`DOCKER_VERSION`, `COMPOSE_VERSION`, `BATS_VERSION`) and never call the
  GitHub API — it rate-limits at 60/h unauthenticated, which surfaces later as
  build failures nobody can reproduce
- **Verify, do not assume**: check behaviour against the real tool before
  encoding it. Several bugs here came from believing docker worked a certain
  way — `--env-file` after `up` is rejected, `-f` disables the automatic
  `docker-compose.override.yml` merge, `--profile` *replaces* `COMPOSE_PROFILES`
  rather than adding to it
