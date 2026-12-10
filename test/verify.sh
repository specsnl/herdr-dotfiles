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

step "without box data: no identity, and Claude gets only the shared default"
gitcfg() {
    git config --file "$HOME/.config/git/config" "$@"
}
settings() {
    zsh -c 'jq -r "$1" ~/.claude/settings.json' zsh "$1"
}
[ -z "$(gitcfg user.email || true)" ] || fail "the managed git config has a user.email without box data"
[ -z "$(gitcfg commit.gpgSign || true)" ] || fail "the managed git config signs commits without box data"
gitcfg --get-all credential.https://github.com.helper | grep -q 'gh auth git-credential' \
    || fail "the managed git config has no gh credential helper"
[ "$(settings tojson)" = '{"tui":"fullscreen"}' ] || fail "settings.json without box data: got '$(settings tojson)'"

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

step "with box data from provisioning: identity, signing and Claude defaults"
# A throwaway signing key without a passphrase, like the box's herdr subkey.
gpg --batch --pinentry-mode loopback --passphrase '' \
    --quick-gen-key 'Herdr Tester <herdr@example.com>' ed25519 sign never 2>/dev/null
keyid=$(gpg --list-secret-keys --with-colons | awk -F: '$1 == "sec" { print $5; exit }')
# What the chezmoi role writes before chezmoi init.
cat >"$HOME/.config/chezmoi/chezmoi.toml" <<EOF
[data]
    name = "Herdr Tester"
    email = "herdr@example.com"
    gpgSigningKey = "${keyid}!"
    claudeModel = "opus[1m]"
    claudeSkipPrompts = true
EOF
chezmoi init --apply </dev/null
grep -q 'claudeSkipPrompts = true' "$HOME/.config/chezmoi/chezmoi.toml" \
    || fail "chezmoi init without a TTY dropped the box data"
[ "$(gitcfg user.name)" = "Herdr Tester" ] || fail "user.name: got '$(gitcfg user.name)'"
[ "$(gitcfg user.email)" = "herdr@example.com" ] || fail "user.email: got '$(gitcfg user.email)'"
[ "$(gitcfg user.signingkey)" = "${keyid}!" ] || fail "user.signingkey: got '$(gitcfg user.signingkey)'"
[ "$(gitcfg commit.gpgSign)" = "true" ] || fail "commit.gpgSign is not set"
[ "$(settings .tui)" = "fullscreen" ] || fail "settings.json tui: got '$(settings .tui)'"
[ "$(settings .model)" = "opus[1m]" ] || fail "settings.json model: got '$(settings .model)'"
[ "$(settings .permissions.defaultMode)" = "bypassPermissions" ] \
    || fail "settings.json permissions.defaultMode: got '$(settings .permissions.defaultMode)'"
[ "$(settings .skipDangerousModePermissionPrompt)" = "true" ] \
    || fail "settings.json skipDangerousModePermissionPrompt is not true"

step "a commit is signed with the box's subkey"
repo=$(mktemp -d)
git -C "$repo" init --quiet
git -C "$repo" commit --quiet --allow-empty --message test || fail "signed commit"
git -C "$repo" verify-commit HEAD 2>/dev/null || fail "the commit has no good signature"
rm -rf "$repo"

step "Claude's own changes to settings.json survive an apply"
zsh -c 'jq ".model = \"sonnet\" | .theme = \"dark\"" ~/.claude/settings.json' >"$HOME/.claude/settings.json.new"
mv "$HOME/.claude/settings.json.new" "$HOME/.claude/settings.json"
chezmoi apply --no-tty </dev/null || fail "chezmoi apply after Claude's changes"
[ "$(settings .model)" = "sonnet" ] || fail "chezmoi apply reset the model to '$(settings .model)'"
[ "$(settings .theme)" = "dark" ] || fail "chezmoi apply dropped the theme"
[ -z "$(chezmoi diff)" ] || fail "chezmoi diff is not empty after Claude's changes"
chezmoi verify || fail "chezmoi verify after Claude's changes"

step "the box's credentials reach every zsh and git"
mkdir -p "$HOME/.config/herdr-box"
printf 'GH_TOKEN=test-token\nCLAUDE_CODE_OAUTH_TOKEN=test-claude-token\n' >"$HOME/.config/herdr-box/env"
chmod 0600 "$HOME/.config/herdr-box/env"
[ "$(zsh -c 'printenv GH_TOKEN')" = "test-token" ] || fail "a non-interactive zsh does not export GH_TOKEN"
[ "$(zsh -ic 'printenv CLAUDE_CODE_OAUTH_TOKEN')" = "test-claude-token" ] \
    || fail "an interactive zsh does not export CLAUDE_CODE_OAUTH_TOKEN"
password=$(printf 'protocol=https\nhost=github.com\n\n' | zsh -c 'git credential fill' | sed -n 's/^password=//p')
[ "$password" = "test-token" ] || fail "git does not get GH_TOKEN from gh's credential helper"

printf '\nOK\n'
