#!/usr/bin/env bash
# The allowed signers line (modules/git/allowed-signers.nix) that the git
# module writes as gpg.ssh.allowedSignersFile: ssh-keygen accepts it and
# verifies a git signature made by a throwaway key, and it limits that key to
# the git namespace.
# Usage: allowed-signers.sh <allowed signers file with @key@ for the key> <principal>
set -euo pipefail

template=$1
principal=$2

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

ssh-keygen -q -t ed25519 -N "" -C "" -f "$tmp/key"
read -r type blob _ <"$tmp/key.pub"
line=$(<"$template")
[[ $line == *@key@* ]] || {
  echo "template has no @key@: $line" >&2
  exit 1
}
printf '%s\n' "${line//@key@/$type $blob}" >"$tmp/allowed_signers"
cat "$tmp/allowed_signers"

printf 'tree 0000000000000000000000000000000000000000\n' >"$tmp/msg"

# A git signature by the key verifies for the principal.
ssh-keygen -Y sign -q -n git -f "$tmp/key" "$tmp/msg"
ssh-keygen -Y verify -n git -f "$tmp/allowed_signers" -I "$principal" \
  -s "$tmp/msg.sig" <"$tmp/msg"

# namespaces="git" is honoured: a signature in another namespace is refused.
rm "$tmp/msg.sig"
ssh-keygen -Y sign -q -n file -f "$tmp/key" "$tmp/msg"
if ssh-keygen -Y verify -n file -f "$tmp/allowed_signers" -I "$principal" \
  -s "$tmp/msg.sig" <"$tmp/msg"; then
  echo "a signature outside the git namespace verified" >&2
  exit 1
fi
