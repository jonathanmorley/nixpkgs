{
  curl,
  fetchFromGitHub,
  fetchurl,
  git,
  gnutar,
  gzip,
  jq,
  lib,
  nix,
  runtimeShell,
  stdenvNoCC,
  writeShellApplication,
}: let
  system = stdenvNoCC.hostPlatform.system;
  assets = {
    aarch64-darwin = "trajectory-darwin-arm64";
    x86_64-darwin = "trajectory-darwin-amd64";
    x86_64-linux = "trajectory-linux-amd64";
    aarch64-linux = "trajectory-linux-arm64";
  };
  hashes = {
    aarch64-darwin = "sha256-SdcNNCG4QAuW5wdIAduowUBfQjD9bjPZorBhFYLZ4BI=";
    x86_64-darwin = "sha256-MoU9Txlu3IujFhD/SDG+CiOhFxjv1CKPBA06S1I5lso=";
    x86_64-linux = "sha256-McCE/HVjtWa0hWlGOlPGBGm/41FHjLj4fDe72jgy2DA=";
    aarch64-linux = "sha256-PwT1pSZ4nQsRjoqvjqNW0V+2r4FHtFeaU9W/73s0i0s=";
  };
in
  stdenvNoCC.mkDerivation (_finalAttrs: rec {
    pname = "trajectory";
    version = "0.6.4";

    asset = assets.${system} or (throw "Unsupported Trajectory platform: ${system}");

    src = fetchurl {
      url = "https://github.com/datadog-labs/trajectory/releases/download/v${version}/${asset}";
      hash = hashes.${system};
    };

    interceptShared = fetchurl {
      url = "https://raw.githubusercontent.com/datadog-labs/trajectory/v${version}/intercepts/intercept-shared.mjs";
      hash = "sha256-iB7vWzi+w+0qggld0eExEMnfTkmKskmxOJknppjhYAo=";
    };

    bunLlmIntercept = fetchurl {
      url = "https://raw.githubusercontent.com/datadog-labs/trajectory/v${version}/intercepts/bun-llm-intercept.mjs";
      hash = "sha256-lFKYuaovKuMWKX94jjNJpi8BoMwwKtBNxc+qF4SGpFM=";
    };

    nodeLlmSpy = fetchurl {
      url = "https://raw.githubusercontent.com/datadog-labs/trajectory/v${version}/intercepts/node-llm-spy.cjs";
      hash = "sha256-3/Gdfx9Nu1LZBgfM8+BjOoOIdJNFCGlrzTwDkDVxfzc=";
    };

    pluginSource = fetchFromGitHub {
      owner = "datadog-labs";
      repo = "trajectory";
      rev = "v${version}";
      hash = "sha256-3FvcKHN2hEcAzuVGaAVWKf1zRJFm5hNi9ne8GT2zBe4=";
    };

    dontUnpack = true;

    installPhase = ''
      runHook preInstall

      # Complete .trajectory/ directory layout
      install -Dm755 "$src" "$out/.trajectory/bin/trajectory"
      install -Dm644 "$interceptShared" "$out/.trajectory/intercepts/intercept-shared.mjs"
      install -Dm644 "$bunLlmIntercept" "$out/.trajectory/intercepts/bun-llm-intercept.mjs"
      install -Dm644 "$nodeLlmSpy" "$out/.trajectory/intercepts/node-llm-spy.cjs"

      cat > "$out/.trajectory/selfupdate.conf" <<EOF
      TRAJECTORY_INSTALL_OWNER=nix
      TRAJECTORY_SELF_UPDATE=disabled
      EOF

      cat > "$out/.trajectory/config.defaults.yaml" <<EOF
      capture:
        include_headless_agents: true
      EOF

      # Client plugin sources (loaded directly by each agent's plugin runtime)
      mkdir -p "$out/.trajectory/plugin"
      cp -r ${pluginSource}/plugin/trajectory "$out/.trajectory/claude-marketplace"

      # Signed Nix binary for direct invocation
      install -Dm755 "$src" "$out/libexec/trajectory"

      # Wrapper: blocks self-updates, disables auto-update, delegates to signed binary
      mkdir -p "$out/bin"
      cat > "$out/bin/trajectory" <<EOF
      #!${runtimeShell}
      set -euo pipefail

      if [ "\''${1:-}" = "update" ]; then
        echo "trajectory is managed by Nix; update pkgs/trajectory/default.nix instead." >&2
        exit 1
      fi

      export TRAJECTORY_AUTO_UPDATE="\''${TRAJECTORY_AUTO_UPDATE:-0}"
      exec "$out/libexec/trajectory" "\$@"
      EOF
      chmod +x "$out/bin/trajectory"

      runHook postInstall
    '';

    passthru.updateScript = writeShellApplication {
      name = "trajectory-update";
      runtimeInputs = [curl git gnutar gzip jq nix];
      text = builtins.readFile ./update.sh;
    };

    meta = {
      description = "Observe AI coding agents like production systems";
      homepage = "https://github.com/datadog-labs/trajectory";
      license = lib.licenses.asl20;
      mainProgram = "trajectory";
      platforms = [
        "aarch64-darwin"
        "x86_64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
    };
  })
