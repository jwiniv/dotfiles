# dotfiles

My personal development environment setup for macOS, managed with Nix via nix-darwin.
One repo, one command, and a fresh Mac ends up configured the same way every time.

This README covers the architecture and the reasoning behind it. For step-by-step commands -
setup, updating a machine, customising, troubleshooting - see [HOW-TO.md](HOW-TO.md).

What this repo accepts and resists: [VISION.md](VISION.md).

## Contributing / Using This Repo

These are my personal dotfiles, shared publicly so people can read them, learn from them, and fork them freely.
Feature requests and pull requests are not accepted here, and PRs are auto-closed.
If you find a bug, please open a GitHub Issue using the bug report template.

## What you get

Running the switch builds two parts. The first is the shared shell, `modules/shell.nix`, which
another Mac can import too - see "Sharing the shell with another Mac" below:

- Nix user packages (ripgrep, fd, fzf, jq, lazygit, Neovim, Node, Python)
- Agent CLIs from npm (`gh-axi`, `chrome-devtools-axi`, `lavish-axi`, `tasks-axi`, `quota-axi`, `gnhf`, `backpass`, `acpx`), pinned and installed into `~/.npm-global`
- Shell (zsh, aliases, and a one-line powerline starship prompt in the terminal theme's colors, with command arguments highlighted in cyan)
- Editor (Neovim config with the rose-pine moon theme)
- Git config without an identity: the include of the untracked `~/.gitconfig.local`, the global ignores, and gh's credential helper
- Agent configs (Claude, Codex, opencode all share one AGENTS.md, and each gets the axi `SessionStart` hooks; Claude and Codex also get the Rex one)

The second is what only this MacBook has, from `home.nix` and `configuration-darwin.nix`:

- The Hack Nerd Font, and `mas` for the App Store app below
- Terminal (Ghostty config with the built-in Ghostty Default Style Dark theme and Ghostty's default font)
- SSH client config (the 1Password SSH agent, the Tailscale SSH hosts by MagicDNS name, and a per-machine key for GitHub and `win-pc`, with private hosts kept in an untracked `~/.ssh/config.local`; agent forwarding is off)
- Git commit signing through 1Password with the per-machine key, only in the repos you list
- macOS system settings (dark mode, key repeat, dock, Finder, trackpad, and no automatic macOS upgrades)
- The application firewall, on in stealth mode, with signed software allowed to accept connections
- Homebrew apps (casks and CLI tools), including:
  - Rex, Superlogical's terminal app with persistent sessions (cask `rex-app`)
  - Halloy, an open-source GUI IRC client (cask `halloy`)
  - Hyperkey, which makes Caps Lock Hyper (Command-Control-Option-Shift) when held and Escape when tapped (cask `hyperkey`; settings and a login agent declared in `configuration-darwin.nix`, permissions granted by hand: see [HOW-TO.md, "Set Up Hyperkey"](HOW-TO.md#set-up-hyperkey))
- BetterSnapTool, the paid window-snapping app sold only in the Mac App Store (Homebrew has no cask for it). It is installed by `lib/mas-apps.sh` with `mas` after a successful switch, not through nix-darwin's `homebrew.masApps`: there a failing App Store install aborts the whole switch before Home Manager links any config. A failure here only prints a next step. The switch also sets its keyboard shortcuts and launch at login (`configuration-darwin.nix`); see [HOW-TO.md, "Set Up BetterSnapTool"](HOW-TO.md#set-up-bettersnaptool)
- The Dock app and folder lists (`dock.persistent-apps` and `dock.persistent-others` in `configuration-darwin.nix`): the switch replaces the whole Dock with them, so a hand-made Dock change is reset on the next rebuild - add or remove apps and folders in those lists instead. On the first rebuild that installs a new Dock app (and on a fresh bootstrap), its Dock tile may show a question mark until the next `./rebuild.sh`

## Prerequisites

- macOS. This repo is macOS-only; it has no Linux or WSL configuration.
- Apple Silicon Mac. Intel Macs are not supported: the Determinate Nix installer that `bootstrap.sh` uses no longer supports them.
- Network access on the first switch, and on any switch that changes a pinned npm CLI version or has to reinstall a pinned npm CLI whose command is missing. See "Agent toolchain" below.
- `no-mistakes` is the one tool this repo does not install for you. It is a one-time manual step, documented under "Agent toolchain".

## Fresh-machine setup

On a brand new machine you clone this repo and run `./bootstrap.sh`. Review "Make it yours"
below before you run it: `bootstrap.sh` applies the config to your machine, and the Homebrew
cleanup warning there means the first switch removes any Homebrew package this repo does not list.

`bootstrap.sh` is the one-time setup. It installs Determinate Nix,
checks the `user` line in `flake.nix` against your actual username, prompts for
the machine name to write to `hostName` and for a git name and email - which go to
`~/.gitconfig.local`, outside this repo - and then runs the first `darwin-rebuild switch`.
[Step 1: Clone the Repository](HOW-TO.md#step-1-clone-the-repository) through
[Step 3: Run Bootstrap Script](HOW-TO.md#step-3-run-bootstrap-script) have the commands and what
each step does.

Before any of that it checks `~/.dotfiles`. If something is already there that
isn't a symlink and isn't this repo, it stops immediately rather than after
installing Nix and taking your password. Cloning the repo to `~/.dotfiles`
itself is fine - the symlink step then has nothing to do.

Live settings follow `~/.dotfiles`. Both `bootstrap.sh` and `rebuild.sh` wait until just before the switch to
point it at this checkout. If the switch fails, they restore the previous link or
remove a newly created one, leaving any replacement made during the switch alone.

After a successful switch, follow the normal workflow below.

### SSH keys and commit signing

Each Mac has its own 1Password SSH key, titled after the machine, rather than one key shared by
every machine; losing or retiring a Mac then means revoking one key. `home/.ssh/config` names
that key by a path that is the same on every Mac, `~/.ssh/device_ed25519.pub`, so the tracked
file never changes per machine. It deliberately does not set `IdentitiesOnly` for `github.com`:
a Mac that has no `device_ed25519.pub` yet falls back to whatever keys the 1Password agent
offers instead of failing. `win-pc` does set it, so it needs that file. The home servers
pin no key at all because Tailscale SSH authenticates them, and `ForwardAgent no` keeps the agent from
ever being exposed to a remote host.

Git's SSH signing is wired to 1Password in `home.nix`, with the same `~/.ssh/device_ed25519.pub`
as the signing key, but it is off by default. Only the folders listed in `signedRepoDirs` in
`home.nix` turn it on - `~/dotfiles/`, to begin with - because agents commit unattended in clones
and worktrees elsewhere, and a signed commit there would wait on a 1Password approval nobody is
around to give. [Step 6: Set Up This Mac's SSH Key](HOW-TO.md#step-6-set-up-this-macs-ssh-key)
has the steps for a new Mac, and
[Choosing Which Repos Are Signed](HOW-TO.md#choosing-which-repos-are-signed) how to change the
list.

`modules/shell.nix` also declares gh's git credential helper for `github.com` and `gist.github.com`.
`gh auth login` would normally write it into the global git config, but here that file is a
read-only link into the Nix store, so without the declaration HTTPS pushes on a fresh Mac would
have no credentials.

### Validate without applying

Once Nix is installed, you can check that the config evaluates without applying it. It is worth
doing after edits, because a switch that fails halfway is more work to reason about than one that
never ran. [Checking What Will Change](HOW-TO.md#checking-what-will-change) and
[Want to Check What Will Be Installed First?](HOW-TO.md#want-to-check-what-will-be-installed-first)
have the two commands.

## Daily use

Edit the config files in place, then run `./rebuild.sh` to apply.
That's it.
No separate build-and-copy step, and nothing to rebuild at all for the files under `home/`, which
are symlinked - see "How the symlinks work" below.
[Applying Changes](HOW-TO.md#applying-changes) has the command and what it does.

To bring a machine up to date with changes that landed elsewhere, pull first.
[Updating to the Latest Config](HOW-TO.md#updating-to-the-latest-config) has the commands, what to
do when the pull refuses, which changes need the rebuild at all, and how to check that it applied.

## Make it yours

This repo is mine. If you clone it, review these before you run `bootstrap.sh`:

- **Username**: `bootstrap.sh` detects your username and offers to set it, OR manually change the `user = "jwiv"` line in `flake.nix`.
  Everything else (`configuration-darwin.nix`, `home.nix`, home directory paths) is threaded from that one variable.

- **Machine name**: `bootstrap.sh` prompts for it, OR manually change the `hostName = "mbp";` line in `flake.nix`.
  nix-darwin applies it to `HostName`, `LocalHostName`, and `ComputerName` on every switch.
  The flake output name (`mac`) is a stable config identifier and doesn't follow the machine name.

- **Git identity**: `bootstrap.sh` prompts for a git name and email and writes them to `~/.gitconfig.local`.
  Nothing in this repo sets an identity.

- **Commit signing**: `signedRepoDirs` in `home.nix` lists the folders whose commits are signed with
  1Password. Set it to your own folders, or to `[ ]` if you do not sign commits.

- **SSH hosts**: `home/.ssh/config` names my servers (`winserv` and `win-core-infra`, user `john`) and `github.com`, plus `winserv-fm` (user `fm` on `winserv`, for a remote agent supervisor) and `win-pc` (user `jw`, my Windows gaming PC, which logs in with the per-machine key).
  Replace the hosts with your own; the `Host *` block works for any 1Password user.
  Hosts that should not appear in a public repo go in `~/.ssh/config.local` instead, which the config includes last and ssh skips when it is absent.
  That file is untracked and per machine: nothing in this repo or its activation creates, changes or deletes it. Its master copy is a 1Password Secure Note, which a new Mac restores in [HOW-TO.md, Step 6](HOW-TO.md#step-6-set-up-this-macs-ssh-key).

- **Homebrew packages and system settings:** edit `configuration-darwin.nix`:
  - the `taps`, `brews` and `casks` arrays
  - `system.defaults` for macOS settings (dark mode, key repeat, etc.)
  - If you have existing Homebrew packages not in the list, they will be removed on first switch (see Homebrew cleanup warning below)

- **Mac App Store apps**: `MAS_APPS` in `lib/mas-apps.sh` lists them (BetterSnapTool). Remove the ones your Apple ID does not own, or every switch ends with a "Not installed from the Mac App Store" note.

**Homebrew cleanup warning:** `configuration-darwin.nix` sets `homebrew.onActivation.cleanup = "zap"`.
This means every switch removes any Homebrew package, cask or tap not listed in the `brews`, `casks` and `taps` arrays.
Read through these arrays before running `bootstrap.sh` for the first time, and add anything you want to keep.
Removing a cask can also move its data to the Trash, so copy anything you need out of it first.
`configuration-darwin.nix` also sets `onActivation.autoUpdate` and `onActivation.upgrade`, so every `./rebuild.sh` updates Homebrew and upgrades the Homebrew packages already installed (for example `treehouse`, `gh`) to their latest versions, rather than leaving them at the version first installed.

**Heads-up:**

- `home/AGENTS.md` is my personal agent policy, and `modules/shell.nix` installs it for Claude, Codex, and opencode.
  If you clone this repo, you'd silently inherit my agent instructions - edit or delete `home/AGENTS.md` if you don't want that.
- The `cc`, `co` and `cx` shell aliases in `modules/shell.nix` are high-agency shortcuts: `claude --dangerously-skip-permissions`, `codex --sandbox workspace-write --ask-for-approval on-request` and `codex --dangerously-bypass-approvals-and-sandbox`.
  `cx` is the Codex match for `cc`: no sandbox and no approval prompts.
  They're convenient for me, but know what they do before you use them.
- `home/.claude/settings.json` registers `SessionStart` hooks that run `gh-axi`, `chrome-devtools-axi`, and `lavish-axi` on every Claude Code session.
  Those three tools generate their entries themselves via `<tool> setup hooks`; they are committed here so a fresh machine gets them without running anything.
  A fourth entry, which the Rex app writes itself, gives the session context about the Rex terminal it runs in, and does nothing where `rex` is not installed.
  Delete the `hooks` key if you don't want them.
  The same four hooks are committed for Codex (`home/.codex/hooks.json`), and the axi ones for opencode (the three `axi-*.js` files in `home/.config/opencode/plugins/`).
  Each hook file is linked on its own, so any other opencode plugin you install stays local instead of landing in the repo.
  Current Codex has hooks on by default, but asks you to review and trust new or changed ones before it runs them.
  `~/.codex/config.toml` stays untracked because Codex writes machine-specific project entries into it.
- `home/.claude/settings.json` also sets `"model": "opus"`, so every Claude Code session on this machine starts on Opus.
  That is my deliberate default, not the account one - a fork inherits it, and Opus is the more expensive model.
  Change or drop the `model` key if you'd rather use your account default.
- In a terminal, Homebrew comes first on `PATH`, ahead of `~/.npm-global/bin`, `~/.no-mistakes/bin` and the Nix packages, so a Homebrew binary shadows a same-named one from any of those. None of the packages declared here overlap that way today. A Homebrew package that brings its own Python would; see [Using Python](HOW-TO.md#using-python).

### Migrating a machine that already had the identity in `home.nix`

`home.nix` used to set `user.name` and `user.email` directly, and the old instructions told you
to edit them there. It no longer sets either: the identity lives in `~/.gitconfig.local`, which
`programs.git.includes` pulls in. A machine set up under the old instructions has the identity
only in the `~/.config/git/config` that Home Manager generates, and no `~/.gitconfig.local` -
so the next `./rebuild.sh` regenerates that file with an include pointing at nothing, and git
falls back to guessing an author from your account and hostname. Write the file once, before
that rebuild: [Setting the Git Identity](HOW-TO.md#setting-the-git-identity) has the commands.

`git config --show-origin --get user.email` afterwards names the file git reads it from.

## Employer-provided machines

**If your machine is managed by MDM or your employer's IT department**, this repo is not appropriate.
This configuration unconditionally renames your machine and removes any Homebrew package not listed here - including security tools your IT department installed.

For machines you administer:

Clone the repo and run `bootstrap.sh` as normal. Everything work-specific goes into two untracked
files in your home directory, outside this repo:

- `~/.gitconfig.local` - your work git identity. `programs.git.includes` pulls it in.
- `~/.zshrc.local` - work-specific environment variables and aliases. `programs.zsh.initContent`
  sources it.

Both hooks are already wired into `modules/shell.nix`, so creating the files is all you need to do. The
commands are in [Adding Work-Specific Configuration](HOW-TO.md#adding-work-specific-configuration-machines-you-administer).

**Where your git identity lives:** neither `home.nix` nor `modules/shell.nix` sets a name or email - `modules/shell.nix` only pulls in `~/.gitconfig.local` through `programs.git.includes`, so that file is where your identity belongs, whether `bootstrap.sh` wrote it for you or you wrote a work one there yourself. One caveat on a machine that was used before: another config file can set the same key, and `user.name` and `user.email` are decided one at a time. `git config --show-origin --get user.email` names the file git is actually reading it from. After a switch that succeeded, each script reports the value and the file git names for each key, and each speaks at the moment it is useful; a switch that failed ends on that failure instead, so the last line is never git advice about a rebuild that did not happen. `bootstrap.sh` runs once, so it also speaks when either key resolves from a file other than `~/.gitconfig.local`. `rebuild.sh` runs on every switch, so it stays quiet about that deliberate setup and speaks only when git resolves one of the two keys to nothing - no identity at all, or just the half that is missing. Neither ever edits a file it did not write.

**Why this disrupts nothing.** Both hooks are guarded: the `[[ -f ~/.zshrc.local ]]` test in
`programs.zsh.initContent` checks the file exists before sourcing it, and git ignores a missing
`include.path` target, so a personal machine without either file skips them silently. Your
day-to-day git workflow is unchanged. And because both `.local` files live in your home directory
rather than inside this repo, git never sees them at all - there is nothing to leak into a commit,
and nothing to conflict when you `git pull` shared updates.

## Repo tour

- `HOW-TO.md` - the step-by-step companion to this file: setup, updating a machine, customising, troubleshooting.
- `flake.nix` - the entry point. Declares the single `mac` nix-darwin configuration, and exports the shared shell as `homeModules.shell` and `darwinModules.shell`.
- `configuration-darwin.nix` - system-level config: macOS defaults, Homebrew.
- `modules/shell.nix` - the shared shell: zsh, prompt, packages, Neovim, git, agent configs, and the pinned npm agent CLIs.
- `home.nix` - this MacBook's own user-level config: 1Password commit signing, the SSH and Ghostty links, fonts, and where the checkout is.
- `bootstrap.sh` - one-time setup: installs Nix, checks username, sets the machine name and git identity, links the repo, and runs the first build.
- `rebuild.sh` - applies changes after the first switch, with `darwin-rebuild switch`.
- `lib/` - shell helpers shared by the setup scripts and the `modules/shell.nix` activation.
- `home/` - the actual config files that get symlinked into place.
- `tests/` - the behaviour tests. Run them with `./tests/run.sh`, or
  `./tests/run.sh --strict` to fail on any check that had to be skipped.
  CI runs the strict form on every pull request, along with `nix flake check`,
  a full build of the system closure, and a shellcheck lint of the shell scripts.

## How the symlinks work

The files under `home/` are the real files - editing them here is editing your live config, no rebuild needed to see the change in your editor.
`home.nix` tells `modules/shell.nix` where the checkout is (`~/.dotfiles`), and it then uses `mkOutOfStoreSymlink` to point paths like `~/.config/nvim` straight at `home/.config/nvim` in this repo, so the two never drift out of sync.
`~/.ssh/config` is linked the same way from `home/.ssh/config` by `home.nix`; keys and `known_hosts` stay local.
A Mac that imports the shared shell without a checkout gets these files from the revision it locked instead; see "Sharing the shell with another Mac".
You only run `./rebuild.sh` when you change something that isn't just a symlinked file, like a package list.

## Sharing the shell with another Mac

The shell, editor, command-line tools and agent setup live in one file, `modules/shell.nix`, so
another Mac can run the same shell without keeping a copy of its own. `flake.nix` exports it in two
forms:

- `homeModules.shell` - the Home Manager module itself, for a flake that already runs Home Manager.
- `darwinModules.shell` - for a nix-darwin flake without Home Manager. It brings in this flake's
  Home Manager, with `useGlobalPkgs` and `useUserPackages` as here, and applies the module to the
  account named by its `dotfiles.shell.user` option.

The MacBook's own `mac` configuration imports `darwinModules.shell` too, so there is one source: a
change to `modules/shell.nix` reaches the MacBook on its next `./rebuild.sh`, and another Mac when
that Mac's flake moves its lock on this repo to the new revision.

**What is shared, and what is not.** The shared shell is the first list under "What you get".
Everything in the second list stays with the MacBook: the 1Password SSH agent and SSH client config,
commit signing through 1Password, Ghostty and the fonts, the Homebrew and App Store apps, the Dock,
the macOS settings and the firewall. Neither output names a user or a home folder - every path comes
from the importing account's home - and neither carries a host name or anything secret.

**Files without a checkout.** On the MacBook the config files under `home/` are links into the
checkout, because `home.nix` sets `dotfiles.shell.checkout` to `~/.dotfiles`. A Mac that imports the
module leaves that option unset, and gets the files from the revision its own flake locked, as
read-only links into the Nix store: it needs no clone, and cannot drift from that revision. Two files
are the exception, because a program rewrites them. lazy.nvim writes `lazy-lock.json` after every
plugin install and fails with `Permission denied` on a read-only one, and Claude Code writes its own
`~/.claude/settings.json`. For those two, each switch puts a writable copy of the pinned file in
place. A change made to one lasts until the next switch, and the version a switch replaces is kept
beside it as `<file>.dotfiles-backup`, overwriting any earlier backup. Only the most recently replaced
version is kept, so a change made by hand belongs in this repo, or has to be copied out of the backup,
before the next switch. A Mac that does keep a clone can set `dotfiles.shell.checkout`
to it and get the MacBook's edit-in-place links instead.

**Same versions.** With `useGlobalPkgs`, the packages come from the importing flake's nixpkgs, not
this one. A Mac that should match the MacBook exactly therefore makes its `nixpkgs` and `nix-darwin`
inputs follow this flake's. One on a different nixpkgs still builds, but gets other versions of every
package, and Home Manager warns that its release does not match that nixpkgs.

**What the importing Mac provides.** The shared shell relies on a few things it does not install,
exactly as the MacBook gets them from elsewhere:

- `gh` at `/opt/homebrew/bin/gh`, which the git credential helper names and `gh-axi` drives; the
  MacBook installs it as a Homebrew brew in `configuration-darwin.nix`.
- The agent apps the `cc`, `co` and `cx` aliases run, `claude` and `codex`.
- `no-mistakes`, the one-time manual install described under "Agent toolchain".
- A git identity in `~/.gitconfig.local`.

[Importing the Shared Shell on Another Mac](HOW-TO.md#importing-the-shared-shell-on-another-mac) has
the lines to add to that Mac's flake, and how to move it to a newer revision.

## Agent toolchain

The agent toolchain is Node, eight npm CLIs (`gh-axi`, `chrome-devtools-axi`, `lavish-axi`,
`tasks-axi`, `quota-axi`, `gnhf`, `backpass`, `acpx`), `treehouse`, and `no-mistakes`.
All but `no-mistakes` are declared here, because `homebrew.onActivation.cleanup = "zap"` deletes any
Homebrew package this repo doesn't list, and Node installed through Homebrew would take the
npm globals underneath it down with it.

**Node comes from nixpkgs, not Homebrew.** `modules/shell.nix` lists `nodejs_26` in `home.packages`,
so the version is pinned by `flake.lock` and the zap can never reach it. That choice has a
second effect worth knowing about: a Nix-provided node's default `npm prefix -g` is its own
read-only store path, so this config sets `NPM_CONFIG_PREFIX=~/.npm-global` instead. Global
npm packages therefore land in your home directory rather than in `/opt/homebrew`, which is
what puts them permanently out of the zap's reach. Nothing about `cleanup = "zap"` is
weakened; the toolchain simply stops living in the tree it manages.

**The eight npm CLIs are pinned.** They aren't in nixpkgs, so a Home Manager activation step in
`modules/shell.nix` installs each one at an exact version into `~/.npm-global`. The versions are the
`npmGlobals` attribute set in `modules/shell.nix`; to move one, edit the version and rebuild -
[Bumping or Adding a Pinned npm Agent CLI](HOW-TO.md#bumping-or-adding-a-pinned-npm-agent-cli)
has the steps.
Pinning is deliberate. Unpinned, a routine rebuild could silently change a tool's behaviour
underneath you; pinned, the version only moves when you change this file and commit it.

The step is guarded: it checks each CLI's installed version and command, and skips any CLI whose
version matches its pin and whose command is in `~/.npm-global/bin`. When that covers all of them,
the step makes no network calls. A CLI at a different version, or whose command is missing even
though its version matches, is installed again at its pin, which needs the network. If an install
does fail, for example on a machine with no network, it prints a warning and the switch continues
rather than aborting.

Three of the npm CLIs are not axi tools:

- `gnhf` loops a coding agent unattended, typically overnight, committing small changes as it goes; the package also ships an agent skill, which `modules/shell.nix` links into `~/.claude/skills/gnhf` so Claude Code can start and watch runs, and which follows the gnhf pin. Always run it with `--max-tokens` or `--max-run-time` so an unattended loop has a budget.
- `backpass` reads past agent transcripts and proposes edits to `AGENTS.md`, `CLAUDE.md` and skills, which you approve one at a time in `lavish-axi`.
- `acpx` is the third-party (openclaw) Agent Client Protocol client `backpass` makes its model calls through. Both run on the agent subscription you are already signed in to, not an API key.

**`treehouse` is a Homebrew formula.** It manages the pools of git worktrees that the agent
supervisor hands to its task agents, so it is in the `brews` list in `configuration-darwin.nix`
like any other CLI, and the zap leaves it alone.

**`no-mistakes` is a documented manual step, not a declared one.** Its installer always fetches
the latest release rather than a version you choose, and it restarts the `no-mistakes` daemon
as its last act. Neither belongs in an unattended `darwin-rebuild switch`, so this repo does
not run it. What the repo does do is put `~/.no-mistakes/bin` on `PATH`, which is where the
installer's binary lives, so once installed it survives every rebuild untouched. Install it
once per machine:

```sh
curl -fsSL https://raw.githubusercontent.com/kunchenguid/no-mistakes/main/docs/install.sh \
  | NO_MISTAKES_LINK_DIR="$HOME/.no-mistakes/bin" sh
```

Setting `NO_MISTAKES_LINK_DIR` to the install directory makes the installer skip its symlink
step, which is the only part that wanted `sudo`. `PATH` already covers it.

### `NODE_EXTRA_CA_CERTS`

`modules/shell.nix` sets `NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt`, the CA bundle
nix-darwin already manages through `security.pki.installCACerts`.

The Nix node doesn't need this: its OpenSSL finds that bundle on its own. It is here for every
*other* Node on the machine. A Homebrew-built node links Homebrew's `openssl@3` and looks for
roots in `/opt/homebrew/etc/openssl@3`, which on this machine is empty, so every HTTPS request
from such a node fails with `UNABLE_TO_GET_ISSUER_CERT_LOCALLY` and no `npm install` can
succeed. One declared variable removes that whole class of failure for any Node that turns up,
whether from a cask, a project toolchain, or a later `brew install node`.

### Migrating a machine that already had Homebrew Node

If Node and the npm CLIs were installed through Homebrew before this change, the first
`./rebuild.sh` zaps Homebrew's `node` and installs everything into `~/.npm-global`. The old CLI
files are left behind in `/opt/homebrew`, and because Homebrew comes first on `PATH`, they keep
shadowing the pinned copies until you remove them. Clear them out once:

```sh
rm -rf /opt/homebrew/lib/node_modules/{gh-axi,chrome-devtools-axi,lavish-axi,tasks-axi,quota-axi}
rm -f /opt/homebrew/bin/{gh-axi,chrome-devtools-axi,lavish-axi,tasks-axi,quota-axi,no-mistakes}
```

The last of those is a `no-mistakes` symlink that used to live inside Homebrew's tree.
`~/.no-mistakes/bin` on `PATH` replaces it once the symlink is gone.

## Notes

The first time you launch `nvim`, it bootstraps [lazy.nvim](https://github.com/folke/lazy.nvim) by cloning plugins from GitHub.
That needs network access once; after that it's offline.
One of them, `markdown-preview.nvim`, also builds its own preview server from vendored sources with the Node this repo installs, so that first launch reaches the npm registry as well as GitHub.
Nothing retries a build that failed, which is the one way a plugin here can end up installed but unusable - [Markdown Preview Opens Nothing](HOW-TO.md#markdown-preview-opens-nothing) has the fix.
`./rebuild.sh` relinks this config, it does not fetch plugins, so a newly declared plugin arrives on the next `nvim` launch rather than at the end of a switch.
`lazy-lock.json` pins every plugin to an exact revision.
Neovim uses the rose-pine moon theme.
Ghostty uses its built-in Ghostty Default Style Dark theme and its default font, JetBrains Mono at 13 pt, which it bundles along with the Nerd Font symbols the prompt needs.
The starship prompt in `modules/shell.nix` names ANSI colors instead of fixed values, so it follows the theme of whichever terminal shows it.
Neovim keeps italics off and uses a transparent background so it matches the terminal setup.

## License

This repo is licensed under MIT No Attribution.
See `LICENSE`.
