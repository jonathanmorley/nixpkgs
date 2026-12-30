{
  curl,
  fetchurl,
  git,
  jq,
  lib,
  nix,
  stdenvNoCC,
  writeShellApplication,
}: let
  version = "2.24.12";
in
  stdenvNoCC.mkDerivation (_finalAttrs: rec {
    pname = "windscribe";
    inherit version;

    src = fetchurl {
      url = "https://deploy.totallyacdn.com/desktop-apps/${version}/Windscribe_${version}_universal.dmg";
      hash = "sha256-ClYkRj0a1JWRgdcxdli3r9MSGALDoug+ZT1+uF0VNKk=";
    };
    dontUnpack = true;

    installPhase = ''
      runHook preInstall
      install -Dm444 "$src" "$out/Windscribe_${version}_universal.dmg"
      runHook postInstall
    '';

    passthru.updateScript = writeShellApplication {
      name = "windscribe-update";
      runtimeInputs = [curl git jq nix];
      text = builtins.readFile ./update.sh;
    };

    meta = {
      description = "Windscribe VPN installer disk image (dmg)";
      homepage = "https://windscribe.com/";
      license = lib.licenses.unfreeRedistributable;
      platforms = lib.platforms.darwin;
    };
  })
