# shellcheck shell=bash
# Bump pkgs/windscribe to the current stable macOS DMG. The stable channel
# is tracked through the Homebrew windscribe cask (which records the
# official totallyacdn DMG URL and its SHA-256); the Windscribe GitHub
# releases are the beta channel and are deliberately not followed.
# Downloads the DMG for the cask version, hashes it, and rewrites
# default.nix in place. Aborts without touching the file if the CDN
# does not serve that version.
set -euo pipefail

# Resolve the package file: next to this script when run from the
# checkout, else relative to the working directory / git top level
# (the built updateScript wrapper lives in the store).
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$here/default.nix" ]; then
  pkg="$here/default.nix"
elif [ -f "pkgs/windscribe/default.nix" ]; then
  pkg="$PWD/pkgs/windscribe/default.nix"
else
  pkg="$(git rev-parse --show-toplevel)/pkgs/windscribe/default.nix"
fi

current="$(sed -n 's/^[[:space:]]*version = "\([^"]*\)".*/\1/p' "$pkg" | head -n1)"
old_hash="$(sed -n 's/^[[:space:]]*hash = "\(sha256-[^"]*\)".*/\1/p' "$pkg" | head -n1)"

latest="$(curl -fsSL https://formulae.brew.sh/api/cask/windscribe.json | jq -r .version)"

if [ "$current" = "$latest" ]; then
  echo "windscribe: already at $current (cask latest $latest)"
  exit 0
fi
echo "windscribe: $current -> $latest (Homebrew cask)"

url="https://deploy.totallyacdn.com/desktop-apps/$latest/Windscribe_${latest}_universal.dmg"
curl -fsSI "$url" >/dev/null

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/windscribe.dmg" "$url"
new_hash="$(nix hash file --sri --type sha256 "$tmp/windscribe.dmg")"

sed -i "s|version = \"$current\"|version = \"$latest\"|; s|$old_hash|$new_hash|" "$pkg"

echo "windscribe: $pkg updated to $latest"
echo "  hash $old_hash -> $new_hash"
