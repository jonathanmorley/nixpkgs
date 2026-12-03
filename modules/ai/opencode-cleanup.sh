#!/usr/bin/env bash
# Removes what modules/ai/darwin.nix installed before 2026-12-03: the
# org.nixos.opencode-binary-env user agent, and the OPENCODE_BINARY variable
# it set in the user's launchd domain. nix-darwin skips its userLaunchd
# cleanup when a generation has no user agent or variable left, and even when
# it runs it unloads without `launchctl asuser`, so from an SSH session the
# agent stays loaded in the logged-in user's GUI domain. This targets that
# domain (gui/<uid>) directly. Runs as root from the activation script and
# does nothing once everything is gone. Only a confirmed absence counts as
# absent: any other launchctl failure stops the cleanup with an error.
# Usage: opencode-cleanup.sh <user> <user-launch-agents-dir> <generation-user-launch-agents-dir> <keep-variable>
# <keep-variable> is 1 when the new generation sets OPENCODE_BINARY itself.
set -euo pipefail

user=$1
agents=$2
generation=$3
keep_variable=$4
label=org.nixos.opencode-binary-env
plist="$agents/$label.plist"

uid=$(id -u -- "$user")
domain="gui/$uid"
as_user() { launchctl asuser "$uid" sudo --user="$user" -- "$@"; }
fail() {
  echo "error: opencode cleanup: $*" >&2
  exit 1
}

# Prints present or absent for a launchd domain or service; anything other than
# launchctl's "no such domain" (112) or "no such service" (113) is an error.
probe() {
  local status=0
  launchctl print "$1" >/dev/null 2>&1 || status=$?
  case $status in
  0) echo present ;;
  112 | 113) echo absent ;;
  *) fail "launchctl print $1 failed with status $status" ;;
  esac
}

# Prints the variable's value in the GUI domain, empty when unset; fails when
# getenv itself fails.
variable() {
  local value status=0
  value=$(as_user launchctl getenv OPENCODE_BINARY) || status=$?
  [ "$status" = 0 ] || fail "launchctl getenv OPENCODE_BINARY in $domain failed with status $status"
  printf '%s' "$value"
}

# Never touch an agent the new generation still provides.
if [ -e "$generation/$label.plist" ]; then
  exit 0
fi

# No GUI session (the user is logged out): nothing is loaded and no variable is
# set; removing the plist is enough, and nothing sets the variable at next login.
session=$(probe "$domain")

# Every probe is a plain assignment, so a failed probe stops the script (set -e)
# instead of reading as absent inside a test.
if [ "$session" = present ]; then
  loaded=$(probe "$domain/$label")
  if [ "$loaded" = present ]; then
    echo "unloading user service ${label#org.nixos.} from $domain" >&2
    launchctl bootout "$domain/$label" || true
    loaded=$(probe "$domain/$label")
    [ "$loaded" = absent ] || fail "could not unload $label from $domain; $plist is kept"
  fi
fi

if [ -e "$plist" ] || [ -L "$plist" ]; then
  echo "removing $plist" >&2
  sudo --user="$user" -- rm -f "$plist"
fi

if [ "$session" = present ] && [ "$keep_variable" != 1 ]; then
  value=$(variable)
  if [ -n "$value" ]; then
    echo "unsetting OPENCODE_BINARY in $domain" >&2
    as_user launchctl unsetenv OPENCODE_BINARY || fail "launchctl unsetenv OPENCODE_BINARY in $domain failed"
    value=$(variable)
    [ -z "$value" ] || fail "OPENCODE_BINARY is still set in $domain"
  fi
fi
