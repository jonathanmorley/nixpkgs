# See https://daiderd.com/nix-darwin/manual/index.html#sec-options
{
  pkgs,
  lib,
  config,
  ...
}: let
  substituters = [
    "https://cache.nixos.org"
    "https://nix-community.cachix.org"
    "https://jonathanmorley.cachix.org"
  ];
  trustedPublicKeys = [
    "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "jonathanmorley.cachix.org-1:5P5EOY4b+AC2G1XIzjluXmoWBSK6GiMg4UHV4+gCgwI="
  ];
in {
  # Nix is managed by nix-darwin (vanilla Nix) now.
  #
  # Determinate Nix was originally used for its "certs from the macOS
  # Keychain" feature; that is reproduced here by exporting the system
  # keychains to a PEM bundle (see `updateNixKeychainCerts` below) and
  # pointing Nix's `ssl-cert-file` at it — exactly what determinate-nixd
  # did under the hood.
  #
  # Previous Determinate config (kept for reference, requires re-adding the
  # `determinate` flake input + module to flip back):
  #   determinateNix = {
  #     enable = true;
  #     customSettings = {
  #       trusted-users = [config.system.primaryUser];
  #       inherit substituters;
  #       trusted-public-keys = trustedPublicKeys;
  #     };
  #   };
  nix = {
    enable = true;
    # Keep Lix (the official installer already uses it); swap to pkgs.nix for
    # vanilla Nix from nixpkgs.
    package = pkgs.lix;
    settings = {
      # Certificates from the macOS Keychain (see updateNixKeychainCerts).
      ssl-cert-file = "/etc/nix/macos-keychain.crt";

      experimental-features = "nix-command flakes";

      trusted-users = [config.system.primaryUser];
      inherit substituters;
      trusted-public-keys = trustedPublicKeys;
    };
  };

  # Regenerate /etc/nix/macos-keychain.crt from the macOS Keychain on
  # activation. The export is byte-identical to what determinate-nixd wrote,
  # so the existing file keeps working until the keychain changes (then this
  # regenerates it). Run `darwin-rebuild switch` manually after changing
  # certificates in Keychain.
  system.activationScripts.updateNixKeychainCerts.text = ''
    /bin/mkdir -p /etc/nix
    /usr/bin/security find-certificate -a -p /System/Library/Keychains/SystemRootCertificates.keychain >/tmp/macos-keychain.crt
    /usr/bin/security find-certificate -a -p /Library/Keychains/System.keychain >>/tmp/macos-keychain.crt
    if ! /usr/bin/cmp -s /tmp/macos-keychain.crt /etc/nix/macos-keychain.crt; then
      /bin/cp /tmp/macos-keychain.crt /etc/nix/macos-keychain.crt
      /usr/sbin/chown root:wheel /etc/nix/macos-keychain.crt
      /bin/chmod 0644 /etc/nix/macos-keychain.crt
    fi
    /bin/rm -f /tmp/macos-keychain.crt
  '';

  environment.pathsToLink = ["/share/zsh"];
  environment.systemPath = ["${config.homebrew.prefix}/bin"];
  environment.shells = [pkgs.zsh];

  fonts.packages = [pkgs.nerd-fonts.fira-code];

  programs.zsh.enable = true;

  # Any brews/casks MUST be justified as to why they are
  # not being installed as a nix package.
  homebrew = {
    enable = true;
    taps = builtins.attrNames config.nix-homebrew.taps;
    onActivation = {
      # Since Homebrew 5.1.14 (Homebrew/brew#22395) this also uninstalls Mac
      # App Store apps not listed in `homebrew.masApps`; since 7.0.11
      # (Homebrew/brew#24289) a failed uninstall makes `brew bundle` exit
      # non-zero. Add App Store apps to keep there; remove unwanted ones
      # (e.g. an App Store copy of an app Nix installs) by hand first, since
      # a failed `brew bundle` aborts the rest of activation (postActivation,
      # the current-system link).
      cleanup = "uninstall";
      # Upgrade managed brews/casks on activation so pinned version bumps
      # actually take effect. Note: brew still skips casks that declare
      # `auto_updates`, so pinned casks must not set it (or be marked
      # `greedy = true`).
      upgrade = true;
    };
    casks = [
      # Tracks 1Password releases directly; nixpkgs lags behind (no 8.12.40
      # in stable or unstable). Self-updates via auto_updates.
      "1password"
      # Not available in nixpkgs
      "eqmac"
      # The 1Password extension does not unlock with biometrics if FF is installed via nix
      "firefox"
      # ice-bar is still at 0.11.12. brew beta or 0.11.13 needed for Tahoe compatability
      "jordanbaird-ice@beta"
      # Not available in nixpkgs
      "lulu"
      # Not available in nixpkgs
      "oversight"
      # Not available in nixpkgs. Its release zip was packaged in pkgs/orca
      # (#258) until macOS reported that copy as damaged on medusa, cause not
      # found; the cask installs the same release from the DMG. Self-updates
      # via auto_updates.
      "stablyai/orca/orca"
      # https://github.com/nixos/nixpkgs/issues/516928. It self-updates
      # (auto_updates), which brew skips on upgrade, so greedy pins it to
      # the tap version.
      {
        name = "warp";
        greedy = true;
      }
      # Cannot allow screensharing with nix package. It self-updates
      # (auto_updates), so brew bundle skips it on upgrade unless greedy.
      # Greedy reinstalls it when brew's recorded version differs from the
      # pinned tap's, whatever version the app updated itself to. Warning: a
      # switch that reinstalls Zoom can kill a running client and end a
      # call, so don't switch during one.
      {
        name = "zoom";
        greedy = true;
      }
    ];
  };

  security.pam.services.sudo_local.touchIdAuth = true;

  system.defaults = {
    ActivityMonitor.IconType = 5; # CPU Usage
    NSGlobalDomain = {
      AppleEnableMouseSwipeNavigateWithScrolls = false;
      AppleEnableSwipeNavigateWithScrolls = false;
      AppleInterfaceStyle = "Dark";
      AppleKeyboardUIMode = 3; # full keyboard control
      AppleShowAllFiles = true;
      InitialKeyRepeat = 10;
      KeyRepeat = 1;
      NSAutomaticCapitalizationEnabled = false;
      NSAutomaticDashSubstitutionEnabled = false;
      NSAutomaticPeriodSubstitutionEnabled = false;
      NSAutomaticQuoteSubstitutionEnabled = false;
      NSAutomaticSpellingCorrectionEnabled = false;
      NSTextShowsControlCharacters = true;
    };
    SoftwareUpdate.AutomaticallyInstallMacOSUpdates = true;
    dock = {
      dashboard-in-overlay = true;
      persistent-apps = [
        "/Applications/Warp.app"
        "/Applications/Firefox.app"
      ];
      show-recents = false;
      wvous-bl-corner = 5; # Start Screen Saver
      wvous-tl-corner = 2; # Mission Control
      wvous-tr-corner = 4; # Desktop
    };
    finder.ShowPathbar = true;
    trackpad = {
      ActuationStrength = 0;
      FirstClickThreshold = 0;
    };
  };

  # right clicking behaviour (bottom right corner)
  system.defaults.trackpad.TrackpadRightClick = false;
  system.defaults.NSGlobalDomain."com.apple.trackpad.trackpadCornerClickBehavior" = 1;

  system.keyboard = {
    enableKeyMapping = true;
    remapCapsLockToControl = true;
  };

  system.activationScripts.extraActivation.text = ''
    # Force reload of preference cache to apply trackpad settings
    killall cfprefsd 2>/dev/null || true

    # Symlink gh into /usr/local/bin so non-Nix-aware apps (e.g. Claude Desktop) can find it
    mkdir -p /usr/local/bin
    ln -sf "${lib.getExe pkgs.gh}" /usr/local/bin/gh
  '';
}
