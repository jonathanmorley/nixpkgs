# shellcheck shell=bash
# Bump pkgs/trajectory to the latest stable GitHub release: download the
# four platform binaries, the three intercept files and the plugin source
# tarball, hash each the way its fetcher does (file hash for fetchurl,
# NAR hash of the stripped tarball tree for fetchFromGitHub), and rewrite
# default.nix in place. Hash methods were validated against the pinned
# 0.6.4 hashes before this script existed.
set -euo pipefail

# Resolve the package file: next to this script when run from the
# checkout, else relative to the working directory / git top level
# (the built updateScript wrapper lives in the store).
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$here/default.nix" ]; then
  pkg="$here/default.nix"
elif [ -f "pkgs/trajectory/default.nix" ]; then
  pkg="$PWD/pkgs/trajectory/default.nix"
else
  pkg="$(git rev-parse --show-toplevel)/pkgs/trajectory/default.nix"
fi

current="$(sed -n 's/^[[:space:]]*version = "\([^"]*\)".*/\1/p' "$pkg" | head -n1)"
latest_json="$(curl -fsSL -H 'Accept: application/vnd.github+json' https://api.github.com/repos/datadog-labs/trajectory/releases/latest)"
latest_tag="$(printf '%s' "$latest_json" | jq -r .tag_name)"
latest="${latest_tag#v}"

if [ "$current" = "$latest" ]; then
  echo "trajectory: already at $current (latest $latest_tag)"
  exit 0
fi
echo "trajectory: $current -> $latest ($latest_tag)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

hash_file() { nix hash file --sri --type sha256 "$1"; }

declare -A new_hash old_hash
platforms=(aarch64-darwin x86_64-darwin x86_64-linux aarch64-linux)
declare -A assets=(
  ["aarch64-darwin"]=trajectory-darwin-arm64
  ["x86_64-darwin"]=trajectory-darwin-amd64
  ["x86_64-linux"]=trajectory-linux-amd64
  ["aarch64-linux"]=trajectory-linux-arm64
)
for platform in "${platforms[@]}"; do
  old_hash[$platform]="$(sed -n "s/^[[:space:]]*$platform = \"\(sha256-[^\"]*\)\".*/\1/p" "$pkg" | head -n1)"
  curl -fsSL -o "$tmp/$platform" "https://github.com/datadog-labs/trajectory/releases/download/$latest_tag/${assets[$platform]}"
  new_hash[$platform]="$(hash_file "$tmp/$platform")"
done

# The four `hash = "sha256-..."` lines in file order: interceptShared,
# bunLlmIntercept, nodeLlmSpy, pluginSource.
mapfile -t named_old < <(sed -n 's/^[[:space:]]*hash = "\(sha256-[^"]*\)".*/\1/p' "$pkg")
named_names=(interceptShared bunLlmIntercept nodeLlmSpy pluginSource)

declare -A fetches=(
  ["interceptShared"]="https://raw.githubusercontent.com/datadog-labs/trajectory/$latest_tag/intercepts/intercept-shared.mjs"
  ["bunLlmIntercept"]="https://raw.githubusercontent.com/datadog-labs/trajectory/$latest_tag/intercepts/bun-llm-intercept.mjs"
  ["nodeLlmSpy"]="https://raw.githubusercontent.com/datadog-labs/trajectory/$latest_tag/intercepts/node-llm-spy.cjs"
)
for i in "${!named_names[@]}"; do
  name="${named_names[$i]}"
  old_hash[$name]="${named_old[$i]}"
  if [ "$name" = pluginSource ]; then
    curl -fsSL -o "$tmp/src.tar.gz" "https://codeload.github.com/datadog-labs/trajectory/tar.gz/refs/tags/$latest_tag"
    mkdir -p "$tmp/src"
    tar xzf "$tmp/src.tar.gz" -C "$tmp/src"
    new_hash[$name]="$(nix hash path --sri --type sha256 "$tmp/src/trajectory-$latest")"
  else
    curl -fsSL -o "$tmp/$name" "${fetches[$name]}"
    new_hash[$name]="$(hash_file "$tmp/$name")"
  fi
done

for key in "${platforms[@]}" "${named_names[@]}"; do
  [ -n "${old_hash[$key]:-}" ] || {
    echo "update.sh: no current hash found for $key in $pkg" >&2
    exit 1
  }
  [ -n "${new_hash[$key]:-}" ] || {
    echo "update.sh: no new hash computed for $key" >&2
    exit 1
  }
done

updated="$(mktemp)"
cp "$pkg" "$updated"
for key in "${platforms[@]}" "${named_names[@]}"; do
  sed -i "s|${old_hash[$key]}|${new_hash[$key]}|g" "$updated"
done
sed -i "s|version = \"$current\"|version = \"$latest\"|" "$updated"
mv "$updated" "$pkg"

echo "trajectory: $pkg updated to $latest"
for key in "${platforms[@]}" "${named_names[@]}"; do
  echo "  $key ${old_hash[$key]} -> ${new_hash[$key]}"
done
