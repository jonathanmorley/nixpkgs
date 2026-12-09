{
  config,
  lib,
  ...
}: {
  # GUI comes from the Homebrew cask (tracks 1Password releases directly),
  # not nixpkgs — nixpkgs lags (e.g. no 8.12.40 in stable or unstable).

  home-manager.users.${config.system.primaryUser} = lib.mkIf (config.jm.sshProvider == "1password") {
    # Git commit signing. op-ssh-sign talks to 1Password itself, so the flake's SSH login config
    # does not name the 1Password agent; git is configured for GitHub over HTTPS.
    programs.git.settings.gpg.ssh.program = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
  };
}
