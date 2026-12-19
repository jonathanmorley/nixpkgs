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
}: {
  system ? "aarch64-darwin",
  specialArgs,
  extraDarwinModules ? [],
  extraHomeModules ? [],
  ...
}: let
  extendedSpecialArgs = specialArgs // {inherit gitignore;};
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
                # The stable pin's opencode is an old V1; unstable carries V2.
                opencode = nixpkgs-unstable.legacyPackages.${prev.stdenv.hostPlatform.system}.opencode;
                # Release binary (pkgs/oktaws), not the crane source build
                # from oktaws' own flake: no Rust compile in CI/feedback loop.
                oktaws = prev.callPackage ../pkgs/oktaws {};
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
