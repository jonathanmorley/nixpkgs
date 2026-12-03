{
  darwin,
  gitignore,
  home-manager,
  homebrew-cask,
  homebrew-core,
  homebrew-orca,
  nix-homebrew,
  nixpkgs,
  nixpkgs-unstable,
  oktaws,
}: {
  system ? "aarch64-darwin",
  specialArgs,
  extraDarwinModules ? [],
  extraHomeModules ? [],
  ...
}: let
  extendedSpecialArgs =
    specialArgs
    // {
      inherit gitignore;
      opencodeModel = specialArgs.opencodeModel or "opencode/big-pickle";
    };
in
  darwin.lib.darwinSystem {
    inherit system;
    specialArgs = extendedSpecialArgs;
    modules =
      [
        nix-homebrew.darwinModules.nix-homebrew
        ({...}: {
          nix-homebrew = {
            enable = true;
            user = extendedSpecialArgs.username;
            taps = {
              "homebrew/homebrew-core" = homebrew-core;
              "homebrew/homebrew-cask" = homebrew-cask;
              # nix-homebrew names each tap's directory after this key, and
              # Homebrew looks for third-party taps under `homebrew-<repo>`
              # (see "Declarative Taps" in its README). The cask is still
              # `stablyai/orca/orca`.
              "stablyai/homebrew-orca" = homebrew-orca;
            };
            mutableTaps = false;
          };
        })
        ../modules/options.nix
        ../modules/darwin.nix
        ../modules/ai/darwin.nix
        ../modules/secrets/bitwarden.darwin.nix
        ../modules/secrets/1password.darwin.nix
        {
          system.stateVersion = extendedSpecialArgs.stateVersions.darwin;
          system.primaryUser = extendedSpecialArgs.username;

          jm.profiles = extendedSpecialArgs.profiles or [];
          jm.sshProvider = extendedSpecialArgs.sshProvider or null;
          jm.sshKeys = extendedSpecialArgs.sshKeys or {};
          jm.opencodeModel = extendedSpecialArgs.opencodeModel;
        }
        home-manager.darwinModules.home-manager
        {
          nixpkgs = {
            config.allowUnfree = true;
            config.allowUnsupportedSystem = true;
            overlays = [
              (_final: prev: {
                # Custom packages
                # fnox from nixpkgs rather than its flake, which evaluates
                # with a deprecation warning and misses the binary cache.
                fnox = nixpkgs-unstable.legacyPackages.${prev.stdenv.hostPlatform.system}.fnox;
                oktaws = oktaws.packages.${prev.stdenv.hostPlatform.system}.default;
                # opencode (v2 CLI) is not in nixpkgs yet (nixpkgs tracks the
                # v1 Go binary); package the official @opencode/cli release
                # binary (see pkgs/opencode).
                opencode = prev.callPackage ../pkgs/opencode {};
                # OpenChamber Desktop is not in nixpkgs; package the official
                # GitHub release .app bundle (see pkgs/openchamber-desktop).
                openchamber-desktop = prev.callPackage ../pkgs/openchamber-desktop {};
                trajectory = prev.callPackage ../pkgs/trajectory {};
                windscribe = prev.callPackage ../pkgs/windscribe {};
              })
            ];
          };
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            extraSpecialArgs = extendedSpecialArgs;
            users.${extendedSpecialArgs.username} = {
              imports =
                [
                  ../modules/home.nix
                  ../modules/ai/home.nix
                  ../modules/ai/trajectory.nix
                  ../modules/docker/home.nix
                  ../modules/git/home.nix
                  ../modules/vscode/home.nix
                  ../modules/secrets/fnox.home.nix
                ]
                ++ nixpkgs.lib.optional (builtins.elem "personal" extendedSpecialArgs.profiles) ../modules/personal/home.nix
                ++ extraHomeModules;
              home = {
                username = extendedSpecialArgs.username;
                homeDirectory = nixpkgs.lib.mkForce "/Users/${extendedSpecialArgs.username}";
                stateVersion = extendedSpecialArgs.stateVersions.homeManager;
              };
            };
          };
        }
      ]
      ++ nixpkgs.lib.optional (builtins.elem "personal" extendedSpecialArgs.profiles) ../modules/personal/darwin.nix
      ++ extraDarwinModules;
  }
