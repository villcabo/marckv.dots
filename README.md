# marckv.dots

Personal dotfiles for the Linux servers I administer — enhanced bash, Docker
and Compose shortcuts, Neovim and Vim for working over SSH, and Tmux.

Targets Debian 11/12/13 and Ubuntu 20.04/22.04/24.04/26.04, in **bash and
zsh**.

## Installation

### 1. Clone

```bash
git clone https://github.com/villcabo/marckv.dots.git ~/.marckv.dots
cd ~/.marckv.dots/installer
```

### 2. Dependencies

Install the dependencies for the components you plan to use.

#### Bash config

No extra dependencies required.

#### Docker aliases

Requires Docker installed on the system.

#### Tmux

```bash
# Debian / Ubuntu
sudo apt install tmux git
```

#### Neovim (nvim-lite — server-focused)

```bash
# Debian / Ubuntu — required
sudo apt install gcc make libc6-dev git ripgrep

# Debian / Ubuntu — optional (better file finder)
sudo apt install fd-find
```

| Dependency | Why |
|---|---|
| `gcc`, `make`, `libc6-dev` | Treesitter compiles parsers for syntax highlighting |
| `git` | Lazy.nvim and plugin manager clone plugins |
| `ripgrep` | fzf-lua live grep (`<leader>sg`) |
| `fzf` (v0.40+) | Fuzzy finder for file/grep picker (`<leader>ff`, `<leader>sg`) — apt's version is too old |
| `tree-sitter` CLI | Only on Neovim 0.11+, where nvim-treesitter needs it to build any parser at all — see below |
| `fd-find` | Faster file finder for fzf-lua — optional, falls back to `find` |

The last two are downloaded rather than installed from apt, so let the installer
do it:

```bash
./04-install-nvim-lite.sh --deps
```

It matters most for the `tree-sitter` CLI. On Neovim 0.11+ nvim-treesitter
cannot build a single parser without one, LazyVim asks mason for it, and mason
fetches a build that needs **GLIBC 2.39** — newer than Debian 12 (2.36) or
Ubuntu 22.04 (2.35), where it simply refuses to start and every install reports
`Installed 0/16 languages`. `--deps` pins a version that runs here and checks it
by running it:

| GLIBC | CLI version |
|---|---|
| 2.39+ | v0.26.13 |
| 2.34+ | v0.25.10 |
| older | v0.24.7 |

On Neovim 0.10 (Debian 11, Ubuntu 20.04) none of that applies: nvim-treesitter
uses its `master` branch there, which builds pre-generated C sources with `cc`
alone — verified, 16 of 16 parsers.

> With no C compiler at all, nvim-lite falls back to the parsers bundled with
> the Neovim binary — `c, lua, markdown, markdown_inline, query, vim, vimdoc`,
> measured on the v0.10.3 tarball. Note that `bash` and `python` are **not**
> among them: everything else drops to Vim's legacy regex syntax, which still
> looks coloured but no longer understands the structure.

### 3. Install components

**The whole setup, in one command:**

```bash
./install.sh                            # bash, docker aliases, tmux, CLI tools, Neovim + nvim-lite
./install.sh -c                         # same, copying the nvim-lite config (no repo dependency)
./install.sh --editor vim               # vim-lite instead of Neovim: plain Vim, nothing downloaded
./install.sh --editor none              # bash, docker aliases, tmux and CLI tools, no editor
exec bash                               # load it into the shell you ran it from
```

It shows the plan once, asks once, asks for `sudo` right then rather than
minutes in, and runs `01`, `02`, `03`, `07` and `04-install-nvim-lite.sh --full`
in that order — no `source` between steps. `./install.sh status` asks each piece
how it is; `./install.sh uninstall` undoes all of it in reverse, keeping the
Neovim binary and the system packages. A run that stopped half way is finished
by running it again: every step skips what is already in place.

Or one piece at a time — each script is independent:

```bash
./01-install-bash.sh                    # Custom bash config (robbyrussell theme, aliases, functions)
./02-install-docker-aliases.sh          # Docker & Compose shortcuts (bash + zsh)
./03-install-tmux.sh                    # Tmux config (symlink) + TPM plugin manager
./07-install-cli-tools.sh               # eza, sd, bat, rg, fd — pinned releases into ~/.local/bin, no root needed
./04-install-nvim-lite.sh               # Neovim config — server-focused, minimal (symlink)
./04-install-nvim-lite.sh --copy        # Same but copies the directory (no repo dependency)
./04-install-nvim-lite.sh --full        # Deps, the Neovim binary, the config, plugins — nothing deleted
./06-install-vim.sh                     # vim-lite: plain Vim as ~/.vim, no plugins (see vim/README.md)
```

`07-install-cli-tools.sh` downloads the official static (musl) builds of eza, sd,
bat, ripgrep and fd, each at a pinned version with a pinned SHA-256 that is
checked before anything is installed. It runs as root (into `/usr/local/bin`) or
as a user with no sudo (into `~/.local/bin`). A tool already on the PATH — from
apt too, including Debian's `fdfind` and `batcat` — is left alone. What it puts
down is recorded in `~/.local/share/marckv.dots/cli-tools.tsv`, and `uninstall`
removes only those files. eza has no aarch64 musl build, so that one tool is the
glibc build there. An archive found in `~/.cache/marckv.dots/cli-tools` (or in
`--from=<dir>`) is used instead of downloading it, checked against the same
SHA-256 — see **Offline** below.

Helper scripts:

```bash
sudo ./install-nvim.sh                          # Neovim binary (latest stable, system-wide)
./clean-nvim-data.sh                            # Wipe ~/.local/share/nvim, ~/.cache/nvim, etc.
```

**They all behave the same way.** Every script shows a preview of what it is
about to do before it does it, asks once, and takes `-y` to answer in advance.
`-h` explains it, an unknown flag exits 1, and none of them ever waits for an
answer that cannot arrive — so `ssh server './01-install-bash.sh'` works.

```bash
./03-install-tmux.sh                    # preview, then ask
./03-install-tmux.sh -y                 # preview, then go
./03-install-tmux.sh status             # is it installed, and where
./03-install-tmux.sh uninstall          # undo exactly what install did
```

One deliberate asymmetry: with no terminal to ask, **installing** goes ahead
(it has an uninstall) while **deleting** refuses and exits 2 (it does not).
`./clean-nvim-data.sh < /dev/null` will not wipe anything — say it with `-y`.

### 4. Apply

```bash
source ~/.bashrc
```

### Offline: a host with no internet

Install once by hand; after that, only the repo changes, and it travels as a
single file. The steps below use `--editor vim`, which needs nothing from the
network. For nvim-lite, see **Offline nvim-lite** after them.

**What the host must already have:** `git`, `tmux` and a full `vim` — Ubuntu
Server ships all three. A minimal Debian has `vim-tiny` and no tmux; see the
last step.

**1. On a machine with internet** (your laptop), from an up-to-date `main`:

```bash
cd ~/.marckv.dots && git switch main && git pull
git bundle create ~/marckv.bundle main             # the whole repo, one file (~0.5 MB)

# The tmux plugins the repo's tmux.conf declares, fresh from GitHub
d=$(mktemp -d) && awk -F"'" '/^set -g @plugin/ { print $2 }' tmux/.tmux.conf |
  while read -r p; do git clone -q --depth 1 "https://github.com/$p" "$d/.tmux/plugins/${p#*/}"; done &&
  tar -czf ~/tmux-plugins.tgz -C "$d" .tmux && rm -rf "$d"

# The CLI tools' archives, at the versions 07 pins (aarch64 for an ARM host)
mkdir -p ~/cli-tools && awk '$2 == "x86_64" && NF == 6 { print $3, $4, $5 }' installer/07-install-cli-tools.sh |
  while read -r repo tag asset; do curl -fsSL "https://github.com/$repo/releases/download/$tag/$asset" -o ~/cli-tools/"$asset"; done

scp -r ~/marckv.bundle ~/tmux-plugins.tgz ~/cli-tools <host>:
```

They are cloned from the list in `tmux/.tmux.conf` rather than copied from the
laptop's own `~/.tmux`, which follows the laptop's config and may not even have
TPM. The tmux plugins go along because `03-install-tmux.sh` clones TPM from GitHub,
and with no network that clone fails and stops `install.sh` at step 3. With
`~/.tmux/plugins/tpm` already there it skips the clone, and tmux loads the
plugins from that directory without a network.

**2. On the host, once per user** (root first, then `development` or whoever):

```bash
git clone -b main ~/marckv.bundle ~/.marckv.dots
git -C ~/.marckv.dots remote set-url origin https://github.com/villcabo/marckv.dots.git
tar -xzf ~/tmux-plugins.tgz -C ~
mkdir -p ~/.cache/marckv.dots && cp -r ~/cli-tools ~/.cache/marckv.dots/
~/.marckv.dots/installer/install.sh --editor vim -y
exec bash
```

`07` finds the archives in `~/.cache/marckv.dots/cli-tools`, checks each one
against its pinned SHA-256 and downloads nothing. As root it puts them in
`/usr/local/bin` for everyone, so the users after it find them on the PATH and
skip them; a user whose root did not install them needs the archives in their
own home. With no root at all, `install.sh` still works: they go to
`~/.local/bin`.

The repo has to land in `~/.marckv.dots` exactly: the line `01` adds to
`~/.bashrc` names that path, and anywhere else it loads nothing, silently.
Pointing `origin` back at GitHub means a plain `marckv update` works the day
the host gets a network.

**Updating** — make a new bundle on the laptop the same way, copy it over, and:

```bash
marckv update --from ~/marckv.bundle
```

It is `marckv update` with the bundle in place of GitHub: fast-forward only,
lists what it brought, reloads bash, and moves `origin/main` along so
`marckv whatsnew` and `marckv status` stay right. A bundle this repo cannot
use is refused before anything changes.

**Every update is verified before anything moves**, from GitHub or from a
bundle. Each new commit must be signed by the owner's key (`keys/marckv.asc`);
a merge may instead carry GitHub's (`keys/github-web-flow.asc`), the key that
signs "Merge pull request" commits — but the commits it merges are checked too.
One unsigned or foreign commit and the update is refused, with the commits
named and the working tree untouched. The keys are read from the copy already
on the host, so a commit that changes `keys/` is checked against the old ones:
taking over the GitHub account is not enough to push code to a host. It needs
`gpg` (Ubuntu and Debian ship it); `marckv doctor` says whether it is there.
`marckv update --no-verify` skips the check, and says so.

**With plain git**, where `marckv` is not available — the same bundle works:

```bash
cd ~/.marckv.dots
git status --short                       # must be empty: stop here if it is not
git log -1 --format='%h %cs %s'          # note it — it is the way back
git pull --ff-only ~/marckv.bundle main
git fetch -q ~/marckv.bundle +main:refs/remotes/origin/main
exec bash
```

"Not possible to fast-forward" means the host has commits of its own: stop and
look before anything else. To go back, `git reset --hard <the hash noted>`.
Nothing has to be reinstalled: `exec bash` loads what changed, and from then
on `marckv update --from` is available.

**Why a bundle and not rsync.** A host that got the repo with `git clone` keeps
its `.git`. rsync without `.git` leaves git on the old version, every file
"modified", and the next pull refusing to overwrite them. rsync with `.git`
turns the host into a mirror of the laptop — its branches, stashes and loose
files — and still leaves files the repo deleted unless `--delete` is added,
which cannot be undone. If rsync is used anyway: from a clean `main`, with
`--dry-run` first, without `--delete`, and with the trailing slash on the
source (`~/.marckv.dots/`), or it lands in `.marckv.dots/.marckv.dots`. rsync
must also exist on the host, which a minimal Debian does not have.

**Missing packages** (`vim`, `tmux`, `git`): download them on the laptop in a
container of the host's **exact** distro version, and install as root before
step 2:

```bash
mkdir debs && docker run --rm -v "$PWD/debs:/debs" debian:12 bash -c \
  'apt-get update -qq && apt-get install -y -qq --download-only vim tmux && cp /var/cache/apt/archives/*.deb /debs/'
scp -r debs <host>:          # then, on the host:  sudo dpkg -i debs/*.deb
```

#### Offline nvim-lite (Ubuntu 22.04+, Debian 12+)

nvim-lite downloads Neovim, ~20 plugins, 24 parser sources, fzf and the
tree-sitter CLI. `nvim-pack.sh` does all of that on the laptop, inside
`ubuntu:22.04`, and writes it to one file (~70 MB); `nvim-unpack.sh` puts each
piece where the regular installers and Neovim already look — so with no
network, nvim-lite starts exactly as it does online, and nothing in it tries to
download. One pack serves Ubuntu 22.04, 24.04, 26.04 and Debian 12, 13: the
build checks every binary's GLIBC floor (2.34 today) against 22.04's 2.35, and
the unpacker refuses an older host (Debian 11, Ubuntu 20.04).

```bash
# laptop (docker + internet), from main
~/.marckv.dots/installer/offline/nvim-pack.sh          # -> ~/marckv-nvim-<tag>.tgz
scp ~/marckv-nvim-v0.12.6.tgz <host>:

# host: step 2 above, with  install.sh --editor none -y  in place of
# --editor vim; then, once per user, root first:
~/.marckv.dots/installer/offline/nvim-unpack.sh ~/marckv-nvim-v0.12.6.tgz
```

Root's run installs Neovim in `/opt/nvim` and fzf and tree-sitter in
`/usr/local/bin`; every other user reuses them and only gets their own
plugins and parsers, with no sudo asked. Unpacking again — the way a new pack
is installed — moves the previous `~/.local/share/nvim` aside.

**When to rebuild the pack:** when nvim-lite's plugins change, or for a new
Neovim. The pack records which `nvim-lite/lua` it was built for, and
`marckv update --from` warns when a bundle brings a different one. Ignored, the
mismatch is visible: lazy tries to clone what is missing, on every start, with
no network to do it.

---

## Project structure

```
~/.marckv.dots/
├── bash/                   # Bash modules (colors, aliases, functions, theme)
├── docker-aliases/         # 23 Docker & Compose commands, with docs and tests
├── nvim-lite/              # Minimal Neovim config for servers (LazyVim)
├── vim/                    # vim-lite: plain Vim for servers, no plugins, nothing to download
├── tmux/                   # Tmux config
└── installer/              # Installation scripts (lib/common.sh is their shared base)
```

---

## Docker aliases

Twenty-three commands, in bash and zsh, each with its own page in
[`docker-aliases/docs/`](docker-aliases/docs/).

| | Host-wide | This compose project |
|---|---|---|
| what is running | `dps` | `dcps` |
| compose projects, and how much of each is up | `dprj` | |
| which build is running | `dver` | `dcver` |
| resource use, against each one's limits | `dstats` | `dcstats` |
| logs | `dlt` | `dclt` |
| shell in, or run a command | `dx` | `dcx` |
| restart | `drestart` | `dcrestart` |
| bring up | | `dcup` |
| stop and remove | | `dcdown` |
| jump to the project directory | `dcd` | |
| why a container is (un)healthy | `dhealth` | |
| what happened to a container, and why | `devents` | |
| which container has an IP | `dip` | |
| networks, and what really uses each one | `dnet` | |
| volumes, who mounts them, and how big | `dvol` | |
| images, and what you could delete | `di` | |
| delete what docker no longer uses | `dprune` | |

Every command previews what it is about to do — **naming the exact command it
will run** — before running it, and asks before anything that changes state.
Patterns are regular expressions everywhere: `dclt 'api|db'`, `dcd redmine`.

They need nothing but a POSIX shell, coreutils and docker itself — no binaries
to download. See [`docker-aliases/README.md`](docker-aliases/README.md) for the
design rules.

## Testing

The installers have a container per distro at the repo root:

```bash
docker compose up -d ubuntu24
docker compose exec ubuntu24 bash -c "cd /root/.marckv.dots/installer && ./01-install-bash.sh"
```

The docker aliases have their own suite, run in **both** bash and zsh across
seven distros:

```bash
cd docker-aliases/tests
./run.sh                       # everything
./run.sh bash dcup             # one shell, one case
docker compose up -d           # the seven distro images
```

## Contributing

1. Use the Docker Compose testing environments above
2. Test across distributions **and both shells** — most bugs found here were
   bash-vs-zsh differences that bash was perfectly happy with
3. Follow the modular structure for new features
4. Update documentation and help messages
5. Ensure backward compatibility and proper cleanup

## License

This project is open source and available under the MIT License.

---

## Author

<div align="center">
  <img src="https://github.com/villcabo.png" width="100" height="100" style="border-radius: 50%;" alt="villcabo">
  <br/>
  <strong>Bismarck Villca</strong>
  <br/>
  <br/>
  <a href="https://github.com/villcabo">
    <img src="https://img.shields.io/badge/GitHub-villcabo-blue?style=for-the-badge&logo=github" alt="GitHub Profile">
  </a>
  <br/>
  <a href="https://linkedin.com/in/villcabo">
    <img src="https://img.shields.io/badge/LinkedIn-villcabo-0A66C2?style=for-the-badge&logo=linkedin" alt="LinkedIn Profile">
  </a>
  <br/>
  <a href="https://facebook.com/villcabo">
    <img src="https://img.shields.io/badge/Facebook-villcabo-1877F2?style=for-the-badge&logo=facebook" alt="Facebook Profile">
  </a>
  <br/>
  <a href="https://x.com/villcabo">
    <img src="https://img.shields.io/badge/X-@villcabo-000000?style=for-the-badge&logo=x" alt="X Profile">
  </a>
  <br/>
</div>

---

**If this project helped you, please consider giving it a star!**

*Built by villcabo*
