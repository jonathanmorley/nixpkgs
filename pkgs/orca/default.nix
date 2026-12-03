{
  fetchurl,
  lib,
  stdenvNoCC,
  unzip,
}: let
  system = stdenvNoCC.hostPlatform.system;
  targets = {
    aarch64-darwin = {
      arch = "arm64";
      hash = "sha256-f5D+9Mi6VDZZaff4ZAg6+OBGtvoP0C/ebdP4U1kMg4g=";
    };
  };
  target = targets.${system} or (throw "Unsupported Orca platform: ${system}");
in
  stdenvNoCC.mkDerivation (_finalAttrs: rec {
    pname = "orca";
    version = "1.4.287";

    # TODO: bump the version by updating `version` and the `hash`.
    # Regenerate the hash with:
    #   nix store prefetch-file --json \
    #     "https://github.com/stablyai/orca/releases/download/v${version}/Orca-${version}-<arch>-mac.zip"
    # (see https://github.com/stablyai/orca/releases for the versioned
    # download links).
    src = fetchurl {
      url = "https://github.com/stablyai/orca/releases/download/v${version}/Orca-${version}-${target.arch}-mac.zip";
      hash = target.hash;
    };

    sourceRoot = ".";

    nativeBuildInputs = [unzip];

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/Applications"
      cp -r Orca.app "$out/Applications/"
      runHook postInstall
    '';

    meta = {
      description = "Orca — Agent Development Environment for running AI coding agents in parallel";
      homepage = "https://orca.dev/";
      license = lib.licenses.mit;
      platforms = [
        "aarch64-darwin"
      ];
    };
  })
