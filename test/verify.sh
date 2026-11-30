#!/bin/sh
# Applies the source in /src the way the chezmoi role does on a fresh box, without
# a TTY, then checks the result. Runs as the code user in the test/Dockerfile image.
set -eu

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

step() {
    printf '\n==> %s\n' "$*"
}

step "chezmoi init --apply"
# A copy instead of a clone, so uncommitted changes are tested too.
mkdir -p "$HOME/.local/share"
cp -R /src "$HOME/.local/share/chezmoi"
chezmoi init --apply </dev/null

step "the managed tools are on the PATH, interactive or not"
for tool in gh rg fd jq claude codex; do
    zsh -c "command -v $tool" >/dev/null || fail "$tool not found by a non-interactive zsh"
    zsh -ic "command -v $tool" >/dev/null || fail "$tool not found by an interactive zsh"
done
zsh -c 'gh --version' | head -n 1
zsh -c 'claude --version'
zsh -c 'codex --version'

step "mise ls shows exactly the managed tools"
expected="claude codex fd gh jq ripgrep"
actual=$(cd "$HOME" && mise ls --json | zsh -c 'jq -r "keys | join(\" \")"')
echo "$actual"
[ "$actual" = "$expected" ] || fail "mise ls: expected '$expected', got '$actual'"

step "a second apply changes nothing"
[ -z "$(chezmoi diff)" ] || fail "chezmoi diff is not empty after the first apply"

step "local git and mise settings leave the managed files alone"
git config --global user.name "Test User"
git config --global user.email "test@example.com"
grep -q 'Test User' "$HOME/.gitconfig" || fail "git config --global did not write ~/.gitconfig"
[ "$(git config user.name)" = "Test User" ] || fail "git does not read ~/.gitconfig"
[ "$(git config pull.rebase)" = "true" ] || fail "git does not read ~/.config/git/config"
(cd "$HOME" && mise use --global yq@latest) || fail "mise use --global yq"
grep -q '^yq' "$HOME/.config/mise/config.toml" || fail "mise use --global did not write ~/.config/mise/config.toml"
actual=$(cd "$HOME" && mise ls --json | zsh -c 'jq -r "keys | join(\" \")"')
[ "$actual" = "claude codex fd gh jq ripgrep yq" ] || fail "mise ls after opting into yq: got '$actual'"
chezmoi verify || fail "chezmoi verify after the local settings"

step "chezmoi update without a TTY still applies"
chezmoi apply --no-tty </dev/null || fail "chezmoi apply --no-tty"

printf '\nOK\n'
