#!/usr/bin/env nix-shell
#!nix-shell -i bash -p curl jq gnused
# Usage: pkgs/osewa/update.sh [version]   (default: latest GitHub release)
set -euo pipefail

repo=rjyo/osewa
nix_file="$(dirname "$(readlink -f "$0")")/default.nix"

version="${1:-$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | jq -r .tag_name)}"
version="${version#v}"
current="$(sed -n 's/^  version = "\(.*\)";/\1/p' "$nix_file")"

if [[ "$version" == "$current" ]]; then
  echo "osewa is already at $version"
  exit 0
fi
echo "osewa: $current -> $version"

prefetch() {
  nix store prefetch-file --json --hash-type sha256 \
    "https://github.com/$repo/releases/download/v$version/$1" | jq -r .hash
}

sed -i "s/^  version = \".*\";/  version = \"$version\";/" "$nix_file"
for asset in osewa-linux-amd64.gz osewa-linux-arm64.gz; do
  hash="$(prefetch "$asset")"
  # The hash line directly follows its asset line.
  sed -i "/asset = \"$asset\";/{n;s|hash = \".*\";|hash = \"$hash\";|}" "$nix_file"
  echo "  $asset: $hash"
done
