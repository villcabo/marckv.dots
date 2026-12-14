#!/bin/bash
#
# Installs eza, sd, bat, ripgrep and fd from their official GitHub releases.
# Pinned version, pinned SHA-256, static musl builds where the project ships
# one, so the same binary runs on Debian 11 through Ubuntu 26.04.

set -e

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"

INSTALLER_NAME="07-install-cli-tools.sh"
INSTALLER_ABOUT="Installs eza, sd, bat, ripgrep and fd (pinned, SHA-256 verified) without needing root.
  With no internet: copy the pinned archives to ~/.cache/marckv.dots/cli-tools,
  or pass --from=<dir>. A local archive is checked against the same SHA-256."

TOOLS="eza sd bat rg fd"

# tool  arch  repo  tag  asset  sha256
#
# Every SHA-256 below was computed from the downloaded asset and matches what
# GitHub reports for it. ripgrep also publishes a .sha256 file per asset, and
# those agree. eza ships no musl build for aarch64, so that row is the glibc one.
CLI_TABLE='
eza x86_64  eza-community/eza  v0.23.5  eza_x86_64-unknown-linux-musl.tar.gz                e06eebab74b73d6b7d51a796a353824b001bea82df077706382e100815d28904
eza aarch64 eza-community/eza  v0.23.5  eza_aarch64-unknown-linux-gnu.tar.gz                40b87ae8628aa2ff0f0d2dc24ab52f689631366385c3da630bae745671fd71ec
sd  x86_64  chmln/sd           v1.1.0   sd-v1.1.0-x86_64-unknown-linux-musl.tar.gz         02f00f4777d43e8e95b7b8d49e1a0d6e502fed4b8e79c1c8b8063857a30caa2e
sd  aarch64 chmln/sd           v1.1.0   sd-v1.1.0-aarch64-unknown-linux-musl.tar.gz        ec8c93c0533ff21f4851d11566808d4082544baf063d9b96ea77c27e98b7cd99
bat x86_64  sharkdp/bat        v0.27.0  bat-v0.27.0-x86_64-unknown-linux-musl.tar.gz       350b244087c555d316f82c3c2ee45e3273b4dac2530890be892452eb8aa3d22c
bat aarch64 sharkdp/bat        v0.27.0  bat-v0.27.0-aarch64-unknown-linux-musl.tar.gz      4a071fc6bcf3cd6eca70981b172cf0f0e25ba8caa286daddaf4303576172f9bd
rg  x86_64  BurntSushi/ripgrep 16.0.0   ripgrep-16.0.0-x86_64-unknown-linux-musl.tar.gz    54268ab4643c00a290a29b0086066d64b3f56236dd805ec64629a86f9bd29fd0
rg  aarch64 BurntSushi/ripgrep 16.0.0   ripgrep-16.0.0-aarch64-unknown-linux-musl.tar.gz   374f1886be881e8e8683d7107278f7af1b6017fda75eb97de71f5783f42b0110
fd  x86_64  sharkdp/fd         v10.5.2  fd-v10.5.2-x86_64-unknown-linux-musl.tar.gz        7e2d07fa2b8807642aaec67b7e2972a9fbe4db26fcb340a7372392db42b26694
fd  aarch64 sharkdp/fd         v10.5.2  fd-v10.5.2-aarch64-unknown-linux-musl.tar.gz       63ea52cb31586e6d98efa2f06d73d542f16c7d0c4af0f07b579aaf9714cf907a
'

# Records what THIS installer put down, so uninstall never touches an apt
# package or another installer's binary. tool<TAB>path<TAB>version<TAB>sha256
MANIFEST="${XDG_DATA_HOME:-$HOME/.local/share}/marckv.dots/cli-tools.tsv"

# Archives found here are used instead of downloading them. This is what makes
# a host with no internet work: the archives travel from a machine that has it,
# and nothing else changes — the same SHA-256 check, the same install. A file
# from anywhere is as safe as a download, because the hash is pinned here.
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/marckv.dots/cli-tools"

installer_flag() {
    case "$1" in
        --from=*) CACHE_DIR="${1#--from=}"; return 0 ;;
    esac
    return 1
}

if [[ "$PRIV_MODE" == "root" ]]; then
    DEST_DIR="/usr/local/bin"
else
    DEST_DIR="$HOME/.local/bin"
fi

# Debian and Ubuntu rename two of them to avoid a name clash.
_candidates() {
    case "$1" in
        bat) echo "bat batcat" ;;
        fd)  echo "fd fdfind" ;;
        *)   echo "$1" ;;
    esac
}

_spec() { # <tool> -> "repo tag asset sha" for this machine, or nothing
    local arch
    arch="$(uname -m)"
    echo "$CLI_TABLE" | awk -v t="$1" -v a="$arch" '$1 == t && $2 == a { print $3, $4, $5, $6 }'
}

_sha() { sha256sum "$1" | awk '{print $1}'; }

_cached() { [[ -f "$CACHE_DIR/$1" ]] && echo "$CACHE_DIR/$1"; } # <asset> -> path, or fails

# Put a directory just used on PATH, for the rest of THIS run.
_adopt_dir() {
    case ":$PATH:" in
        *":$1:"*) ;;
        *) PATH="$1:$PATH"; export PATH; info "Added ${BOLD}$1${NC} to PATH for this run" ;;
    esac
}

# manifest_get <tool> -> the record, or nothing
_manifest_get() {
    [[ -f "$MANIFEST" ]] || return 0
    awk -F'\t' -v t="$1" '$1 == t' "$MANIFEST"
}

_manifest_drop() {
    [[ -f "$MANIFEST" ]] || return 0
    local tmp
    tmp="$(mktemp "${MANIFEST}.XXXXXX")"
    awk -F'\t' -v t="$1" '$1 != t' "$MANIFEST" > "$tmp"
    if [[ -s "$tmp" ]]; then
        mv "$tmp" "$MANIFEST"
    else
        rm -f "$tmp" "$MANIFEST"
        rmdir "$(dirname "$MANIFEST")" 2>/dev/null || true
    fi
}

_manifest_add() { # <tool> <path> <version> <sha>
    mkdir -p "$(dirname "$MANIFEST")"
    _manifest_drop "$1"
    printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >> "$MANIFEST"
}

# The command already on PATH that stands for this tool, if any.
_present_path() {
    local c p
    for c in $(_candidates "$1"); do
        p="$(command -v "$c" 2>/dev/null)" && { echo "$p"; return 0; }
    done
    return 1
}

# plan <tool> -> "install", "upgrade", "ours", "present:<path>" or "unsupported"
_plan() {
    local tool="$1" rec path ver spec p
    spec="$(_spec "$tool")"
    [[ -n "$spec" ]] || { echo unsupported; return 0; }
    read -r _ tag _ _ <<< "$spec"
    rec="$(_manifest_get "$tool")"
    if [[ -n "$rec" ]]; then
        IFS=$'\t' read -r _ path ver _ <<< "$rec"
        if [[ -x "$path" ]]; then
            [[ "$ver" == "${tag#v}" ]] && echo ours || echo upgrade
            return 0
        fi
    fi
    if p="$(_present_path "$tool")"; then echo "present:$p"; else echo install; fi
}

_install_tool() {
    local tool="$1" spec repo tag asset sha url work got bin dest cached
    spec="$(_spec "$tool")"
    read -r repo tag asset sha <<< "$spec"
    url="https://github.com/${repo}/releases/download/${tag}/${asset}"

    # Not /tmp: it is noexec on hardened servers, and the binary is run below.
    work="$(exec_tmpdir)" || { error "$tool: could not create a scratch directory"; return 1; }

    if cached="$(_cached "$asset")"; then
        info "Using ${BOLD}${tool} ${tag#v}${NC} from ${cached}"
        cp "$cached" "$work/$asset" || { error "$tool: cannot read $cached"; rm -rf "$work"; return 1; }
    elif ! command -v curl >/dev/null 2>&1; then
        error "$tool: $asset is not in $CACHE_DIR and curl is not installed"
        rm -rf "$work"; return 1
    else
        info "Downloading ${BOLD}${tool} ${tag#v}${NC}: ${url}"
        if ! curl -fsSL --retry 2 "$url" -o "$work/$asset"; then
            error "$tool: download failed"; rm -rf "$work"; return 1
        fi
    fi
    got="$(_sha "$work/$asset")"
    if [[ "$got" != "$sha" ]]; then
        error "$tool: SHA-256 mismatch — not installing"
        info "expected $sha"
        info "got      $got"
        [[ -n "$cached" ]] && info "from     $cached"
        rm -rf "$work"; return 1
    fi

    mkdir "$work/x" && tar -xzf "$work/$asset" -C "$work/x" || { error "$tool: could not unpack"; rm -rf "$work"; return 1; }
    bin="$(find "$work/x" -type f -name "$tool" | head -n1)"
    [[ -n "$bin" ]] || { error "$tool: no '$tool' binary inside the archive"; rm -rf "$work"; return 1; }
    chmod 755 "$bin"

    # An executable bit says nothing about a binary that cannot start here.
    if ! "$bin" --version >/dev/null 2>&1; then
        error "$tool ${tag#v} cannot run on this system:"
        "$bin" --version 2>&1 | head -n2 | sed 's/^/  /' || true
        rm -rf "$work"; return 1
    fi

    mkdir -p "$DEST_DIR" || { error "$tool: cannot create $DEST_DIR"; rm -rf "$work"; return 1; }
    dest="$DEST_DIR/$tool"
    # Copy beside the target and rename: replacing a binary that is running
    # fails with "Text file busy", a rename does not.
    if ! cp "$bin" "$dest.new.$$" || ! mv -f "$dest.new.$$" "$dest"; then
        error "$tool: cannot write $dest"; rm -f "$dest.new.$$"; rm -rf "$work"; return 1
    fi
    rm -rf "$work"

    _manifest_add "$tool" "$dest" "${tag#v}" "$(_sha "$dest")"
    success "$tool ${tag#v} installed: $dest"
}

do_install() {
    local tool plan to_do="" arch asset from
    arch="$(uname -m)"

    command -v sha256sum >/dev/null 2>&1 || die "sha256sum is required"

    preview_open "Install CLI tools"
    for tool in $TOOLS; do
        plan="$(_plan "$tool")"
        case "$plan" in
            unsupported) preview_line "$tool" "no pinned build for $arch — skipped" ;;
            ours)        preview_line "$tool" "already installed by this installer — unchanged" ;;
            present:*)   preview_line "$tool" "already on PATH (${plan#present:}) — left alone" ;;
            upgrade|install)
                read -r _ tag asset _ <<< "$(_spec "$tool")"
                from=""; _cached "$asset" >/dev/null && from=" (local copy)"
                preview_line "$tool" "$plan ${tag#v} -> $DEST_DIR/$tool$from"
                to_do="$to_do $tool"
                ;;
        esac
    done
    preview_line "archives" "$CACHE_DIR first, then github.com"
    preview_line "privileges" "$(priv_label) — writes only to $DEST_DIR"
    preview_line "deletes" "nothing"
    preview_close

    if [[ -z "$to_do" ]]; then
        success "Nothing to install"
        return 0
    fi

    confirm "Install them?" || { info "Cancelled."; return 0; }

    local failed=""
    for tool in $to_do; do
        _install_tool "$tool" || failed="$failed $tool"
    done

    [[ "$DEST_DIR" == "$HOME"/* ]] && _adopt_dir "$DEST_DIR"

    if [[ -n "$failed" ]]; then
        error "Not installed:${failed}"
        return 1
    fi
    return 0
}

do_status() {
    local tool plan rec path ver missing=0
    for tool in $TOOLS; do
        plan="$(_plan "$tool")"
        case "$plan" in
            ours|upgrade)
                rec="$(_manifest_get "$tool")"
                IFS=$'\t' read -r _ path ver _ <<< "$rec"
                if "$path" --version >/dev/null 2>&1; then
                    [[ "$plan" == ours ]] && success "$tool $ver — installed by this installer ($path)" \
                                          || warn "$tool $ver at $path — a newer version is pinned, run install"
                else
                    error "$tool at $path does not run"; missing=1
                fi
                ;;
            present:*) success "$tool — on PATH, not ours (${plan#present:})" ;;
            *)         warn "$tool — missing"; missing=1 ;;
        esac
    done
    return $missing
}

do_uninstall() {
    local tool rec path ver sha

    if [[ ! -f "$MANIFEST" ]]; then
        info "Nothing recorded by this installer — nothing to remove."
        return 0
    fi

    preview_open "Remove CLI tools installed by this installer"
    for tool in $TOOLS; do
        rec="$(_manifest_get "$tool")"
        [[ -n "$rec" ]] || continue
        IFS=$'\t' read -r _ path ver sha <<< "$rec"
        if [[ ! -e "$path" ]]; then
            preview_line "$tool" "$path is already gone — record dropped"
        elif [[ "$(_sha "$path")" != "$sha" ]]; then
            preview_line "$tool" "$path changed since install — kept, record dropped"
        else
            preview_line "$tool" "remove $path ($ver)"
        fi
    done
    preview_line "keeps" "anything from apt or another installer"
    preview_close

    confirm "Remove them?" || { info "Cancelled."; return 0; }

    for tool in $TOOLS; do
        rec="$(_manifest_get "$tool")"
        [[ -n "$rec" ]] || continue
        IFS=$'\t' read -r _ path ver sha <<< "$rec"
        if [[ -e "$path" && "$(_sha "$path")" == "$sha" ]]; then
            rm -f "$path" && success "Removed $path"
        elif [[ -e "$path" ]]; then
            warn "$path was changed after install — left in place"
        fi
        _manifest_drop "$tool"
    done
    return 0
}

installer_main "$@"
