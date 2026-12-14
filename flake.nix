{
  description = "dotfiles";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager/release-26.05";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
  };

  outputs = { self, nix-darwin, nix-homebrew, home-manager, ... }:
    let
      user = "jwiv";
      # Machine name. bootstrap.sh can rewrite this line for you.
      # The flake output name below ("mac") is a stable config identifier and
      # deliberately does not follow the machine name.
      hostName = "mbp";
    in
    {
      # The shell and tools every Mac shares (modules/shell.nix), for another
      # flake to import at a revision it locks. Neither names a user: the
      # importing config says whose home they go in. README.md, "Sharing the
      # shell with another Mac", covers what is in them and what is not.
      #
      # homeModules.shell is the Home Manager module itself, for a flake that
      # already runs Home Manager.
      homeModules.shell = ./modules/shell.nix;

      # darwinModules.shell is the same module for a nix-darwin flake: it brings
      # in this flake's Home Manager and applies the module to the account named
      # by `dotfiles.shell.user`, whose home folder Home Manager reads from
      # users.users - /Users/<name> unless the importing config says otherwise.
      darwinModules.shell = { config, lib, ... }:
        let user = config.dotfiles.shell.user; in {
          imports = [ home-manager.darwinModules.home-manager ];
          options.dotfiles.shell.user = lib.mkOption {
            type = lib.types.str;
            example = "admin";
            description = "The account whose home folder gets the shared shell.";
          };
          config = {
            users.users.${user}.home = lib.mkDefault "/Users/${user}";
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              users.${user}.imports = [ self.homeModules.shell ];
            };
          };
        };

      darwinConfigurations."mac" = nix-darwin.lib.darwinSystem {
        specialArgs = { inherit user hostName; };
        modules = [
          ./configuration-darwin.nix
          nix-homebrew.darwinModules.nix-homebrew
          self.darwinModules.shell
          {
            dotfiles.shell.user = user;
            home-manager.extraSpecialArgs = { inherit user; };
            home-manager.users.${user} = import ./home.nix;
          }
        ];
      };
    };
}
