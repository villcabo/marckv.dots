#!/bin/bash
# Scenarios for the contract every installer shares. Runs INSIDE a container.
#
# Driven by ../tests/run.sh. It exists because lib/common.sh made a promise —
# every script previews, takes -y, takes -h, rejects what it does not know, and
# never hangs waiting for an answer nobody can give — and a promise nothing
# checks is a comment.
#
# It does not test what each installer installs. install-nvim.test.sh does that
# for the one case where the distro decides the outcome. This one tests the
# shape: the same flags, the same exit codes, from all of them.

INSTALLER_DIR=/root/.marckv.dots/installer
PASS=0
FAIL=0
ok()  { printf '  \033[32mok\033[0m   %s\n' "$1"; PASS=$((PASS + 1)); }
bad() { printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ -n "$2" ] && printf '       %s\n' "$2"; FAIL=$((FAIL + 1)); }

# The numbered installers: these own install/status/uninstall.
LIFECYCLE="01-install-bash 02-install-docker-aliases 03-install-tmux 04-install-nvim-lite 07-install-cli-tools 06-install-vim"
# These two are helpers with their own flags — same base contract, no three verbs.
HELPERS="clean-nvim-data install-nvim"
# The one-shot installer. Same --help and unknown-flag contract, but kept out of
# S3 and S4: with no terminal it runs the WHOLE setup — apt, a Neovim download,
# every plugin — which is not a hang but does outlast S3's two minutes. S6 runs
# it end to end instead, with a timeout sized for that.
ONESHOT="install"
ALL="$LIFECYCLE $HELPERS $ONESHOT"

printf '\n=== %s ===\n' "$(. /etc/os-release; echo "$PRETTY_NAME")"

# --- S1: -h is understood by every one of them ------------------------------
printf '\nS1  every installer answers --help\n'
for s in $ALL; do
    out=$("$INSTALLER_DIR/$s.sh" --help 2>&1)
    rc=$?
    if [ $rc -eq 0 ] && [ -n "$out" ]; then
        ok "$s"
    else
        bad "$s" "rc=$rc, $(echo "$out" | head -1)"
    fi
done

# --- S2: an unknown flag is refused, and refused the same way ---------------
#
# rc=1 and not 0: a caller that typos a flag must not be told the install went
# fine. This is the half a hand-written parser gets wrong most often.
printf '\nS2  an unknown flag exits 1\n'
for s in $ALL; do
    "$INSTALLER_DIR/$s.sh" --definitely-not-a-flag >/dev/null 2>&1
    rc=$?
    [ $rc -eq 1 ] && ok "$s" || bad "$s" "rc=$rc (expected 1)"
done

# --- S3: nothing hangs when there is nobody to answer -----------------------
#
# The regression this catches is real and was silent: under `set -e` a `read`
# with no terminal killed install-nvim.sh at the prompt — rc=1, no message,
# after printing the preview. `ssh host ./install-nvim.sh` looked like a crash.
# A hang would be worse, so the timeout is part of the assertion.
printf '\nS3  no installer hangs on a closed stdin\n'
for s in $LIFECYCLE $HELPERS; do
    timeout 120 "$INSTALLER_DIR/$s.sh" </dev/null >/dev/null 2>&1
    rc=$?
    [ $rc -eq 124 ] && bad "$s" "timed out — it is waiting for input" || ok "$s (rc=$rc)"
done

# --- S4: the full lifecycle, for the scripts that claim one -----------------
printf '\nS4  install -> status -> uninstall\n'
for s in $LIFECYCLE; do
    trouble=""
    for phase in install status uninstall; do
        "$INSTALLER_DIR/$s.sh" "$phase" -y >/tmp/lc.$s.$phase.log 2>&1 \
            || trouble="$trouble $phase(rc=$?)"
    done
    # One log at a time: `tail -2 /tmp/lc.$s.*.log` across several files makes
    # tail print headers and then reject the option ("used in invalid context"),
    # so the failure arrived with an empty explanation.
    if [ -z "$trouble" ]; then
        ok "$s"
    else
        first_bad="${trouble%%(*}"; first_bad="${first_bad# }"
        bad "$s" "failed:$trouble — $(tail -1 "/tmp/lc.$s.$first_bad.log" 2>/dev/null)"
    fi
done

# --- S5: -y is the only way to say yes to a delete --------------------------
#
# The asymmetry is deliberate. confirm() assumes yes with no terminal, because
# a symlink it puts down has an uninstall. confirm_destructive() does not,
# because `./clean-nvim-data.sh < /dev/null` has no undo. Exit 2, not 1, so a
# caller can tell "you declined" from "I could not ask".
printf '\nS5  a delete refuses to happen unattended\n'
rm -rf ~/.local/share/nvim && mkdir -p ~/.local/share/nvim/lazy
"$INSTALLER_DIR/clean-nvim-data.sh" </dev/null >/dev/null 2>&1
rc=$?
[ $rc -eq 2 ] && ok "exits 2 with no terminal and no -y" || bad "exits 2" "rc=$rc"
[ -d ~/.local/share/nvim ] && ok "the data is still there" || bad "the data is still there" "it was deleted"
"$INSTALLER_DIR/clean-nvim-data.sh" -y </dev/null >/dev/null 2>&1
[ ! -d ~/.local/share/nvim ] && ok "-y does delete it" || bad "-y does delete it" "still present"

# --- S6: the one-shot installer, end to end ----------------------------------
#
# What it replaces is eight commands and two hand-typed `source` lines, so the
# assertions are the ones a person would make afterwards — in a NEW login
# shell, because "nvim is on PATH" inside the installer's own process proves
# nothing about the next terminal. The run itself has no terminal and no -y:
# that is the closed-stdin contract, and also how it runs over ssh.
printf '\nS6  install.sh runs the whole setup, and undoes it\n'
rm -rf ~/.config/nvim ~/.local/share/nvim ~/.local/state/nvim ~/.cache/nvim ~/.tmux ~/.tmux.conf
"$INSTALLER_DIR/install.sh" uninstall -y </dev/null >/dev/null 2>&1 || true
# The PATH a real server starts with. These images bake /opt/nvim/bin into
# ENV PATH (the root Dockerfile preinstalls Neovim there), which hid the bug
# this run exists to catch: a Neovim just installed into /opt is NOT on the
# PATH of the process that installed it. Measured: with the image's PATH the
# check below passed even with the fix removed.
timeout 1500 env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    "$INSTALLER_DIR/install.sh" </dev/null >/tmp/os.install.log 2>&1
rc=$?
if [ $rc -eq 0 ]; then ok "install, unattended (rc=0)"
else bad "install, unattended" "rc=$rc — $(grep -E 'ERROR|Stopped' /tmp/os.install.log | head -2 | tr '\n' ' ')"; fi

grep -Fq '.marckv.dots/bash/.bashrc' ~/.bashrc \
    && ok "bash: ~/.bashrc loads the repo config" || bad "bash: ~/.bashrc loads the repo config"
grep -Fq 'docker-aliases/init.sh' ~/.bash_aliases 2>/dev/null \
    && ok "docker: ~/.bash_aliases loads the aliases" || bad "docker: ~/.bash_aliases loads the aliases"
[ -L ~/.tmux.conf ] && ok "tmux: ~/.tmux.conf is linked" || bad "tmux: ~/.tmux.conf is linked"
[ -L ~/.config/nvim ] && ok "nvim: ~/.config/nvim is linked" || bad "nvim: ~/.config/nvim is linked"

# A new login shell, which reads /etc/profile.d — what the next terminal sees.
v=$(bash -lc 'nvim --version 2>/dev/null | head -1')
[ -n "$v" ] && ok "nvim: a new login shell runs it ($v)" || bad "nvim: a new login shell runs it" "nvim not on PATH"
# And the bash config actually loads there: a function only bash/ defines.
bash -ic 'declare -F mkcd >/dev/null' </dev/null >/dev/null 2>&1 \
    && ok "bash: a new interactive shell has the repo's functions" \
    || bad "bash: a new interactive shell has the repo's functions"
n=$(ls ~/.local/share/nvim/lazy 2>/dev/null | wc -l)
[ "$n" -gt 0 ] && ok "nvim: plugins synced ($n in lazy/)" || bad "nvim: plugins synced" "lazy/ is empty"
grep -q 'Neovim is not installed' /tmp/os.install.log \
    && bad "nvim: the config step found the Neovim just installed" "the PATH bug is back" \
    || ok "nvim: the config step found the Neovim just installed"

v=$(bash -lc 'eza --version 2>/dev/null | sed -n 2p')
[ -n "$v" ] && ok "tools: a new login shell runs eza ($v)" || bad "tools: a new login shell runs eza" "eza not on PATH"

"$INSTALLER_DIR/install.sh" status >/tmp/os.status.log 2>&1 \
    && ok "status (rc=0)" || bad "status" "rc=$? — $(tail -1 /tmp/os.status.log)"

"$INSTALLER_DIR/install.sh" uninstall </dev/null >/dev/null 2>&1
rc=$?
[ $rc -eq 2 ] && ok "uninstall refuses a pipe (rc=2)" || bad "uninstall refuses a pipe" "rc=$rc (expected 2)"
[ -L ~/.config/nvim ] && [ -d ~/.local/share/nvim/lazy ] \
    && ok "...and nothing was removed" || bad "...and nothing was removed" "it deleted anyway"

"$INSTALLER_DIR/install.sh" uninstall -y </dev/null >/tmp/os.uninstall.log 2>&1 \
    && ok "uninstall -y (rc=0)" || bad "uninstall -y" "rc=$? — $(tail -1 /tmp/os.uninstall.log)"
grep -Fq '.marckv.dots/bash/.bashrc' ~/.bashrc && bad "uninstall removed the bash line" || ok "uninstall removed the bash line"
[ ! -e ~/.config/nvim ] && [ ! -e ~/.tmux.conf ] \
    && ok "uninstall removed the nvim and tmux links" || bad "uninstall removed the nvim and tmux links"
bash -lc 'command -v eza' >/dev/null 2>&1 \
    && bad "uninstall removed the CLI tools it installed" "eza is still on PATH" || ok "uninstall removed the CLI tools it installed"
bash -lc 'nvim --version' >/dev/null 2>&1 \
    && ok "uninstall kept the Neovim binary" || bad "uninstall kept the Neovim binary"

# --- S7: 07-install-cli-tools.sh, as root ---------------------------------------
#
# The distro images ship ripgrep and fd-find from apt, which is exactly the
# "already on PATH" case the installer must leave alone, so it is tested first
# and then the apt packages are removed to test the real install. They are put
# back at the end: other scenarios, and the nvim deps step, expect them.
CT="$INSTALLER_DIR/07-install-cli-tools.sh"
MAN=/root/.local/share/marckv.dots/cli-tools.tsv
printf '\nS7  07-install-cli-tools.sh as root\n'
"$CT" uninstall -y </dev/null >/dev/null 2>&1

apt_rg=$(command -v rg); apt_fd=$(command -v fdfind || command -v fd)
if [ -n "$apt_rg" ] && [ -n "$apt_fd" ]; then
    "$CT" install -y </dev/null >/tmp/ct.1.log 2>&1 && ok "install with apt rg and fd present (rc=0)" || bad "install with apt rg and fd present" "$(tail -1 /tmp/ct.1.log)"
    grep -q 'rg .*left alone' /tmp/ct.1.log && grep -q 'fd .*left alone' /tmp/ct.1.log \
        && ok "rg and fd on PATH are reported present, not reinstalled" || bad "rg and fd on PATH are reported present" "$(grep -E "rg|fd" /tmp/ct.1.log | head -2)"
    [ "$(cut -f1 "$MAN" 2>/dev/null | sort | tr '\n' ' ')" = "bat eza sd " ] \
        && ok "manifest holds only bat, eza and sd" || bad "manifest holds only bat, eza and sd" "$(cut -f1 "$MAN" 2>/dev/null | tr '\n' ' ')"
    "$CT" uninstall -y </dev/null >/tmp/ct.2.log 2>&1 && ok "uninstall (rc=0)" || bad "uninstall" "$(tail -1 /tmp/ct.2.log)"
    [ ! -e /usr/local/bin/eza ] && [ ! -e /usr/local/bin/sd ] && [ ! -e /usr/local/bin/bat ] \
        && ok "uninstall removed eza, sd and bat" || bad "uninstall removed eza, sd and bat"
    [ -x "$apt_rg" ] && [ -x "$apt_fd" ] && ok "uninstall left the apt rg and fd alone" || bad "uninstall left the apt rg and fd alone"
    [ ! -e "$MAN" ] && ok "manifest is gone" || bad "manifest is gone"
else
    bad "apt rg and fd present for the PATH-detection check" "rg=$apt_rg fd=$apt_fd"
fi

apt-get remove -y -qq ripgrep fd-find >/dev/null 2>&1
if command -v rg >/dev/null 2>&1 || command -v fdfind >/dev/null 2>&1; then
    bad "apt rg and fd removed for the real install" "still on PATH"
fi
"$CT" install -y </dev/null >/tmp/ct.3.log 2>&1 && ok "install all five (rc=0)" || bad "install all five" "$(grep -E 'ERROR' /tmp/ct.3.log | head -2 | tr '\n' ' ')"
for t in eza sd bat rg fd; do
    /usr/local/bin/$t --version >/dev/null 2>&1 && ok "$t runs from /usr/local/bin" || bad "$t runs from /usr/local/bin"
done
[ "$(wc -l < "$MAN")" -eq 5 ] && ok "manifest has five records" || bad "manifest has five records" "$(wc -l < "$MAN")"
before=$(sha256sum /usr/local/bin/eza | cut -d' ' -f1)
"$CT" install -y </dev/null >/tmp/ct.4.log 2>&1 && grep -q 'Nothing to install' /tmp/ct.4.log \
    && ok "second install changes nothing" || bad "second install changes nothing" "$(tail -2 /tmp/ct.4.log | tr '\n' ' ')"
[ "$(sha256sum /usr/local/bin/eza | cut -d' ' -f1)" = "$before" ] && ok "...and leaves the binary as it was" || bad "...and leaves the binary as it was"
"$CT" status </dev/null >/tmp/ct.5.log 2>&1 && ok "status (rc=0)" || bad "status" "$(tail -1 /tmp/ct.5.log)"

# A binary changed after install is not ours any more: uninstall keeps it.
echo tampered >> /usr/local/bin/sd
"$CT" uninstall -y </dev/null >/tmp/ct.6.log 2>&1 && ok "uninstall with a modified binary (rc=0)" || bad "uninstall with a modified binary" "$(tail -1 /tmp/ct.6.log)"
[ -e /usr/local/bin/sd ] && ok "the modified sd was kept" || bad "the modified sd was kept"
[ ! -e /usr/local/bin/eza ] && [ ! -e /usr/local/bin/bat ] && [ ! -e /usr/local/bin/rg ] && [ ! -e /usr/local/bin/fd ] \
    && ok "the untouched ones were removed" || bad "the untouched ones were removed"
rm -f /usr/local/bin/sd
"$CT" status </dev/null >/dev/null 2>&1 && bad "status fails when tools are missing" "rc=0" || ok "status fails when tools are missing"

# --- S8: a checksum that does not match aborts that tool only ----------------
printf '\nS8  a wrong SHA-256 installs nothing for that tool\n'
rm -rf /tmp/ct-bad && mkdir -p /tmp/ct-bad && cp -a "$INSTALLER_DIR/." /tmp/ct-bad/
sed -i -E '/^sd +x86_64/ s/[0-9a-f]{64}$/0000000000000000000000000000000000000000000000000000000000000000/; /^sd +aarch64/ s/[0-9a-f]{64}$/0000000000000000000000000000000000000000000000000000000000000000/' /tmp/ct-bad/07-install-cli-tools.sh
/tmp/ct-bad/07-install-cli-tools.sh install -y </dev/null >/tmp/ct.7.log 2>&1
rc=$?
[ $rc -eq 1 ] && ok "exits 1" || bad "exits 1" "rc=$rc"
grep -q 'SHA-256 mismatch' /tmp/ct.7.log && ok "says it was a mismatch" || bad "says it was a mismatch"
[ ! -e /usr/local/bin/sd ] && ok "sd was not installed" || bad "sd was not installed"
[ -x /usr/local/bin/eza ] && [ -x /usr/local/bin/rg ] && ok "the other tools were" || bad "the other tools were"
/tmp/ct-bad/07-install-cli-tools.sh uninstall -y </dev/null >/dev/null 2>&1
rm -rf /tmp/ct-bad

# --- S9: a normal user with no sudo ------------------------------------------
printf '\nS9  07-install-cli-tools.sh as a user with no sudo\n'
NU=plain
pkill -9 -u "$NU" 2>/dev/null; userdel -r "$NU" >/dev/null 2>&1
useradd -m -s /bin/bash "$NU"
cp -a /root/.marckv.dots "/home/$NU/.marckv.dots" && chown -R "$NU:$NU" "/home/$NU/.marckv.dots"
UCT="/home/$NU/.marckv.dots/installer/07-install-cli-tools.sh"
su - "$NU" -c "$UCT install -y </dev/null" >/tmp/ct.8.log 2>&1 && ok "install (rc=0)" || bad "install" "$(grep -E 'ERROR' /tmp/ct.8.log | head -2 | tr '\n' ' ')"
for t in eza sd bat rg fd; do
    [ -x "/home/$NU/.local/bin/$t" ] && [ "$(stat -c %U "/home/$NU/.local/bin/$t")" = "$NU" ] \
        && ok "$t is in ~/.local/bin, owned by the user" || bad "$t is in ~/.local/bin, owned by the user"
done
[ -s "/home/$NU/.local/share/marckv.dots/cli-tools.tsv" ] && ok "manifest is under the user's home" || bad "manifest is under the user's home"
su - "$NU" -c 'command -v eza' >/dev/null 2>&1 && ok "a new login shell finds eza" || bad "a new login shell finds eza"
[ ! -e /usr/local/bin/eza ] && ok "nothing was written outside the home" || bad "nothing was written outside the home"
su - "$NU" -c "$UCT status </dev/null" >/dev/null 2>&1 && ok "status (rc=0)" || bad "status"
su - "$NU" -c "$UCT uninstall -y </dev/null" >/tmp/ct.9.log 2>&1 && ok "uninstall (rc=0)" || bad "uninstall" "$(tail -1 /tmp/ct.9.log)"
[ ! -e "/home/$NU/.local/bin/eza" ] && [ ! -e "/home/$NU/.local/share/marckv.dots/cli-tools.tsv" ] \
    && ok "binaries and manifest are gone" || bad "binaries and manifest are gone"
su - "$NU" -c "$UCT install -y </dev/null" >/dev/null 2>&1 && ok "install again after uninstall (rc=0)" || bad "install again after uninstall"
pkill -9 -u "$NU" 2>/dev/null; userdel -r "$NU" >/dev/null 2>&1

# --- S10: no internet — the archives come from a local directory -------------
#
# curl is shadowed by one that fails and logs every call, so "nothing was
# downloaded" is measured, not inferred. The archives are fetched beforehand
# with the real curl, the way a laptop with internet would.
printf '\nS10 07-install-cli-tools.sh with no internet, from local archives\n'
PACKDIR=/tmp/ct-pack
rm -rf "$PACKDIR" /tmp/nocurl /root/.cache/marckv.dots && mkdir -p "$PACKDIR" /tmp/nocurl
awk -v a="$(uname -m)" '$2 == a && NF == 6 { print $3, $4, $5 }' "$CT" | while read -r repo tag asset; do
    curl -fsSL "https://github.com/$repo/releases/download/$tag/$asset" -o "$PACKDIR/$asset"
done
[ "$(ls "$PACKDIR" | wc -l)" -eq 5 ] && ok "five archives fetched for the pack" || bad "five archives fetched for the pack" "$(ls "$PACKDIR")"
cat > /tmp/nocurl/curl <<'SHIM'
#!/bin/sh
echo "$*" >> /tmp/curl.calls
exit 7
SHIM
chmod +x /tmp/nocurl/curl
rm -f /tmp/curl.calls

mkdir -p /root/.cache/marckv.dots/cli-tools && cp "$PACKDIR"/* /root/.cache/marckv.dots/cli-tools/
PATH="/tmp/nocurl:$PATH" "$CT" install -y </dev/null >/tmp/ct.10.log 2>&1 && ok "install from the default cache (rc=0)" || bad "install from the default cache" "$(grep -E 'ERROR' /tmp/ct.10.log | head -2 | tr '\n' ' ')"
grep -q 'local copy' /tmp/ct.10.log && ok "the preview says the archives are local" || bad "the preview says the archives are local"
n=0; for t in eza sd bat rg fd; do /usr/local/bin/$t --version >/dev/null 2>&1 && n=$((n + 1)); done
[ $n -eq 5 ] && ok "all five run from /usr/local/bin" || bad "all five run from /usr/local/bin" "$n of 5"
[ ! -s /tmp/curl.calls ] && ok "curl was never called" || bad "curl was never called" "$(head -2 /tmp/curl.calls)"
"$CT" uninstall -y </dev/null >/dev/null 2>&1
rm -rf /root/.cache/marckv.dots

PATH="/tmp/nocurl:$PATH" "$CT" install -y --from="$PACKDIR" </dev/null >/tmp/ct.11.log 2>&1 && ok "install --from=<dir> (rc=0)" || bad "install --from=<dir>" "$(grep -E 'ERROR' /tmp/ct.11.log | head -2 | tr '\n' ' ')"
[ ! -s /tmp/curl.calls ] && [ "$(wc -l < "$MAN")" -eq 5 ] && ok "...five installed, nothing downloaded" || bad "...five installed, nothing downloaded"
"$CT" uninstall -y </dev/null >/dev/null 2>&1

# A local archive is checked like a download: a tampered one is refused.
printf 'x' >> "$PACKDIR"/sd-*.tar.gz
PATH="/tmp/nocurl:$PATH" "$CT" install -y --from="$PACKDIR" </dev/null >/tmp/ct.12.log 2>&1
rc=$?
[ $rc -eq 1 ] && grep -q 'SHA-256 mismatch' /tmp/ct.12.log && ok "a tampered local archive is refused (rc=1)" || bad "a tampered local archive is refused" "rc=$rc"
[ ! -e /usr/local/bin/sd ] && [ -x /usr/local/bin/eza ] && ok "...only that tool is skipped" || bad "...only that tool is skipped"
"$CT" uninstall -y </dev/null >/dev/null 2>&1

# Nothing local and no way to download: it says so instead of hanging.
PATH="/tmp/nocurl:$PATH" "$CT" install -y --from=/nonexistent </dev/null >/tmp/ct.13.log 2>&1
rc=$?
[ $rc -eq 1 ] && grep -q 'download failed' /tmp/ct.13.log && ok "no archives and no network: fails and says why" || bad "no archives and no network" "rc=$rc"
"$CT" uninstall -y </dev/null >/dev/null 2>&1
rm -rf "$PACKDIR" /tmp/nocurl /tmp/curl.calls

# The image has them from apt; leave it as it was found.
apt-get install -y -qq ripgrep fd-find >/dev/null 2>&1 || true

printf '\n---- %s: %d ok, %d failed ----\n' "$(. /etc/os-release; echo "$VERSION_ID")" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
