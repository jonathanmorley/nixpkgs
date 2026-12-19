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
  version = "0.24.0";
  system = stdenvNoCC.hostPlatform.system;
  assets = {
    aarch64-darwin = "oktaws-aarch64-apple-darwin.tar.xz";
    x86_64-darwin = "oktaws-x86_64-apple-darwin.tar.xz";
    aarch64-linux = "oktaws-aarch64-unknown-linux-gnu.tar.xz";
    x86_64-linux = "oktaws-x86_64-unknown-linux-gnu.tar.xz";
  };
  hashes = {
    aarch64-darwin = "sha256-ETD8QslB7DBv0jvXRvOwa7Wf/ovfyuKkP5hcIl8tGcE=";
    x86_64-darwin = "sha256-bBvmAWstiT3KQ0hw98o5KPJIPmEiU0XEfTBjHifKfSs=";
    aarch64-linux = "sha256-F1igvtxQ4lktWLFjGbZVMsTdbXQo4HUFDTrreh/DfBs=";
    x86_64-linux = "sha256-jNCA2W+Pwu0xWD3uAhOGG5ZW1n3Ti+upt7XVtjyj/m4=";
  };
in
  stdenvNoCC.mkDerivation (_finalAttrs: rec {
    pname = "oktaws";
    inherit version;

    asset = assets.${system} or (throw "Unsupported oktaws platform: ${system}");
    src = fetchurl {
      url = "https://github.com/jonathanmorley/oktaws/releases/download/v${version}/${asset}";
      hash = hashes.${system};
    };

    dontUnpack = true;

    installPhase = ''
      runHook preInstall
      tar xf "$src"
      install -Dm755 oktaws-*/oktaws "$out/bin/oktaws"
      runHook postInstall
    '';

    passthru.updateScript = writeShellApplication {
      name = "oktaws-update";
      runtimeInputs = [curl git jq nix];
      text = builtins.readFile ./update.sh;
    };

    meta = {
      description = "oktaws CLI (release binary)";
      homepage = "https://github.com/jonathanmorley/oktaws";
      license = lib.licenses.asl20;
      mainProgram = "oktaws";
      platforms = builtins.attrNames assets;
    };
  })
