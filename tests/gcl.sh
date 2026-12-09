#!/usr/bin/env bash
# The gcl alias (modules/git/home.nix): it clones over HTTPS whatever form of
# GitHub URL it is given. https://github.com/ is redirected to local bare
# repos, so no network is used; the clone's origin keeps the URL gcl passed.
# Usage: gcl.sh <file holding the alias text> <zsh>
set -euo pipefail

alias_text=$(<"$1")
zsh=$2

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" "url.file://$tmp/remote/.insteadOf" https://github.com/
git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main
for repo in o/ssh o/https o/https-git; do
  git init --quiet --bare "$tmp/remote/$repo.git"
done

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

gcl() {
  "$zsh" -fc "$alias_text $1"
}

clones() {
  local url=$1 dir=$2
  gcl "$url" >/dev/null 2>&1 || fail "gcl $url exited $?"
  local origin
  origin=$(git -C "$HOME/Developer/$dir" config --get remote.origin.url) || fail "gcl $url: no clone at ~/Developer/$dir"
  [ "$origin" = "https://github.com/$dir.git" ] || fail "gcl $url: origin is $origin, want https://github.com/$dir.git"
  echo "ok: gcl $url clones https://github.com/$dir.git"
}

refuses() {
  local url=$1
  if gcl "$url" >/dev/null 2>&1; then fail "gcl $url succeeded"; fi
  echo "ok: gcl $url is refused"
}

clones git@github.com:o/ssh.git o/ssh
clones https://github.com/o/https o/https
clones https://github.com/o/https-git.git/ o/https-git
refuses git@gitlab.com:o/r.git
refuses ssh://git@github.com/o/r.git
[ ! -e "$HOME/Developer/o/r" ] || fail "a refused URL left ~/Developer/o/r"
