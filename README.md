# herdr-dotfiles

The [chezmoi](https://chezmoi.io) source for the `code` user on the herdr machines, remote dev VMs that run
[Herdr](https://herdr.dev) and coding agents. It is separate from the laptops' dotfiles. The host stays
thin: project toolchains come from containers (`task` / `task ssh`), and the user's tools and any host
runtimes come from here, through [mise](https://mise.jdx.dev).

This repository is public: never commit secrets, hostnames or anything else about the machines or their
users.

## What a box gets

| File                                        | Contents                                                                           |
|---------------------------------------------|------------------------------------------------------------------------------------|
| `~/.zshenv`, `~/.zshrc`                     | History, completion, a `user@host` prompt, mise, four pinned zsh plugins           |
| `~/.config/git/config`, `ignore`            | Shared git defaults, gh as credential helper, the owner's identity and signing key |
| `~/.claude/settings.json`                   | Missing defaults only: `tui: fullscreen`, and the owner's model and bypass mode    |
| `~/.config/tmux/tmux.conf`                  | tmux with prefix `ctrl+a`, so `ctrl+b` stays herdr's                               |
| `~/.config/herdr/config.toml`               | Created once with `[update] version_check = false`, then left to herdr             |
| `~/.config/mise/conf.d/herdr-dotfiles.toml` | The tools: `gh`, `ripgrep`, `fd`, `jq` and the coding agents `claude` and `codex`  |
| `~/.gitconfig`                              | Created once, empty, for this box's own git settings                               |

`run_onchange_after_10-mise-install.sh` runs `mise install` on the first apply and whenever the tool list
changes, then `mise prune`. The agents are mise's native binaries, so the host needs no Node. The zsh
plugins are pinned archives in `.chezmoiexternal.toml`.

The host already has zsh, git, tmux, Task, Docker, herdr, hc and the bare mise binary
(`/usr/local/bin/mise`); see the `dev_user` and `herdr` roles of `specsnl.specsops`. hc runs on its defaults,
so there is no `~/.config/herdr-core/config.toml` here.

## How a herdr machine uses it

The `specsnl.specsops.chezmoi` role applies this repository when `chezmoi_repo` is set, which the herdr
playbook does:

```yaml
- role: specsnl.specsops.chezmoi
  vars:
    chezmoi_repo: https://github.com/specsnl/herdr-dotfiles.git
```

1. On the first run, the role runs `chezmoi init --apply <chezmoi_repo>` as `code`. That clones this
   repository into `~/.local/share/chezmoi`, writes the dotfiles and installs the mise tools.
2. After that, the `chezmoi-update.timer` user timer runs `chezmoi update --no-tty` every hour, so a merge
   to `main` reaches every box within the hour.

Both run without a TTY, so the source must apply without prompts. The box clones over https, so it needs
no credentials.

Whatever lands on `main` runs as `code` on every box within the hour, `run_onchange_` scripts included.
`main` only takes changes through a pull request with green CI.

Without `chezmoi_repo` the box still works; it just has no tools from mise and a bare zsh.

## The box owner's values and credentials

A herdr box belongs to one person. Their values reach it in two ways, and neither is in this repository.

**Box data** (not secret) is the `[data]` table of `~/.config/chezmoi/chezmoi.toml`. Provisioning writes
it before the first `chezmoi init` (the `chezmoi` role's `chezmoi_data`). Without a TTY, `chezmoi init`
keeps it as it is. With a TTY, `chezmoi init` asks for the keys that are still missing.

| Key                 | Example             | Used for                                                                  |
|---------------------|---------------------|---------------------------------------------------------------------------|
| `name`, `email`     | `Jane Doe`          | `[user]` in `~/.config/git/config`                                        |
| `gpgSigningKey`     | `0123456789ABCDEF!` | `user.signingkey`, with `commit.gpgSign` and `tag.gpgSign` turned on      |
| `claudeModel`       | `opus[1m]`          | `model` in `~/.claude/settings.json`                                      |
| `claudeSkipPrompts` | `true`              | `permissions.defaultMode: bypassPermissions` and no bypass warning dialog |

`gpgSigningKey` is the public ID of a signing subkey; the trailing `!` makes gpg use exactly that subkey.
The private subkey is imported into `~/.gnupg` by provisioning, without a passphrase, so agents can sign
while nobody is connected.

**Credentials** go into `~/.config/herdr-box/env`, `KEY=value` lines with mode 0600, written by
provisioning and not managed by chezmoi. `~/.zshenv` exports them to every zsh, interactive or not:

- `CLAUDE_CODE_OAUTH_TOKEN`: a `claude setup-token` token for the owner's Claude subscription.
- `GH_TOKEN`: a GitHub token for gh, and through gh's credential helper for git over https.

`~/.claude/settings.json` is shared with Claude, which writes to it through `/model`, `/config` and the
bypass dialog. chezmoi only adds a default whose key is missing, so a value set on the box always wins.

## On a box

| What                                   | Command                                            |
|----------------------------------------|----------------------------------------------------|
| Set or fill in the box data            | `chezmoi init`, then `chezmoi apply`               |
| Override your git identity             | `git config --global user.name …` / `user.email …` |
| Log in without provisioned credentials | `gh auth login`; `claude`, then `/login`           |
| Opt into a host runtime, for an editor | `mise use -g go@latest`                            |
| Drop it again                          | `mise unuse -g go`                                 |
| See what is installed                  | `mise ls`                                          |
| Update the tools and agents            | `mise upgrade`                                     |
| Pull and apply now instead of hourly   | `chezmoi update`                                   |
| See what an apply would change         | `chezmoi diff`                                     |
| Add shell settings for this box only   | `~/.zshrc.local`                                   |

**Don't edit a managed file on the box.** The hourly `chezmoi update` then fails instead of overwriting your
edit (`journalctl --user -u chezmoi-update`). `chezmoi diff` shows the difference; `chezmoi apply` puts the
managed version back. For changes for every box, open a PR here.

Each file that tools write to themselves is split into a managed part and one of your own:

- **git:** the shared defaults and the box data are in `~/.config/git/config`. `git config --global` and
  `gh auth setup-git` write to `~/.gitconfig`, which git reads afterwards, so your settings win.
- **Claude:** `~/.claude/settings.json` gets a default only for a missing key, so `/model`, `/config` and
  your own edits stay.
- **mise:** the managed tools are in `~/.config/mise/conf.d/herdr-dotfiles.toml`. `mise use -g` writes a
  new tool to `~/.config/mise/config.toml`. A tool that is already managed is the exception: `mise use -g`
  rewrites the managed file. To pin a managed tool to another version, add it to
  `~/.config/mise/config.toml` by hand instead.
- **herdr and zsh:** herdr writes its settings into `~/.config/herdr/config.toml`, which chezmoi only
  creates. Shell additions for one box go into `~/.zshrc.local`.

Host runtimes (`go`, `php`, `node`, …) are opt-in, for editors and LSPs only; a project's own toolchain
comes from its containers. mise builds `php` from source, which needs build dependencies the host doesn't
have.

## Changing this repository

| What                            | Command                                      |
|---------------------------------|----------------------------------------------|
| Test a fresh box with this tree | `task test`                                  |
| Shellcheck the scripts          | `task lint`                                  |
| Scan for secrets                | `task secrets:files`, `task secrets:history` |
| All checks                      | `task checkall`                              |

All tasks need only Docker. `task test` builds `test/Dockerfile`, an Ubuntu 26.04 image with the
`dev_user` role's packages, user and mise binary and the `chezmoi` role's chezmoi. It then runs
`test/verify.sh`, which applies the working tree with `chezmoi init --apply` and no TTY and checks:

- the tools are on the PATH;
- `mise ls` shows exactly the managed tools, until `mise use -g` opts into another;
- a second apply changes nothing;
- local git and mise settings leave the managed files alone;
- with box data: the git identity and signing (a real signed commit), the Claude defaults, Claude's own
  changes surviving an apply, and the credentials in `~/.config/herdr-box/env` reaching zsh and git.

Set `GITHUB_TOKEN` (e.g. `GITHUB_TOKEN=$(gh auth token) task test`) to avoid GitHub's API rate limit
during mise's downloads. CI runs the same tasks.

Keep the mise and chezmoi versions in `test/Dockerfile` in step with the roles' defaults. Bump a zsh
plugin's tag in `.chezmoiexternal.toml`.
