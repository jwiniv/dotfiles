#!/usr/bin/env bash
# Behaviour tests for the shared shell (modules/shell.nix) as another flake
# imports it: darwinModules.shell applied to an account that is not this repo's
# user, on a machine with no clone of this repo.
#
# Nothing here reads the modules as text. nix builds the Home Manager
# generation such a nix-darwin flake would activate, next to the MacBook's own,
# so the checks see exactly what each machine would get.
#
# Coverage:
# - the importing account gets every shared file, linked from the Nix store,
#   and none of the MacBook-only ones (SSH client config, Ghostty);
# - nothing in its generation names this repo's user, the MacBook's home
#   folder, or 1Password commit signing;
# - its ~/.zshrc, starship.toml and session variables are the MacBook's, home
#   folder aside, and its git config is the MacBook's without the signing;
# - with no clone, activation puts writable copies of Claude Code's settings
#   and lazy.nvim's lock file in place, leaves an unchanged copy alone (giving
#   back write access it lost, without touching the backup),
#   replaces a link an earlier generation left, and keeps a changed file as
#   <file>.dotfiles-backup;
# - lazy.nvim installs the pinned plugins from that layout without failing on
#   its lock file, which a read-only config folder would make it do.
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

dotfiles_test_parse_args "$@"

if ! command -v nix >/dev/null 2>&1; then
  skip "shared shell file set (nix not found)"
  skip "shared shell leaves out the MacBook (nix not found)"
  skip "shared shell matches the MacBook's (nix not found)"
  skip "shared shell writable copies (nix not found)"
  skip "shared shell lazy.nvim install (nix not found)"
  test_summary
  exit 0
fi

FLAKE_USER=$(sed -nE 's/^[[:space:]]*user = "([^"]+)";.*/\1/p' "$ROOT/flake.nix" | head -n1)
[ -n "$FLAKE_USER" ] || fail "could not read the user from flake.nix"

TMP_ROOT=$(dotfiles_test_tmproot dotfiles-shared-shell)
TMP_ROOT=$(cd -P "$TMP_ROOT" && pwd) || fail "could not resolve the temp root"
OTHER_USER=shared-shell-test
OTHER_HOME=$TMP_ROOT/home
mkdir -p "$OTHER_HOME" || fail "could not create the importing account's home"

# The importing flake, as small as nix-darwin allows: the wrapper, the account
# it applies to, and that account's Home Manager state version. The ${...}
# below are Nix interpolations, not shell expansions.
# shellcheck disable=SC2016
OTHER_GEN=$(DOTFILES_ROOT=$ROOT OTHER_USER=$OTHER_USER OTHER_HOME=$OTHER_HOME \
  nix build --no-link --print-out-paths --impure --expr '
    let
      flake = builtins.getFlake (builtins.getEnv "DOTFILES_ROOT");
      user = builtins.getEnv "OTHER_USER";
      system = flake.inputs.nix-darwin.lib.darwinSystem {
        modules = [
          flake.darwinModules.shell
          {
            nixpkgs.hostPlatform = "aarch64-darwin";
            system.stateVersion = 6;
            nix.enable = false;
            users.users.${user}.home = builtins.getEnv "OTHER_HOME";
            dotfiles.shell.user = user;
            home-manager.users.${user}.home.stateVersion = "26.05";
          }
        ];
      };
    in
    system.config.home-manager.users.${user}.home.activationPackage
  ' 2>"$TMP_ROOT/other-build.log") \
  || fail "could not build the importing account's generation: $(tail -n 20 "$TMP_ROOT/other-build.log")"

HM="$ROOT#darwinConfigurations.mac.config.home-manager.users.$FLAKE_USER"
MAC_GEN=$(nix build --no-link --print-out-paths --no-write-lock-file \
  "$HM.home.activationPackage" 2>"$TMP_ROOT/mac-build.log") \
  || fail "could not build the MacBook's generation: $(tail -n 20 "$TMP_ROOT/mac-build.log")"
MAC_HOME=$(nix eval --raw --no-write-lock-file "$HM.home.homeDirectory" 2>/dev/null) \
  || fail "could not evaluate the MacBook's home folder"

OTHER_FILES=$OTHER_GEN/home-files
MAC_FILES=$MAC_GEN/home-files

test_shared_files_are_linked_from_the_store() {
  local f target
  for f in .zshrc .zshenv .config/starship.toml .config/git/config .config/git/ignore \
    .config/nvim/init.lua .config/nvim/lua \
    .claude/CLAUDE.md .claude/skills/gnhf .codex/AGENTS.md .codex/hooks.json \
    .config/opencode/AGENTS.md .config/opencode/plugins/axi-gh-axi.js \
    .config/opencode/plugins/axi-chrome-devtools-axi.js \
    .config/opencode/plugins/axi-lavish-axi.js; do
    [ -L "$OTHER_FILES/$f" ] || fail "the importing account gets no $f in its home folder"
    # Home Manager links each file to a store path; mkOutOfStoreSymlink makes
    # that store path a second link, to the clone. Only gnhf's skill may point
    # out of the store, into the account's own npm prefix.
    target=$(readlink "$OTHER_FILES/$f")
    if [ -L "$target" ]; then
      target=$(readlink "$target")
    fi
    if [ "$f" = .claude/skills/gnhf ]; then
      [ "$target" = "$OTHER_HOME/.npm-global/lib/node_modules/gnhf/skills/gnhf" ] \
        || fail "the gnhf skill link points at $target, not the account's npm prefix"
    else
      case $target in
        /nix/store/*) : ;;
        *) fail "$f points out of the Nix store, at $target" ;;
      esac
    fi
  done
  # Files a program rewrites are copies that activation writes, not links.
  for f in .claude/settings.json .config/nvim/lazy-lock.json; do
    [ ! -e "$OTHER_FILES/$f" ] && [ ! -L "$OTHER_FILES/$f" ] \
      || fail "$f is a read-only link; it has to be a writable copy"
  done
  pass "shared shell: every shared file is linked from the pinned store copy"
}

test_macbook_only_config_stays_out() {
  local f hits pattern
  for f in .ssh/config .config/ghostty; do
    [ ! -e "$OTHER_FILES/$f" ] && [ ! -L "$OTHER_FILES/$f" ] \
      || fail "the importing account gets the MacBook-only $f"
    [ -L "$MAC_FILES/$f" ] || fail "the MacBook lost its $f"
  done
  # The importing account's own home folder is masked first, in case the temp
  # folder it lives in is inside the MacBook's home folder.
  pattern="$MAC_HOME|op-ssh-sign|gpgSign|device_ed25519"
  hits=$(grep -R -n -E "$pattern" "$OTHER_FILES" "$OTHER_GEN/activate" 2>/dev/null \
    | sed "s|$OTHER_HOME|<home>|g" | grep -E "$pattern")
  [ -z "$hits" ] \
    || fail "the importing account's generation names the MacBook or its signing: $hits"
  pass "shared shell: no MacBook-only file, home folder or 1Password signing reaches another Mac"
}

# The account is the one thing that may differ between the two machines' shell
# files: its home folder, and the per-user profile nix-darwin names after it.
same_but_account() {
  local mac=$1 other=$2 what=$3
  diff <(sed -e "s|$MAC_HOME|<home>|g" -e "s|/per-user/$FLAKE_USER/|/per-user/<user>/|g" "$mac") \
    <(sed -e "s|$OTHER_HOME|<home>|g" -e "s|/per-user/$OTHER_USER/|/per-user/<user>/|g" "$other") \
    >"$TMP_ROOT/diff" 2>&1 \
    || fail "$what differs between the MacBook and the importing account: $(head -n 20 "$TMP_ROOT/diff")"
}

test_shell_matches_the_macbook() {
  local mac_vars other_vars key
  same_but_account "$MAC_FILES/.zshrc" "$OTHER_FILES/.zshrc" ".zshrc"
  same_but_account "$MAC_FILES/.config/starship.toml" "$OTHER_FILES/.config/starship.toml" "starship.toml"
  mac_vars=$(sed -nE 's/^ *\. "(.*hm-session-vars\.sh)"$/\1/p' "$MAC_FILES/.zshenv")
  other_vars=$(sed -nE 's/^ *\. "(.*hm-session-vars\.sh)"$/\1/p' "$OTHER_FILES/.zshenv")
  [ -f "$mac_vars" ] && [ -f "$other_vars" ] \
    || fail "could not find the session variables ~/.zshenv sources"
  same_but_account "$mac_vars" "$other_vars" "the session variables"

  # The git config is the MacBook's minus commit signing: the same identity
  # include, ignores and credential helper.
  for key in include.path core.excludesfile credential.https://github.com.helper \
    credential.https://gist.github.com.helper; do
    [ "$(git config --file "$MAC_FILES/.config/git/config" --get-all "$key" | sed "s|$MAC_HOME|<home>|g")" \
      = "$(git config --file "$OTHER_FILES/.config/git/config" --get-all "$key" | sed "s|$OTHER_HOME|<home>|g")" ] \
      || fail "git's $key differs between the MacBook and the importing account"
  done
  # shellcheck disable=SC2088 # git expands this tilde itself
  [ "$(git config --file "$OTHER_FILES/.config/git/config" --get-all include.path)" = "~/.gitconfig.local" ] \
    || fail "the importing account's git config does not include ~/.gitconfig.local"
  for key in gpg.format gpg.ssh.program user.signingkey; do
    git config --file "$MAC_FILES/.config/git/config" --get "$key" >/dev/null \
      || fail "the MacBook's git config lost $key"
    ! git config --file "$OTHER_FILES/.config/git/config" --get "$key" >/dev/null \
      || fail "the importing account's git config sets the MacBook's $key"
  done
  pass "shared shell: zshrc, prompt, session variables and git config match the MacBook's, account and signing aside"
}

# The activation step that writes the copies, cut out of the generation's own
# activate script so the code under test is the code a switch runs.
WRITE_COPIES=$TMP_ROOT/write-copies.sh
{
  # shellcheck disable=SC2016
  printf '%s\n' 'set -eu' 'run() { "$@"; }'
  awk '/^_iNote "Activating %s" "dotfilesWritableCopies"$/ { on = 1; next }
       on && /^_iNote "Activating %s"/ { exit }
       on { print }' "$OTHER_GEN/activate"
} >"$WRITE_COPIES"

write_copies() {
  /bin/bash "$WRITE_COPIES" >"$TMP_ROOT/write-copies.log" 2>&1 \
    || fail "the writable-copy step failed: $(cat "$TMP_ROOT/write-copies.log")"
}

test_writable_copies() {
  local settings=$OTHER_HOME/.claude/settings.json
  local lock=$OTHER_HOME/.config/nvim/lazy-lock.json
  local f mtime

  grep -q 'install -m 0644' "$WRITE_COPIES" \
    || fail "could not find the writable-copy step in the generation's activate script"

  # A first switch on a fresh account.
  write_copies
  for f in "$settings" "$lock"; do
    [ -f "$f" ] && [ ! -L "$f" ] && [ -w "$f" ] || fail "$f is not a writable file after a switch"
    [ ! -e "$f.dotfiles-backup" ] || fail "a first switch left a backup of $f"
  done
  cmp -s "$settings" "$ROOT/home/.claude/settings.json" || fail "settings.json is not the pinned copy"
  cmp -s "$lock" "$ROOT/home/.config/nvim/lazy-lock.json" || fail "lazy-lock.json is not the pinned copy"

  # A switch with nothing to change leaves the file alone.
  touch -t 200001010000 "$settings"
  mtime=$(/usr/bin/stat -f %m "$settings")
  write_copies
  [ "$(/usr/bin/stat -f %m "$settings")" = "$mtime" ] || fail "an unchanged settings.json was written again"
  [ ! -e "$settings.dotfiles-backup" ] || fail "an unchanged settings.json was backed up"

  # A change made in place: the pinned copy comes back, the change is kept.
  printf '{ "model": "opus[1m]" }\n' >"$settings"
  write_copies
  cmp -s "$settings" "$ROOT/home/.claude/settings.json" || fail "a switch did not restore the pinned settings.json"
  grep -q 'opus\[1m\]' "$settings.dotfiles-backup" \
    || fail "the settings.json a switch replaced was not kept as settings.json.dotfiles-backup"

  # A pinned copy that lost its write permission gets it back, and the backup
  # of the last change is not rotated away by a copy that never changed.
  chmod a-w "$settings" "$lock"
  write_copies
  for f in "$settings" "$lock"; do
    [ -w "$f" ] || fail "a switch left the unchanged but read-only $f unwritable"
  done
  grep -q 'opus\[1m\]' "$settings.dotfiles-backup" \
    || fail "restoring write access to settings.json rotated its backup away"
  [ ! -e "$lock.dotfiles-backup" ] || fail "restoring write access to lazy-lock.json left a backup"

  # A link an earlier generation left is replaced, and its target untouched.
  rm -f "$lock"
  printf 'keep\n' >"$TMP_ROOT/link-target"
  ln -s "$TMP_ROOT/link-target" "$lock"
  write_copies
  [ -f "$lock" ] && [ ! -L "$lock" ] || fail "a leftover link at lazy-lock.json was not replaced by a copy"
  [ "$(cat "$TMP_ROOT/link-target")" = keep ] || fail "replacing the lazy-lock.json link wrote through it"
  [ ! -e "$lock.dotfiles-backup" ] || fail "replacing a link left a backup"

  pass "shared shell: activation keeps Claude's settings and lazy's lock file writable, pinned and backed up"
}

test_lazy_installs_from_the_store_layout() {
  local nvim_dir=$OTHER_HOME/.config/nvim out

  if ! command -v nvim >/dev/null 2>&1; then
    skip "shared shell lazy.nvim install (nvim not found)"
    return 0
  fi
  if ! command -v git >/dev/null 2>&1; then
    skip "shared shell lazy.nvim install (git not found)"
    return 0
  fi

  # The layout a switch leaves: the two links Home Manager would create, next
  # to the writable lock file test_writable_copies put there.
  ln -sfn "$(readlink "$OTHER_FILES/.config/nvim/init.lua")" "$nvim_dir/init.lua"
  ln -sfn "$(readlink "$OTHER_FILES/.config/nvim/lua")" "$nvim_dir/lua"
  [ -f "$nvim_dir/lazy-lock.json" ] || fail "no lazy-lock.json copy to install from"

  out=$(XDG_CONFIG_HOME=$OTHER_HOME/.config XDG_DATA_HOME=$TMP_ROOT/nvim-data \
    XDG_STATE_HOME=$TMP_ROOT/nvim-state XDG_CACHE_HOME=$TMP_ROOT/nvim-cache \
    nvim --headless '+Lazy! install' +qa 2>&1)
  assert_not_contains "$out" "Permission denied" \
    "lazy.nvim could not write its lock file: $out"
  assert_not_contains "$out" "Error" "lazy.nvim failed to install from the store layout: $out"
  [ -d "$TMP_ROOT/nvim-data/nvim/lazy/lazy.nvim" ] || fail "lazy.nvim installed nothing: $out"
  diff "$ROOT/home/.config/nvim/lazy-lock.json" "$nvim_dir/lazy-lock.json" >"$TMP_ROOT/lock.diff" \
    || fail "installing the pinned plugins moved a pin in lazy-lock.json: $(cat "$TMP_ROOT/lock.diff")"
  pass "shared shell: lazy.nvim installs the pinned plugins and writes its lock file"
}

test_shared_files_are_linked_from_the_store
test_macbook_only_config_stays_out
test_shell_matches_the_macbook
test_writable_copies
test_lazy_installs_from_the_store_layout

test_summary
