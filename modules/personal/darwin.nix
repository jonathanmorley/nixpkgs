{pkgs, ...}: {
  # Non-work applications — only included when the "personal" profile is active.
  homebrew.casks = [
    # The GUI is not available in nixpkgs. It self-updates (auto_updates),
    # which brew skips on upgrade, so greedy pins it to the tap version.
    {
      name = "tailscale-app";
      greedy = true;
    }
    "balenaetcher"
    "bambu-studio"
    # Not available in nixpkgs
    "chrome-remote-desktop-host"
  ];

  # Windscribe: not in nixpkgs, and its homebrew cask is `installer manual:`
  # (a GUI wizard that must be run by hand), so brew can't automate it.
  # Instead, run the installer's silent mode during activation (as root).
  # ponytail: ${pkgs.windscribe} is pinned to 2.23.11 — bump on release. If
  #   `-silent` ever needs a EULA interaction, fall back to adding "windscribe"
  #   to homebrew.casks above and accept the one-time manual installer.
  system.activationScripts.extraActivation.text = ''
    if [[ ! -d /Applications/Windscribe.app ]]; then
      dmg="${pkgs.windscribe}/Windscribe_${pkgs.windscribe.version}_universal.dmg"
      mount_point="$(/usr/bin/hdiutil attach -nobrowse -readonly "$dmg" | /usr/bin/awk 'END {print $3}')"
      # shellcheck disable=SC2064
      trap '/usr/bin/hdiutil detach "$mount_point" >/dev/null' EXIT
      "$mount_point/WindscribeInstaller.app/Contents/MacOS/installer" -silent -dir /Applications
    fi
  '';
}
