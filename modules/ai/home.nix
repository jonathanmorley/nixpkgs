{pkgs, ...}: {
  # Enable trajectory with default configuration.
  services.trajectory = {
    enable = true;
    export.traces = "standard";
    identity.user_email = "morley.jonathan@gmail.com";
    clients = ["cc"];
  };

  # OpenCode CLI, from nixpkgs-unstable (see the overlay in mkDarwinSystem).
  home.packages = [pkgs.opencode];

  programs.git.ignores = [
    "/.worktrees/"
    ".omo"
  ];

  # Disable fsmonitor for git, as it can cause worktree operations to hang indefinitely on macOS. See
  # See https://github.com/anthropics/claude-code/issues/75781
  programs.git.settings.core.fsmonitor = false;
}
