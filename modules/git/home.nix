{
  config,
  pkgs,
  lib,
  specialArgs,
  ...
}: let
  gitignores = specialArgs.gitignore;
in {
  programs.delta = {
    enable = true;
    enableGitIntegration = true;
  };
  programs.git = {
    enable = true;
    lfs.enable = true;
    ignores = lib.splitString "\n" (builtins.readFile "${gitignores}/Global/${
      if pkgs.stdenv.isDarwin
      then "macOS"
      else "Linux"
    }.gitignore");
    settings = {
      user = {
        name = "Jonathan Morley";
        email = lib.mkDefault "morley.jonathan@gmail.com";
      };
      # Some from https://blog.gitbutler.com/how-git-core-devs-configure-git/
      branch.sort = "-committerdate";
      column.ui = "auto";
      commit.verbose = true;
      diff = {
        algorithm = "histogram";
        colorMoved = "plain";
        mnemonicPrefix = true;
        renames = true;
      };
      fetch = {
        prune = true;
        pruneTags = true;
        all = true;
      };
      help.autocorrect = "prompt";
      http.postBuffer = 2097152000;
      https.postBuffer = 2097152000;
      init.defaultBranch = "main";
      merge.conflictstyle = "zdiff3";
      pull.rebase = true;
      push = {
        default = "simple";
        autoSetupRemote = true;
        followTags = true;
      };
      rebase = {
        autoSquash = true;
        updateRefs = true;
      };
      rerere = {
        enabled = true;
        autoupdate = true;
      };
      tag.sort = "version:refname";
    };
  };
  programs.zsh.oh-my-zsh.plugins = ["gh" "git" "gitignore"];

  # Commit Signing
  programs.git.signing = {
    format = "ssh";
    key = specialArgs.sshKeys."github.com";
    signByDefault = true;
  };
  programs.git.settings.gpg = {
    format = "ssh";
    ssh.allowedSignersFile = lib.mkDefault (toString (
      pkgs.writeText "allowed_signers"
      (import ./allowed-signers.nix {
        principal = config.programs.git.settings.user.email;
        key = specialArgs.sshKeys."github.com";
      })
    ));
  };

  # Authentication: git is configured for GitHub over HTTPS with this helper. The
  # SSH keys above are only for commit signing, and the flake's SSH config does
  # not point ssh at a provider's agent. A remote written as an SSH URL gets no
  # key from the flake; it works only if ssh finds an accepted key elsewhere
  # (SSH_AUTH_SOCK, ~/.ssh or other SSH config).
  programs.git.settings.credential."https://github.com".helper = [
    ""
    "!${pkgs.writeShellScript "github-credential-helper" ''
      echo username=jonathanmorley
      echo password=$(${lib.getExe pkgs.gh} auth token --user jonathanmorley)
    ''}"
  ];

  home.packages = with pkgs; [
    gh
    git-filter-repo
  ];
  home.shellAliases.gls = ''${pkgs.git}/bin/git log --pretty='format:' --name-only | ${pkgs.gnugrep}/bin/grep -oP "^''$(${pkgs.git}/bin/git rev-parse --show-prefix)\K.*" | cut -d/ -f1 | sort -u'';
  # Clones a GitHub repo to ~/Developer/<org>/<repo>, always over HTTPS: a
  # git@github.com: URL is read only for its org and repo.
  home.shellAliases.gcl = ''
    f() {
      local url="$1"
      local org repo target
      # Handle SSH URLs: git@github.com:org/repo.git
      if [[ "$url" =~ ^git@github\.com:([^/]+)/([^/]+)(\.git)?$ ]]; then
        org="''${match[1]}"
        repo="''${match[2]%.git}"
      # Handle HTTPS URLs: https://github.com/org/repo.git
      elif [[ "$url" =~ ^https://github\.com/([^/]+)/([^/]+)(\.git)?/?$ ]]; then
        org="''${match[1]}"
        repo="''${match[2]%.git}"
      else
        echo "Error: Could not parse GitHub URL: $url" >&2
        return 1
      fi
      target="$HOME/Developer/$org/$repo"
      mkdir -p "$HOME/Developer/$org"
      ${pkgs.git}/bin/git clone "https://github.com/$org/$repo.git" "$target" && cd "$target"
    }; f'';
}
