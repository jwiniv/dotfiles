# The shell and tools every Mac set up from this repo shares: zsh and its
# aliases, the starship prompt, Neovim and its config, the command-line
# packages, the pinned npm agent CLIs, git's machine-independent settings, and
# the agent configs with their start-up hooks.
#
# A Home Manager module, exported as `homeModules.shell` and wrapped for a
# nix-darwin flake as `darwinModules.shell` (see flake.nix). It names no user
# and no home folder: every path comes from `config.home.homeDirectory`, so the
# importing machine decides both. What only the MacBook has - 1Password SSH and
# commit signing, Ghostty, the fonts, the App Store tool - is in home.nix.
{ config, lib, pkgs, ... }:

let
  cfg = config.dotfiles.shell;
  home = config.home.homeDirectory;

  # A config file from this repo's home/ folder. With a checkout, the target is
  # a link into it, so editing the repo file is editing the live config. Without
  # one it is the copy pinned with the revision of this flake the importer locked.
  repoFile = rel:
    if cfg.checkout != null
    then config.lib.file.mkOutOfStoreSymlink "${cfg.checkout}/home/${rel}"
    else ../home + "/${rel}";

  # Files a program rewrites itself, which therefore cannot be a read-only link
  # into the Nix store: lazy.nvim rewrites its lock file after every plugin
  # install, and Claude Code writes its user settings. Without a checkout, each
  # switch puts a writable copy of the pinned file in place instead.
  writableCopies = {
    ".config/nvim/lazy-lock.json" = ../home/.config/nvim/lazy-lock.json;
    ".claude/settings.json" = ../home/.claude/settings.json;
  };

  # npm's global prefix. The Nix node's own prefix is a read-only store path, so
  # `npm install -g` needs somewhere writable. Putting it here - and NOT in
  # /opt/homebrew, which is where a Homebrew node would put it - is what keeps
  # these CLIs out of reach of `homebrew.onActivation.cleanup = "zap"`.
  npmPrefix = "${home}/.npm-global";

  # Agent CLIs published on npm but absent from nixpkgs. Pinned on purpose:
  # unpinned, a routine `./rebuild.sh` could silently change tool versions.
  # Bump a version here, then run ./rebuild.sh. Each package must install a command
  # of its own name: lib/npm-globals.sh reinstalls any whose command is missing.
  npmGlobals = {
    "gh-axi" = "0.1.53";
    "chrome-devtools-axi" = "0.1.46";
    "lavish-axi" = "0.1.100";
    "tasks-axi" = "0.2.6";
    "quota-axi" = "0.1.70";
    "gnhf" = "0.1.53";
    "backpass" = "0.1.46";
    "acpx" = "0.23.0";
  };
  npmSpecs = lib.concatStringsSep " " (
    lib.mapAttrsToList (name: version: "${name}@${version}") npmGlobals
  );
in

{
  options.dotfiles.shell.checkout = lib.mkOption {
    type = lib.types.nullOr (lib.types.strMatching "/.*");
    default = null;
    example = "/Users/me/.dotfiles";
    description = ''
      Absolute path of a clone of this repo on the machine. When set, the
      config files under its home/ folder are linked from that clone, so they
      can be edited in place. When null, they come from the flake revision the
      importing flake locked, and the two files programs rewrite themselves
      (lazy.nvim's lock file and Claude Code's settings) are copied in writable
      on every switch.
    '';
  };

  config = lib.mkMerge [
    {
      home.packages = with pkgs; [
        # cli i use constantly
        ripgrep   # fast search
        fd        # fast find
        fzf       # fuzzy finder
        jq        # json on the command line
        lazygit
        neovim
        # Node itself, so it is declared and pinned by flake.lock rather than left
        # to Homebrew, where `cleanup = "zap"` would delete it on the next switch.
        nodejs_26
        # Python the same way: pinned by flake.lock, ahead of /usr/local/bin and
        # Apple's /usr/bin on PATH. Homebrew comes first there, but nothing declared
        # in configuration-darwin.nix brings a Homebrew python3, so this one wins.
        # No packages bundled - use `python3 -m venv`.
        python3
      ];
      home.sessionVariables.EDITOR = "nvim";

      # Node resolves TLS roots through OpenSSL's default store. The Nix node finds
      # /etc/ssl/certs/ca-certificates.crt on its own, but a Homebrew-linked node
      # looks in /opt/homebrew/etc/openssl@3, which is empty on this machine - so
      # every HTTPS request from such a node dies with UNABLE_TO_GET_ISSUER_CERT_LOCALLY,
      # npm installs included. Pointing every Node at the bundle nix-darwin already
      # manages (security.pki.installCACerts) removes that whole failure mode.
      home.sessionVariables.NODE_EXTRA_CA_CERTS = "/etc/ssl/certs/ca-certificates.crt";

      home.sessionVariables.NPM_CONFIG_PREFIX = npmPrefix;
      home.sessionPath = [
        "${npmPrefix}/bin"
        # `no-mistakes` ships its own binary here; see README for the one-time install.
        "${home}/.no-mistakes/bin"
      ];

      # The npm CLIs above are not in nixpkgs, so Home Manager installs them into the
      # writable prefix instead. The logic lives in lib/npm-globals.sh - a real script,
      # so tests/npm-globals.test.sh can execute it - and the pinned versions are passed
      # in, so npmGlobals above stays the single source of truth. What it skips, and
      # what it does when an install fails, is the contract at the top of that script.
      home.activation.agentNpmCLIs = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        # DRY_RUN reaches activation from the caller's environment, already exported,
        # so this is a no-op today. It is here so that a Home Manager which set it as
        # a plain shell variable could not silently turn a dry run into real installs
        # in the child. Exporting only when it is set keeps the script's
        # `set, even if empty` test meaning exactly what it did inline.
        if [ -n "''${DRY_RUN+x}" ]; then export DRY_RUN; fi

        ${pkgs.bash}/bin/bash ${../lib/npm-globals.sh} \
          "${pkgs.nodejs_26}/bin" "${npmPrefix}" ${npmSpecs}
      '';

      programs.zsh = {
        enable = true;
        autosuggestion.enable = true;      # ghost text from history
        syntaxHighlighting = {
          enable = true;
          # Arguments and options in cyan and the command word plain, the way fish
          # highlights a command line. zsh-syntax-highlighting styles plain
          # arguments as `default`, existing paths as `path`, and options by their
          # own names.
          styles = {
            default = "fg=cyan";
            path = "fg=cyan,underline";
            single-hyphen-option = "fg=cyan";
            double-hyphen-option = "fg=cyan";
            command = "none";
            builtin = "none";
            alias = "none";
            function = "none";
            precommand = "none";
          };
        };
        # Order 1050: after the init lines integrations add at the default 1000
        # (starship's prompt among them), so ~/.zshrc.local can override them,
        # and before the aliases Home Manager writes at 1100. Without it, a
        # module's own lines would land before the integrations' instead.
        initContent = lib.mkOrder 1050 ''
          bindkey '^f' autosuggest-accept
          # Machine-specific overrides (work laptops); untracked, absent is fine.
          [[ -f ~/.zshrc.local ]] && source ~/.zshrc.local
        '';
        shellAliases = {
          ".." = "cd ..";
          "add" = "git add .";
          "push" = "git push";
          "pull" = "git pull";
          "m" = "git switch main";
          "cc" = "claude --dangerously-skip-permissions";
          "co" = "codex --sandbox workspace-write --ask-for-approval on-request";
          "cx" = "codex --dangerously-bypass-approvals-and-sandbox";
        };
      };

      # A one-line powerline prompt in the terminal's own colors: the OS logo, a path
      # segment, a git segment with the branch name (the short commit hash on a
      # detached HEAD), an exit-status segment after a failed command, and the date
      # and time on the right. The palette is ANSI color names, never hex, so each
      # terminal (Ghostty, Rex) draws the prompt in whatever theme it has selected.
      # Each segment after the first opens with an arrow drawn in the previous
      # segment's background (`prev_bg`), and the format ends on one more, so the
      # closing arrow always takes the color of whichever segment came last.
      # Nerd Font glyphs (Ghostty has them built in): the solid powerline arrow U+E0B0,
      # the branch U+E0A0, the Apple logo U+F179, the Ubuntu logo U+F31B, the lock
      # U+F023 and the close mark U+F00D.
      programs.starship = {
        enable = true;
        settings = let
          arrow = "";
          # Nix strings have no \u escape; JSON does, and an editor cannot drop it.
          glyph = code: builtins.fromJSON ''"\u${code}"'';
        in {
          add_newline = false;
          format = "$os$directory$git_branch$git_commit$status[${arrow}](fg:prev_bg) ";
          right_format = "$time";
          palette = "terminal";
          palettes.terminal = {
            text = "black";         # color 0, on the path, git and status segments
            os = "bright-black";    # color 8
            logo = "bright-white";  # color 15
            seg = "blue";           # color 4
            git = "bright-green";   # color 10
            err = "red";            # color 1
            clock = "bright-blue";  # color 12
          };
          os = {
            disabled = false;
            # Only these two are set; other systems keep starship's default symbol.
            symbols = {
              Macos = glyph "f179";
              Ubuntu = glyph "f31b";
            };
            style = "fg:logo bg:os";
            format = "[ $symbol ]($style)";
          };
          directory = {
            # ~/Developer/superlogical/rex-docs shows as ~/D/s/rex-docs.
            truncation_length = 1;
            fish_style_pwd_dir_length = 1;
            # Keep the full path inside a repo too, not just the repo name.
            truncate_to_repo = false;
            style = "bold fg:text bg:seg";
            format = "[${arrow}](fg:prev_bg bg:seg)[ $path ]($style)[$read_only]($read_only_style)";
            read_only = " ";
            read_only_style = "fg:text bg:seg";
          };
          # Exactly one of the next two shows: the branch name, or the commit hash
          # on a detached HEAD, where there is no branch.
          git_branch = {
            only_attached = true;
            symbol = glyph "e0a0";
            style = "fg:text bg:git";
            format = "([${arrow}](fg:prev_bg bg:git)[ $symbol $branch ]($style))";
          };
          git_commit = {
            only_detached = true;
            tag_disabled = true;
            commit_hash_length = 7;
            style = "fg:text bg:git";
            format = "([${arrow}](fg:prev_bg bg:git)[ ➦ $hash ]($style))";
          };
          status = {
            disabled = false;
            symbol = "";
            style = "bold fg:text bg:err";
            format = "[${arrow}](fg:prev_bg bg:err)[ $symbol $status ]($style)";
          };
          time = {
            disabled = false;
            time_format = "%a %b %d %H:%M:%S %Y";
            style = "fg:clock";
            format = "[$time]($style)";
          };
        };
      };

      programs.git = {
        enable = true;
        # No name or email here on purpose: an identity in this tracked file would
        # follow every clone and fork of this repo. It lives in the untracked
        # ~/.gitconfig.local instead, which bootstrap.sh prompts for and this
        # include pulls in - the same file a work machine uses for its overrides.
        # mkAfter keeps it after any include another module adds, such as the
        # signing ones in home.nix, so a machine-local setting there still has the
        # final word.
        includes = lib.mkAfter [ { path = "~/.gitconfig.local"; } ];
        # Global ignores, written to ~/.config/git/ignore. Claude Code's per-project
        # local settings are machine-specific and belong in no repository.
        ignores = [ "**/.claude/settings.local.json" ];
        # gh's git credential helper, declared here because ~/.config/git/config
        # is a read-only store link that `gh auth login` cannot write on a fresh
        # Mac. gh recognizes a `!.../gh auth git-credential` helper as its own and
        # leaves it alone. The empty first entry clears any helper set earlier.
        # It names Homebrew's gh, which the importing machine has to install.
        settings.credential = lib.genAttrs [ "https://github.com" "https://gist.github.com" ] (_: {
          helper = [ "" "!/opt/homebrew/bin/gh auth git-credential" ];
        });
      };

      # gnhf ships its agent skill inside the npm package. Link Claude Code's skill
      # straight to the copy agentNpmCLIs installs, so bumping the gnhf pin in
      # npmGlobals updates the skill with it - no second copy to drift. Only this one
      # skill directory is linked; everything else in ~/.claude/skills stays local.
      # The link dangles until the first install lands, which the same switch does.
      home.file.".claude/skills/gnhf".source =
        config.lib.file.mkOutOfStoreSymlink "${npmPrefix}/lib/node_modules/gnhf/skills/gnhf";

      home.file.".claude/CLAUDE.md".source = repoFile "AGENTS.md";
      home.file.".codex/AGENTS.md".source = repoFile "AGENTS.md";
      home.file.".config/opencode/AGENTS.md".source = repoFile "AGENTS.md";

      # The axi SessionStart hooks for Codex and opencode, committed for the same
      # reason as the ones in home/.claude/settings.json: each tool generates them
      # with `<tool> setup hooks`, and a fresh machine should get them without
      # running anything. The Codex file also carries the hook the Rex app writes,
      # as home/.claude/settings.json does. Only the hook files are linked, one by
      # one, so anything else written into ~/.codex or ~/.config/opencode/plugins
      # stays local.
      # ~/.codex/config.toml is one of those: Codex writes project trust entries with
      # absolute paths into it.
      home.file.".codex/hooks.json".source = repoFile ".codex/hooks.json";
      home.file.".config/opencode/plugins/axi-gh-axi.js".source =
        repoFile ".config/opencode/plugins/axi-gh-axi.js";
      home.file.".config/opencode/plugins/axi-chrome-devtools-axi.js".source =
        repoFile ".config/opencode/plugins/axi-chrome-devtools-axi.js";
      home.file.".config/opencode/plugins/axi-lavish-axi.js".source =
        repoFile ".config/opencode/plugins/axi-lavish-axi.js";
    }

    # Edit-in-place: the real files stay in the checkout, and the home folder
    # just points at them.
    (lib.mkIf (cfg.checkout != null) {
      home.file.".config/nvim".source = repoFile ".config/nvim";
      home.file.".claude/settings.json".source = repoFile ".claude/settings.json";
    })

    # No checkout: ~/.config/nvim is a real folder, so lazy.nvim can write its
    # lock file beside the read-only links to the pinned config.
    (lib.mkIf (cfg.checkout == null) {
      home.file.".config/nvim/init.lua".source = repoFile ".config/nvim/init.lua";
      home.file.".config/nvim/lua".source = repoFile ".config/nvim/lua";

      # After linkGeneration, which creates ~/.config/nvim and removes any link
      # an earlier generation left at these paths. A change made in place lasts
      # until the next switch, which puts the pinned copy back. The file it
      # replaces is kept beside it as <file>.dotfiles-backup, overwriting any
      # earlier backup, so only the most recently replaced version survives: a
      # change made by hand belongs in this repo, or has to be copied out of
      # the backup, before the next switch.
      home.activation.dotfilesWritableCopies = lib.hm.dag.entryAfter [ "linkGeneration" ] (
        lib.concatStrings (lib.mapAttrsToList (rel: src:
          let
            dst = lib.escapeShellArg "${home}/${rel}";
            backup = lib.escapeShellArg "${home}/${rel}.dotfiles-backup";
          in ''
            if [ -L ${dst} ] || [ ! -e ${dst} ] || ! ${pkgs.diffutils}/bin/cmp -s ${src} ${dst}; then
              if [ -f ${dst} ] && [ ! -L ${dst} ]; then
                run mv ${dst} ${backup}
              fi
              run mkdir -p ${lib.escapeShellArg (dirOf "${home}/${rel}")}
              run rm -f ${dst}
              run ${pkgs.coreutils}/bin/install -m 0644 ${src} ${dst}
            elif [ -O ${dst} ] && [ ! -w ${dst} ]; then
              # The pinned bytes, but read-only: the program that rewrites the
              # file could not. Only the mode is wrong, so the backup of the
              # last change stays where it is.
              run chmod u+w ${dst}
            fi
          '') writableCopies)
      );
    })
  ];
}
