# The MacBook's own Home Manager config. The shell and tools every Mac shares
# come from modules/shell.nix, which flake.nix brings in through
# darwinModules.shell; this file adds what only this Mac has - 1Password SSH and
# commit signing, Ghostty, the fonts, the App Store tool - and points the shared
# module at the checkout so its config files are edited in place.
{ config, lib, pkgs, user, ... }:

let
  checkout = "${config.home.homeDirectory}/.dotfiles";

  # Folders whose commits are signed. Everywhere else - every clone and
  # worktree agents commit in - stays unsigned, so nothing unattended ever
  # waits on a 1Password approval. Add or remove a folder here, then run
  # ./rebuild.sh. Each entry is a git `gitdir:` pattern and needs its trailing
  # slash: git compares it with the repo's .git directory, so an entry without
  # one matches no normal repo and signs nothing. Git also matches the
  # symlink-resolved path, so a repo reached through ~/.dotfiles still counts
  # as ~/dotfiles.
  signedRepoDirs = [ "~/dotfiles/" ];
in

{
  home.username = user;
  home.homeDirectory = "/Users/${user}";
  home.stateVersion = "24.11";

  dotfiles.shell.checkout = checkout;

  home.packages = with pkgs; [
    # installs the App Store apps in lib/mas-apps.sh, after the switch
    mas
    # a Nerd Font for apps that use an installed font; Ghostty bundles its own
    nerd-fonts.hack
  ];
  fonts.fontconfig.enable = true;

  # Commit signing, on top of the git config modules/shell.nix shares. These
  # includes come before its ~/.gitconfig.local one, so a machine-local setting
  # there still has the final word.
  programs.git = {
    includes = map (dir: {
      condition = "gitdir:${dir}";
      contentSuffix = "signed.gitconfig";
      contents = {
        commit.gpgSign = true;
        tag.gpgSign = true;
      };
    }) signedRepoDirs;
    # SSH commit signing through 1Password, with this Mac's own device key -
    # the same path on every Mac, like home/.ssh/config. Off by default:
    # only the folders in signedRepoDirs above turn it on.
    signing = {
      format = "ssh";
      signer = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
      key = "~/.ssh/device_ed25519.pub";
      signByDefault = false;
    };
  };

  # Edit-in-place: the real file stays in my repo, ~/.config just points at it.
  home.file.".config/ghostty".source =
    config.lib.file.mkOutOfStoreSymlink "${checkout}/home/.config/ghostty";
  # Only the client config is linked; keys, known_hosts and the private hosts in the
  # untracked ~/.ssh/config.local stay local, never created or touched by activation.
  # Hosts use Tailscale MagicDNS names, so no tailnet address lands in this public repo.
  home.file.".ssh/config".source =
    config.lib.file.mkOutOfStoreSymlink "${checkout}/home/.ssh/config";
}
