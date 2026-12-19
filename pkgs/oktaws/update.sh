# shellcheck shell=bash
# Bump pkgs/oktaws to the latest stable GitHub release: download the
# four platform tarballs, verify each against its .sha256 sidecar,
# hash them, and rewrite default.nix in place.
set -euo pipefail

# Resolve the package file: next to this script when run from the
# checkout, else relative to the working directory / git top level
# (the built updateScript wrapper lives in the store).
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$here/default.nix" ]; then
  pkg="$here/default.nix"
elif [ -f "pkgs/oktaws/default.nix" ]; then
  pkg="$PWD/pkgs/oktaws/default.nix"
else
  pkg="$(git rev-parse --show-toplevel)/pkgs/oktaws/default.nix"
fi

current="$(sed -n 's/^[[:space:]]*version = "\([^"]*\)".*/\1/p' "$pkg" | head -n1)"
latest_tag="$(curl -fsSL -H 'Accept: application/vnd.github+json' https://api.github.com/repos/jonathanmorley/oktaws/releases/latest | jq -r .tag_name)"
latest="${latest_tag#v}"

if [ "$current" = "$latest" ]; then
  echo "oktaws: already at $current (latest $latest_tag)"
  exit 0
fi
echo "oktaws: $current -> $latest ($latest_tag)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

declare -A new_hash old_hash
platforms=(aarch64-darwin x86_64-darwin aarch64-linux x86_64-linux)
declare -A assets=(
  ["aarch64-darwin"]=oktaws-aarch64-apple-darwin.tar.xz
  ["x86_64-darwin"]=oktaws-x86_64-apple-darwin.tar.xz
  ["aarch64-linux"]=oktaws-aarch64-unknown-linux-gnu.tar.xz
  ["x86_64-linux"]=oktaws-x86_64-unknown-linux-gnu.tar.xz
)
for platform in "${platforms[@]}"; do
  old_hash[$platform]="$(sed -n "s/^[[:space:]]*$platform = \"\(sha256-[^\"]*\)\".*/\1/p" "$pkg" | head -n1)"
  asset="${assets[$platform]}"
  curl -fsSL -o "$tmp/$asset" "https://github.com/jonathanmorley/oktaws/releases/download/$latest_tag/$asset"
  hex="$(nix hash file --base16 --type sha256 "$tmp/$asset")"
  sidecar="$(curl -fsSL "https://github.com/jonathanmorley/oktaws/releases/download/$latest_tag/$asset.sha256" | awk '{print $1}')"
  [ "$hex" = "$sidecar" ] || {
    echo "update.sh: $asset hash $hex != sidecar $sidecar" >&2
    exit 1
  }
  new_hash[$platform]="$(nix hash file --sri --type sha256 "$tmp/$asset")"
done

updated="$(mktemp)"
cp "$pkg" "$updated"
for platform in "${platforms[@]}"; do
  sed -i "s|${old_hash[$platform]}|${new_hash[$platform]}|g" "$updated"
done
sed -i "s|version = \"$current\"|version = \"$latest\"|" "$updated"
mv "$updated" "$pkg"

echo "oktaws: $pkg updated to $latest"
for platform in "${platforms[@]}"; do
  echo "  $platform ${old_hash[$platform]} -> ${new_hash[$platform]}"
done
