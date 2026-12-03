#!/usr/bin/env bash
# Tests modules/ai/opencode-cleanup.sh with a fake id, sudo and launchctl on
# PATH, against temporary launch-agent directories. The fake launchctl keeps
# one GUI domain (gui/501) with its loaded services and variables, and records
# the domain every getenv/unsetenv ran in. Usage: opencode-cleanup.sh SCRIPT
set -euo pipefail

script=$1
work=$PWD/work
mkdir -p "$work/bin" "$work/agents" "$work/generation" "$work/state/env" "$work/state/loaded"
export LOG="$work/launchctl.log" STATE="$work/state" SUDO_LOG="$work/sudo.log"

cat >"$work/bin/id" <<'FAKE'
#!/usr/bin/env bash
echo 501
FAKE
cat >"$work/bin/sudo" <<'FAKE'
#!/usr/bin/env bash
echo "$1" >>"$SUDO_LOG"
shift
[ "$1" = -- ] && shift
exec "$@"
FAKE
cat >"$work/bin/launchctl" <<'FAKE'
#!/usr/bin/env bash
# CONTEXT is the bootstrap domain a nested command runs in: set by asuser.
context=${CONTEXT:-caller}
case $1 in
asuser)
  uid=$2
  shift 2
  CONTEXT="gui/$uid" exec "$@"
  ;;
esac
echo "$context: $*" >>"$LOG"
session() { [ -e "$STATE/session" ]; }
case $1 in
print)
  # FAIL_PRINT names a target whose probe fails (status 5); with
  # FAIL_AFTER_CHANGE=1 it fails only once bootout or unsetenv has run.
  if [ "${FAIL_PRINT:-}" = "$2" ] && { [ "${FAIL_AFTER_CHANGE:-}" != 1 ] || [ -e "$STATE/changed" ]; }; then
    exit 5
  fi
  # launchd's codes: 112 no such domain, 113 no such service.
  case $2 in
  gui/501) session || exit 112 ;;
  gui/501/*)
    session || exit 112
    [ -e "$STATE/loaded/${2#gui/501/}" ] || exit 113
    ;;
  *) exit 112 ;;
  esac
  exit 0
  ;;
bootout)
  touch "$STATE/changed"
  [ "${FAIL_BOOTOUT:-}" = 1 ] && exit 5
  rm -f "$STATE/loaded/${2#gui/501/}"
  exit 0
  ;;
getenv)
  if [ "${FAIL_GETENV:-}" = 1 ] && { [ "${FAIL_AFTER_CHANGE:-}" != 1 ] || [ -e "$STATE/changed" ]; }; then
    exit 5
  fi
  [ "$context" = gui/501 ] && session && [ -f "$STATE/env/$2" ] && cat "$STATE/env/$2"
  exit 0
  ;;
unsetenv)
  touch "$STATE/changed"
  [ "${FAIL_UNSETENV:-}" = 1 ] && exit 5
  [ "$context" = gui/501 ] && [ "${FAIL_UNSET:-}" != 1 ] && rm -f "$STATE/env/$2"
  exit 0
  ;;
esac
exit 0
FAKE
chmod +x "$work/bin/id" "$work/bin/sudo" "$work/bin/launchctl"
export PATH="$work/bin:$PATH"

label=org.nixos.opencode-binary-env
plist="$work/agents/$label.plist"
fail() {
  echo "FAIL: $*" >&2
  exit 1
}
# Usage: run <keep-variable>; sets $status.
run() {
  rm -f "$STATE/changed"
  : >"$LOG"
  : >"$SUDO_LOG"
  status=0
  bash "$script" tester "$work/agents" "$work/generation" "$1" 2>"$work/stderr" || status=$?
}
logged_in_with_agent() {
  touch "$STATE/session" "$STATE/loaded/$label"
  echo plist >"$plist"
  echo /etc/profiles/per-user/tester/bin/opencode >"$STATE/env/OPENCODE_BINARY"
}

# Logged in (the switch may run over SSH): the agent is booted out of the GUI
# domain, the plist removed and the variable unset there.
logged_in_with_agent
run 0
[ "$status" = 0 ] || fail "exit $status: $(cat "$work/stderr")"
[ ! -e "$STATE/loaded/$label" ] || fail "the agent is still loaded"
grep -qxF "caller: bootout gui/501/$label" "$LOG" || fail "no bootout of the GUI domain: $(cat "$LOG")"
[ ! -e "$plist" ] || fail "the plist was kept"
[ ! -e "$STATE/env/OPENCODE_BINARY" ] || fail "the variable is still set"
grep -qxF "gui/501: unsetenv OPENCODE_BINARY" "$LOG" || fail "unsetenv did not run in the GUI domain: $(cat "$LOG")"
[ "$(sort -u "$SUDO_LOG")" = "--user=tester" ] || fail "sudo users: $(sort -u "$SUDO_LOG" | tr '\n' ' ')"

# A second run finds nothing to do and reports nothing.
run 0
[ "$status" = 0 ] || fail "second run exit $status"
[ ! -s "$work/stderr" ] || fail "second run reported: $(cat "$work/stderr")"
! grep -qE "bootout|unsetenv" "$LOG" || fail "second run changed something: $(cat "$LOG")"

# nix-darwin already removed the plist but left the agent loaded: still booted out.
logged_in_with_agent
rm "$plist"
run 0
[ "$status" = 0 ] || fail "exit $status"
[ ! -e "$STATE/loaded/$label" ] || fail "an agent without its plist stayed loaded"
[ ! -e "$STATE/env/OPENCODE_BINARY" ] || fail "the variable is still set"

# An agent the new generation still provides is left alone, and so is the variable.
logged_in_with_agent
echo plist >"$work/generation/$label.plist"
run 0
[ "$status" = 0 ] || fail "exit $status"
[ -e "$plist" ] && [ -e "$STATE/loaded/$label" ] && [ -e "$STATE/env/OPENCODE_BINARY" ] ||
  fail "touched an agent the generation provides"
[ ! -s "$LOG" ] || fail "ran launchctl for an agent the generation provides: $(cat "$LOG")"
rm "$work/generation/$label.plist"

# The new generation sets OPENCODE_BINARY itself: the agent goes, the variable stays.
run 1
[ "$status" = 0 ] || fail "exit $status"
[ ! -e "$plist" ] || fail "the plist was kept"
[ -e "$STATE/env/OPENCODE_BINARY" ] || fail "a variable the generation sets was unset"

# Logged out: no GUI domain. The plist is removed, nothing is booted out, and it
# is not a failure.
rm -f "$STATE/session" "$STATE/env/OPENCODE_BINARY"
echo plist >"$plist"
run 0
[ "$status" = 0 ] || fail "logged-out run exit $status: $(cat "$work/stderr")"
[ ! -e "$plist" ] || fail "the plist was kept while logged out"
! grep -qE "bootout|getenv|unsetenv" "$LOG" || fail "touched a missing GUI domain: $(cat "$LOG")"

# A bootout that leaves the agent loaded fails the run and keeps the plist.
logged_in_with_agent
FAIL_BOOTOUT=1 run 0
[ "$status" != 0 ] || fail "a failed bootout succeeded"
[ -e "$plist" ] || fail "the plist was removed after a failed bootout"
grep -q "could not unload" "$work/stderr" || fail "no error for the failed bootout"

# An unsetenv that leaves the variable set fails the run.
logged_in_with_agent
FAIL_UNSET=1 run 0
[ "$status" != 0 ] || fail "a failed unsetenv succeeded"
grep -q "still set" "$work/stderr" || fail "no error for the failed unsetenv"

# Probe and read failures are errors, never absence. Each leaves what it could
# not confirm in place and fails the run.
expect_failure() { # <description> <message pattern>
  [ "$status" != 0 ] || fail "$1 succeeded"
  grep -q "$2" "$work/stderr" || fail "$1: no error matching '$2': $(cat "$work/stderr")"
}
logged_in_with_agent
FAIL_PRINT=gui/501 run 0
expect_failure "a failed GUI domain probe" "print gui/501 failed"
[ -e "$plist" ] && [ -e "$STATE/loaded/$label" ] && [ -e "$STATE/env/OPENCODE_BINARY" ] ||
  fail "a failed GUI domain probe changed something"

logged_in_with_agent
FAIL_PRINT=gui/501/$label run 0
expect_failure "a failed service probe" "print gui/501/$label failed"
[ -e "$plist" ] && [ -e "$STATE/loaded/$label" ] || fail "a failed service probe removed the agent"

logged_in_with_agent
FAIL_PRINT=gui/501/$label FAIL_AFTER_CHANGE=1 run 0
expect_failure "a failed probe after bootout" "print gui/501/$label failed"
[ -e "$plist" ] || fail "the plist was removed when the bootout was not confirmed"

logged_in_with_agent
FAIL_GETENV=1 run 0
expect_failure "a failed getenv" "getenv OPENCODE_BINARY in gui/501 failed"
[ -e "$STATE/env/OPENCODE_BINARY" ] || fail "the variable changed after a failed getenv"

logged_in_with_agent
FAIL_GETENV=1 FAIL_AFTER_CHANGE=1 run 0
expect_failure "a failed getenv after unsetenv" "getenv OPENCODE_BINARY in gui/501 failed"

logged_in_with_agent
FAIL_UNSETENV=1 run 0
expect_failure "a failed unsetenv" "unsetenv OPENCODE_BINARY in gui/501 failed"

echo "opencode cleanup tests passed"
