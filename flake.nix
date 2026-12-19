{
  description = "Jonathan's Configurations";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-26.05-darwin";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixpkgs-unstable";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    oktaws = {
      url = "github:jonathanmorley/oktaws/v0.24.0";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.treefmt-nix.follows = "treefmt-nix";
    };
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    git-hooks-nix = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    gitignore = {
      url = "github:github/gitignore";
      flake = false;
    };

    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    homebrew-core = {
      url = "github:homebrew/homebrew-core";
      flake = false;
    };
    homebrew-cask = {
      url = "github:homebrew/homebrew-cask";
      flake = false;
    };
    # Orca's tap (cask `stablyai/orca/orca`), for nix-homebrew.
    homebrew-orca = {
      url = "github:stablyai/homebrew-orca";
      flake = false;
    };
  };

  outputs = inputs @ {
    self,
    nixpkgs,
    home-manager,
    darwin,
    oktaws,
    flake-parts,
    gitignore,
    ...
  }: let
    mkDarwinSystem = import ./lib/mkDarwinSystem.nix {
      inherit darwin home-manager nixpkgs oktaws gitignore;
      inherit (inputs) nixpkgs-unstable nix-homebrew homebrew-core homebrew-cask homebrew-orca;
    };

    stateVersions = {
      darwin = 7;
      homeManager = "26.05";
    };

    keys = {
      personal = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBJbG+RkEeZ8WakJorykKKRPsJ1Su2c8Up/clPmuSqew";
    };
  in
    flake-parts.lib.mkFlake {inherit inputs;} {
      imports = [
        ./treefmt.nix
        inputs.git-hooks-nix.flakeModule
      ];
      systems = [
        # Apple Silicon only; Nixpkgs 26.11 (current unstable) dropped
        # x86_64-darwin support, and the Intel `smoke` iMac config is retired.
        "aarch64-darwin"
        # kept for CI format check (ubuntu-latest runner)
        "x86_64-linux"
      ];

      perSystem = {
        config,
        pkgs,
        ...
      }: let
        mkModuleEval = let
          inherit (pkgs) lib;
          evalDefault = lib.evalModules {
            modules = [./modules/options.nix];
          };
          cfgDefault = evalDefault.config.jm;
        in
          assert cfgDefault.profiles == [];
          assert cfgDefault.sshProvider == null;
          assert cfgDefault.sshKeys == {};
            pkgs.runCommand "module-eval" {} "touch $out";
      in {
        checks = {
          trajectory = pkgs.runCommand "trajectory-tests" {} ''
            cd ${self}
            ${./tests/trajectory.sh}
            touch "$out"
          '';
          # The preferInstalled launcher, with a fake Nix binary as its fallback.
          trajectory-launcher = let
            fakeTrajectory = pkgs.writeShellScriptBin "trajectory" ''
              printf '%s\n' nix "$@" >"$RAN"
              exit "''${FAKE_EXIT:-0}"
            '';
          in
            pkgs.runCommand "trajectory-launcher-tests" {} ''
              ${pkgs.bash}/bin/bash ${./tests/trajectory-launcher.sh} ${pkgs.callPackage ./pkgs/trajectory/launcher.nix {trajectory = fakeTrajectory;}}/bin/trajectory
              touch "$out"
            '';
          # The launcher's selector and trajectory-select, with a fake Nix
          # binary that also records the environment it was given. The ports
          # are ones nothing listens on (the darwin sandbox shares the network).
          # It runs without selector.user and with one.
          trajectory-selector = let
            fakeTrajectory = pkgs.writeShellScriptBin "trajectory" ''
              {
                printf '%s\n' nix "$@"
                printf 'home=%s\n' "''${TRAJECTORY_HOME-unset}"
                printf 'port=%s\n' "''${TRAJECTORY_PORT-unset}"
                printf 'asset=%s\n' "''${TRAJECTORY_DISABLE_RUNTIME_ASSET_RECONCILE-unset}"
                printf 'startup=%s\n' "''${TRAJECTORY_DISABLE_STARTUP_RECONCILE-unset}"
                printf 'watchers=%s\n' "''${TRAJECTORY_DISABLE_CLIENT_WATCHERS-unset}"
                printf 'capture=%s\n' "''${TRAJECTORY_CAPTURE_URL-unset}"
                printf 'binary=%s\n' "''${TRAJECTORY_BINARY-unset}"
                printf 'other=%s\n' "''${TRAJECTORY_OTHER-unset}"
                printf 'disabled=%s\n' "''${TRAJECTORY_DISABLED-unset}"
                printf 'keychain=%s\n' "''${TRAJECTORY_DISABLE_KEYCHAIN-unset}"
                printf 'user=%s\n' "''${TRAJECTORY_USER-unset}"
              } >"$RAN"
              exit "''${FAKE_EXIT:-0}"
            '';
            launcher = extra:
              pkgs.callPackage ./pkgs/trajectory/launcher.nix {
                trajectory = fakeTrajectory;
                selector =
                  {
                    file = ".config/trajectory/active";
                    home = "/nix-home/trajectory";
                    port = 2;
                    installedPort = 3;
                  }
                  // extra;
              };
            # Survives the launcher only if it is quoted there. `\\n` in Nix is
            # a backslash and an n, not a newline.
            user = "j'morley \"x\" $(exit 9) `exit 9` \\n";
            withoutUser = launcher {};
            withUser = launcher {inherit user;};
          in
            pkgs.runCommand "trajectory-selector-tests" {} ''
              mkdir without with
              (cd without && ${pkgs.bash}/bin/bash ${./tests/trajectory-selector.sh} ${withoutUser}/bin/trajectory ${withoutUser}/bin/trajectory-select /nix-home/trajectory 2 3)
              (cd with && ${pkgs.bash}/bin/bash ${./tests/trajectory-selector.sh} ${withUser}/bin/trajectory ${withUser}/bin/trajectory-select /nix-home/trajectory 2 3 ${pkgs.lib.escapeShellArg user})
              touch "$out"
            '';
          # services.trajectory's home, config files and selector, evaluated
          # as Home Manager configurations. A valid selector setup must write
          # its config into its own home and put the selector launcher on
          # PATH; every combination that would share state or clients with
          # the other install must fail an assertion.
          trajectory-module = let
            inherit (pkgs) lib;
            homeDirectory = "/Users/test";
            # Home Manager's module set evaluated without homeManagerConfiguration's
            # assertion check, which throws, so the tests can read the failures.
            hmLib = import "${home-manager}/modules/lib/stdlib-extended.nix" lib;
            hm = settings:
              (hmLib.evalModules {
                class = "homeManager";
                specialArgs.modulesPath = "${home-manager}/modules";
                modules =
                  import "${home-manager}/modules/modules.nix" {
                    inherit pkgs;
                    lib = hmLib;
                    check = true;
                  }
                  ++ [
                    ./modules/ai/trajectory.nix
                    {
                      home = {
                        username = "test";
                        inherit homeDirectory;
                        stateVersion = "26.05";
                      };
                      services.trajectory = {package = pkgs.callPackage ./pkgs/trajectory {};} // settings;
                    }
                  ];
              }).config;
            failed = config: map (a: a.message) (lib.filter (a: !a.assertion) config.assertions);
            fails = text: settings: builtins.any (lib.hasInfix text) (failed (hm settings));
            selector = {
              enable = true;
              home = "${homeDirectory}/.local/share/trajectory";
              server.port = 19300;
              serve.enable = false;
              selector.enable = true;
              auth.mode = "managed_keychain";
              export.ml_app = "test-app";
              managedDefaults.required_destinations = [
                {
                  name = "test";
                  type = "dd_llmobs";
                  api_key_ref = "test-key-ref";
                }
              ];
            };
            withSelector = hm selector;
            plain = hm {enable = true;};
            # Home Manager adds files of its own; only Trajectory's count.
            files = config: lib.filter (lib.hasInfix "trajectory") (builtins.attrNames config.home.file);
            launcherOf = config: lib.findFirst (p: (p.name or "") == "trajectory-launcher") null config.home.packages;
            launcher = launcherOf withSelector;
          in
            assert failed withSelector == [];
            assert builtins.elem ".local/share/trajectory/config.yaml" (files withSelector);
            assert builtins.elem ".local/share/trajectory/config.defaults.yaml" (files withSelector);
            assert !(builtins.any (lib.hasPrefix ".trajectory/") (files withSelector));
            assert withSelector.launchd.agents == {};
            assert launcher != null;
            assert launcher.selector
            == {
              file = ".config/trajectory/active";
              home = "${homeDirectory}/.local/share/trajectory";
              port = 19300;
              installedPort = 19222;
              user = "";
            };
            # identity.user reaches the launcher, and only the selector uses it.
            assert failed (hm (lib.recursiveUpdate selector {identity.user = "jmorley";})) == [];
            assert (launcherOf (hm (lib.recursiveUpdate selector {identity.user = "jmorley";}))).selector.user == "jmorley";
            assert fails "identity.user" {
              enable = true;
              identity.user = "jmorley";
            };
            # Without the new options nothing changes.
            assert failed plain == [];
            assert files plain == [".trajectory/config.yaml"];
            assert !(builtins.any (p: (p.name or "") == "trajectory-launcher") plain.home.packages);
            # Refused: anything that would share state or clients.
            assert fails "serve.enable" (lib.recursiveUpdate selector {serve.enable = true;});
            assert fails "view.enable" (lib.recursiveUpdate selector {view.enable = true;});
            assert fails "clients" (lib.recursiveUpdate selector {clients = ["cc"];});
            assert fails "home" (lib.recursiveUpdate selector {home = "${homeDirectory}/.trajectory";});
            assert fails "port" (lib.recursiveUpdate selector {server.port = 19222;});
            assert fails "home" (lib.recursiveUpdate selector {home = "/var/trajectory";});
            assert fails "selector.file" (lib.recursiveUpdate selector {selector.file = "/etc/trajectory-active";});
            assert fails "home" {
              enable = true;
              home = "${homeDirectory}/elsewhere";
            };
            # Paths that only look different from the installed home, or are
            # inside it, or aren't in normal form.
            assert builtins.all (home: fails "home" (lib.recursiveUpdate selector {inherit home;})) [
              "${homeDirectory}/.trajectory/"
              "${homeDirectory}/.trajectory/nix"
              # The same directory on a case-insensitive file system.
              "${homeDirectory}/.Trajectory"
              "${homeDirectory}/.TRAJECTORY/nix"
              "${homeDirectory}/x/../.trajectory"
              "${homeDirectory}/x/.."
              "${homeDirectory}/./trajectory"
              "${homeDirectory}//trajectory"
              "${homeDirectory}/trajectory/"
              "${homeDirectory}/"
            ];
            assert builtins.all (file: fails "selector.file" (lib.recursiveUpdate selector {selector.file = file;})) [
              "${homeDirectory}/.config/../active"
              "${homeDirectory}/.config//active"
              "${homeDirectory}/.config/trajectory/"
            ];
            # Both values are pasted into single-quoted shell literals, so the
            # launcher accepts only a safe character set.
            assert builtins.all (s:
              !(builtins.tryEval
                (pkgs.callPackage ./pkgs/trajectory/launcher.nix {
                  trajectory = pkgs.hello;
                  selector =
                    {
                      installedPort = 3;
                      port = 2;
                    }
                    // s;
                }).drvPath).success) [
              {
                file = "a'b";
                home = "/h";
              }
              {
                file = "a b";
                home = "/h";
              }
              {
                file = "a";
                home = "/h'$(x)";
              }
              {
                file = "a";
                home = "/h\nx";
              }
            ];
              pkgs.runCommand "trajectory-module-tests" {nativeBuildInputs = [pkgs.yq-go];} ''
                check() { [ "$(yq "$2" "$1")" = "$3" ] || { echo "FAIL: $1 $2: $(yq "$2" "$1"), want $3" >&2; exit 1; }; }
                config=${withSelector.home.file.".local/share/trajectory/config.yaml".source}
                defaults=${withSelector.home.file.".local/share/trajectory/config.defaults.yaml".source}
                check "$config" .auth.mode managed_keychain
                check "$config" .server.port 19300
                check "$config" .export.ml_app test-app
                check "$defaults" '.required_destinations[0].type' dd_llmobs
                check "$defaults" '.required_destinations[0].api_key_ref' test-key-ref
                check ${plain.home.file.".trajectory/config.yaml".source} '.auth | length' 0
                touch "$out"
              '';
          # The selector's nix mode relies on these undocumented variables to
          # keep a second install from rewriting shared client integrations.
          # A Trajectory bump that drops one must fail here, not in a home.
          trajectory-reconcile-variables = let
            trajectory = pkgs.callPackage ./pkgs/trajectory {};
          in
            pkgs.runCommand "trajectory-reconcile-variables" {} ''
              for name in TRAJECTORY_DISABLE_RUNTIME_ASSET_RECONCILE TRAJECTORY_DISABLE_STARTUP_RECONCILE TRAJECTORY_DISABLE_CLIENT_WATCHERS; do
                grep -aqF "$name" ${trajectory}/libexec/trajectory || { echo "FAIL: Trajectory ${trajectory.version} no longer reads $name" >&2; exit 1; }
              done
              touch "$out"
            '';
          # With the selector on, the shared configuration must not reach the
          # package except through the launcher: anything else would run
          # Trajectory outside the selection.
          trajectory-selector-wiring = let
            inherit (pkgs) lib;
            system = self.darwinConfigurations.gha-aarch64-darwin.extendModules {
              modules = [
                {
                  home-manager.users.runner.services.trajectory = {
                    selector.enable = true;
                    home = "/Users/runner/.local/share/trajectory";
                    server.port = 19300;
                    serve.enable = false;
                    clients = lib.mkForce [];
                  };
                }
              ];
            };
            home = system.config.home-manager.users.runner;
            package = home.services.trajectory.package;
            mentions = value: lib.hasInfix (builtins.unsafeDiscardStringContext package.outPath) (builtins.unsafeDiscardStringContext (builtins.toJSON value));
            launchers = lib.filter (p: (p.name or "") == "trajectory-launcher") home.home.packages;
          in
            assert builtins.length launchers == 1;
            assert (builtins.head launchers).selector.port == 19300;
            assert !(builtins.any (p: (p.pname or "") == "trajectory") home.home.packages);
            assert !(builtins.any (p: (p.pname or "") == "trajectory") system.config.environment.systemPackages);
            assert !(builtins.any (lib.hasInfix "trajectory") (builtins.attrNames home.launchd.agents));
            assert !(builtins.any (lib.hasInfix "trajectory") (builtins.attrNames home.home.activation));
            assert !(mentions (map (f: f.source) (builtins.attrValues home.home.file)));
              pkgs.runCommand "trajectory-selector-wiring" {} "touch $out";
          vscode-update-mode = pkgs.runCommand "vscode-update-mode-tests" {} ''
            ${./tests/vscode-update-mode.sh} ${pkgs.callPackage ./pkgs/vscode-update-mode {}}/bin/vscode-update-mode
            touch "$out"
          '';
          # Settings are set through programs.vscode when it writes settings.json,
          # and by the activation step otherwise, never both.
          vscode-update-mode-hm = let
            inherit (pkgs) lib;
            # programs.vscode.profiles.<name>.mutableUserSettings is only in newer
            # Home Manager; declare it for the pinned one.
            hmHasMutableSettings =
              lib.hasInfix "mutableUserSettings"
              (builtins.readFile "${inputs.home-manager}/modules/programs/vscode/mkVscodeModule.nix");
            mutableSettingsOption = lib.optional (!hmHasMutableSettings) {
              options.programs.vscode.profiles = lib.mkOption {
                type = lib.types.attrsOf (lib.types.submodule {
                  options.mutableUserSettings = lib.mkEnableOption "writable settings.json";
                });
              };
            };
            # The CI host's Home Manager with `module`, and with or without
            # modules/vscode/home.nix.
            hmWith = withModule: module:
              (self.darwinConfigurations.gha-aarch64-darwin.extendModules {
                modules = [
                  {
                    home-manager.users.runner = {
                      imports = [module] ++ mutableSettingsOption;
                      disabledModules = lib.optional (!withModule) ./modules/vscode/home.nix;
                    };
                  }
                ];
              }).config.home-manager.users.runner;
            settingsPath = "/Users/runner/Library/Application Support/Code/User/settings.json";
            activates = hm: hm.home.activation ? vscodeUpdateMode;
            writes = hm: hm.home.file ? ${settingsPath};
            warns = hm: lib.any (lib.hasInfix "enableUpdateCheck") hm.warnings;
            # Shell that checks, at build time, the settings.json `module` makes
            # programs.vscode write: Home Manager's own (without this module)
            # merged with `extra`. This module may change no other file.
            settingsAre = name: module: extra: let
              on = hmWith true module;
              off = hmWith false module;
            in
              if lib.attrNames on.home.file != lib.attrNames off.home.file
              then throw "vscode-update-mode-hm: ${name}: home.file entries differ"
              else if !(writes off)
              then "echo 'PASS: ${name} (programs.vscode writes no settings.json)'"
              else ''
                ${pkgs.jq}/bin/jq -e --slurpfile hm ${off.home.file.${settingsPath}.source} \
                  --argjson extra ${lib.escapeShellArg (builtins.toJSON extra)} \
                  '. == ($hm[0] + $extra)' ${on.home.file.${settingsPath}.source} >/dev/null \
                  || { echo "FAIL: ${name}"; exit 1; }
                echo "PASS: ${name}"
              '';
            vscode = settings: {programs.vscode = {enable = true;} // settings;};
            withSettings = vscode {userSettings.a = 1;};
            withExtensionChecks = vscode {
              userSettings.a = 1;
              profiles.default.enableExtensionUpdateCheck = false;
            };
            withVscodium = {pkgs, ...}: {
              programs.vscode = {
                enable = true;
                package = pkgs.vscodium;
                userSettings.a = 1;
              };
            };
            withUpdates = vscode {
              userSettings.a = 1;
              profiles.default.enableUpdateCheck = true;
            };
            withNoUpdates = vscode {
              userSettings.a = 1;
              profiles.default.enableUpdateCheck = false;
            };
            withMutable = vscode {
              userSettings.a = 1;
              profiles.default.mutableUserSettings = true;
            };
            withPath = vscode {userSettings = ./tests/vscode-update-mode.sh;};
            withPathString = vscode {userSettings = "${./tests/vscode-update-mode.sh}";};
            noUpdates = {"update.mode" = "none";};
            hm = lib.mapAttrs (_: hmWith true) {
              inherit withSettings withVscodium withUpdates withNoUpdates withMutable withPath withPathString;
              default = {};
              enabled = vscode {};
            };
          in
            assert activates hm.default && !writes hm.default && !warns hm.default;
            # Enabled without settings: still a writable file, and no default profile
            # is created (that would make programs.vscode manage the extensions).
            assert activates hm.enabled && !writes hm.enabled && hm.enabled.programs.vscode.profiles == {};
            assert !activates hm.withSettings && !warns hm.withSettings;
            # programs.vscode writes VS Code's paths whatever the package.
            assert !activates hm.withVscodium && !warns hm.withVscodium;
            assert !activates hm.withUpdates && !warns hm.withUpdates;
            assert !activates hm.withNoUpdates && !warns hm.withNoUpdates;
            # Writable settings.json: the activation step sets the key.
            assert activates hm.withMutable && !warns hm.withMutable;
            assert !activates hm.withPath && warns hm.withPath;
            assert !activates hm.withPathString && warns hm.withPathString;
              pkgs.runCommand "vscode-update-mode-hm" {} ''
                ${settingsAre "userSettings get update.mode" withSettings noUpdates}
                ${settingsAre "enableExtensionUpdateCheck = false is kept" withExtensionChecks noUpdates}
                ${settingsAre "vscodium package writes VS Code's settings" withVscodium noUpdates}
                ${settingsAre "enableUpdateCheck = true is kept" withUpdates {}}
                ${settingsAre "enableUpdateCheck = false is kept" withNoUpdates {}}
                ${settingsAre "mutableUserSettings is left to programs.vscode" withMutable {}}
                touch "$out"
              '';
          # pre-commit is auto-wired by git-hooks-nix via check.enable (default: true)
          module-eval = mkModuleEval;
          module-eval-set = let
            inherit (pkgs) lib;
            eval = lib.evalModules {
              modules = [
                ./modules/options.nix
                {
                  jm = {
                    profiles = ["personal"];
                    sshProvider = "1password";
                    sshKeys."github.com" = "ssh-ed25519 test";
                  };
                }
              ];
            };
            cfg = eval.config.jm;
          in
            assert cfg.profiles == ["personal"];
            assert cfg.sshProvider == "1password";
            assert cfg.sshKeys."github.com" == "ssh-ed25519 test";
              pkgs.runCommand "module-eval-set" {} "touch $out";
          module-eval-bitwarden = let
            inherit (pkgs) lib;
            eval = lib.evalModules {
              modules = [
                ./modules/options.nix
                {
                  jm = {
                    profiles = [];
                    sshProvider = "bitwarden";
                    sshKeys."github.com" = "ssh-ed25519 test";
                  };
                }
              ];
            };
            cfg = eval.config.jm;
          in
            assert cfg.profiles == [];
            assert cfg.sshProvider == "bitwarden";
            assert cfg.sshKeys."github.com" == "ssh-ed25519 test";
              pkgs.runCommand "module-eval-bitwarden" {} "touch $out";
          module-eval-1password = let
            inherit (pkgs) lib;
            eval = lib.evalModules {
              modules = [
                ./modules/options.nix
                {
                  jm = {
                    profiles = ["personal"];
                    sshProvider = "1password";
                    sshKeys."github.com" = "ssh-ed25519 test";
                  };
                }
              ];
            };
            cfg = eval.config.jm;
          in
            assert cfg.profiles == ["personal"];
            assert cfg.sshProvider == "1password";
            assert cfg.sshKeys."github.com" == "ssh-ed25519 test";
              pkgs.runCommand "module-eval-1password" {} "touch $out";
          # The OpenCode cleanup the activation runs (modules/ai/opencode-cleanup.sh), with a fake sudo
          # and launchctl, against temporary launch-agent directories.
          opencode-cleanup = pkgs.runCommand "opencode-cleanup-tests" {} ''
            ${pkgs.bash}/bin/bash ${./tests/opencode-cleanup.sh} ${./modules/ai/opencode-cleanup.sh}
            touch "$out"
          '';
          # The OpenCode CLI is back from nixpkgs-unstable, OpenChamber stays gone, and the
          # activation still runs the cleanup of what earlier generations installed.
          opencode-removed = let
            inherit (pkgs) lib;
            cfg = self.darwinConfigurations.gha-aarch64-darwin.config;
            home = cfg.home-manager.users.runner;
          in
            assert !(cfg.launchd.user.envVariables ? OPENCODE_BINARY);
            assert !(cfg.launchd.user.agents ? opencode-binary-env);
            assert !home.programs.opencode.enable;
            assert builtins.any (p: (p.pname or "") == "opencode") home.home.packages;
            assert !(builtins.any (p: (p.pname or "") == "openchamber-desktop") home.home.packages);
            assert lib.hasInfix "opencode-cleanup.sh" cfg.system.activationScripts.postActivation.text;
            # The generation does not set OPENCODE_BINARY, so the cleanup unsets it.
            assert lib.hasInfix "/user/Library/LaunchAgents 0" cfg.system.activationScripts.postActivation.text;
              pkgs.runCommand "opencode-removed" {} "touch $out";
          # docs/superpowers/ holds tracked specs/plans in some repos; it must not be globally ignored.
          git-ignores = let
            ignores = self.darwinConfigurations.gha-aarch64-darwin.config.home-manager.users.runner.programs.git.ignores;
          in
            assert builtins.elem "/.worktrees/" ignores;
            assert !(builtins.elem "docs/superpowers/" ignores);
              pkgs.runCommand "git-ignores" {} "touch $out";
          # Git is configured for GitHub over HTTPS with the credential helper: no GitHub-specific
          # SSH host block, no IdentityAgent (an SSH provider is only for signing), no URL rewrite,
          # and commits are still signed with the SSH key. medusa (1Password) and gha switched to
          # Bitwarden are checked too, as configurations with an SSH provider.
          git-https-auth = let
            inherit (pkgs) lib;
            gha = self.darwinConfigurations.gha-aarch64-darwin;
            homes = {
              gha = gha.config.home-manager.users.runner;
              bitwarden =
                (gha.override (old: {specialArgs = old.specialArgs // {sshProvider = "bitwarden";};}))
                .config
                .home-manager
                .users
                .runner;
              medusa = self.darwinConfigurations.medusa.config.home-manager.users.jonathan;
            };
            ok = home: let
              git = home.programs.git;
              helper = git.settings.credential."https://github.com".helper;
            in
              !(home.programs.ssh.settings ? "github.com")
              && !(home.programs.ssh.settings."*".data ? IdentityAgent)
              && !(lib.hasInfix "IdentityAgent" home.home.file.".ssh/config".text)
              && !(git.settings ? url)
              && builtins.length helper == 2
              && builtins.head helper == ""
              && lib.hasInfix "github-credential-helper" (lib.last helper)
              && git.signing.format == "ssh"
              && git.signing.signByDefault;
          in
            assert ok homes.gha;
            assert ok homes.bitwarden;
            assert ok homes.medusa;
            assert homes.medusa.programs.git.signing.key == keys.personal;
            assert lib.hasInfix "bitwarden-ssh-sign" homes.bitwarden.programs.git.settings.gpg.ssh.program;
            assert homes.medusa.programs.git.settings.gpg.ssh.program == "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
              pkgs.runCommand "git-https-auth" {nativeBuildInputs = [pkgs.git];} ''
                ${pkgs.bash}/bin/bash ${./tests/gcl.sh} ${pkgs.writeText "gcl" homes.gha.home.shellAliases.gcl} ${pkgs.zsh}/bin/zsh
                touch "$out"
              '';
          # The default allowed signers file is built from modules/git/allowed-signers.nix, and
          # ssh-keygen verifies a git signature against a line from it (tests/allowed-signers.sh).
          git-allowed-signers = let
            principal = "morley.jonathan@gmail.com";
            line = key: import ./modules/git/allowed-signers.nix {inherit principal key;};
            medusa = self.darwinConfigurations.medusa;
          in
            assert medusa.config.home-manager.users.jonathan.programs.git.settings.gpg.ssh.allowedSignersFile
            == toString (medusa.pkgs.writeText "allowed_signers" (line keys.personal));
              pkgs.runCommand "git-allowed-signers" {nativeBuildInputs = [pkgs.openssh];} ''
                ${pkgs.bash}/bin/bash ${./tests/allowed-signers.sh} ${pkgs.writeText "allowed_signers" (line "@key@")} ${pkgs.lib.escapeShellArg principal}
                touch "$out"
              '';
        };
        devShells.default = config.pre-commit.devShell;
        # The treefmt hook runs as checks.treefmt and in the CI format job
        # (`nix fmt -- --ci`); a pre-commit check would run the same treefmt
        # a third time in `nix flake check`. The devShell hook is unaffected.
        pre-commit.check.enable = false;
        pre-commit.settings = {
          hooks.treefmt = {
            enable = true;
            package = config.treefmt.build.wrapper;
          };
        };
      };

      flake = {
        lib = {inherit mkDarwinSystem;};

        darwinConfigurations = {
          # GitHub Actions
          "gha-aarch64-darwin" = nixpkgs.lib.makeOverridable mkDarwinSystem {
            specialArgs = {
              inherit stateVersions;
              profiles = [];
              username = "runner";
              sshKeys."github.com" = "";
            };
          };

          # Personal Macbook Air
          "medusa" = mkDarwinSystem {
            specialArgs = {
              inherit stateVersions;
              profiles = ["personal"];
              sshProvider = "1password";
              username = "jonathan";
              sshKeys."github.com" = keys.personal;
            };
          };
        };
      };
    };
}
