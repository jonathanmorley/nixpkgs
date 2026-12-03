# OpenCode and OpenChamber were removed from every machine on 2026-12-03.
# Until then this module set OPENCODE_BINARY in the user's launchd domain and
# installed the opencode-binary-env login agent that set it again at login;
# now it only cleans those up. nix-darwin's userLaunchd activation runs only
# when the new generation still has a user agent or variable, and unloads
# outside the user's GUI domain, so the old agent can stay loaded and keep
# setting the variable at every login. opencode-cleanup.sh boots the agent out
# of gui/<uid>, removes its plist, unsets the variable unless this generation
# sets it, fails the activation if either is left behind, and does nothing
# once both are gone. checks.opencode-cleanup tests the script;
# checks.opencode-removed asserts the configuration no longer defines either.
# TODO: remove this module, its script and both checks once every machine has
# switched to a generation from after 2026-12-03.
{
  config,
  lib,
  pkgs,
  ...
}: let
  user = lib.escapeShellArg config.system.primaryUser;
  keepVariable =
    if config.launchd.user.envVariables ? OPENCODE_BINARY
    then "1"
    else "0";
in {
  system.activationScripts.postActivation.text = ''
    ${lib.getExe pkgs.bash} ${./opencode-cleanup.sh} ${user} ~${user}/Library/LaunchAgents ${config.system.build.launchd}/user/Library/LaunchAgents ${keepVariable}
  '';
}
