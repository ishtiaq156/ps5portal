#!/bin/zsh
set -euo pipefail

repo=phantomptr/ps5upload
arch=$(uname -m)
case "$arch" in
  arm64) platform=macos-arm64 ;;
  x86_64) platform=macos-x64 ;;
  *) print -u2 "Unsupported Mac architecture: $arch"; exit 1 ;;
esac

release=$(gh release view --repo "$repo" --json tagName,assets)
tag=$(print -r -- "$release" | jq -r '.tagName')
version=${tag#v}
asset="ps5upload-engine-${version}-${platform}"
digest=$(print -r -- "$release" | jq -r --arg asset "$asset" '.assets[] | select(.name == $asset) | .digest')
if [[ -z "$digest" || "$digest" == null || "$digest" != sha256:* ]]; then
  print -u2 "No SHA-256 digest for $asset in $tag"
  exit 1
fi

root=${0:A:h:h}
mkdir -p "$root/Resources"
expected=${digest#sha256:}
if [[ -f "$root/Resources/ps5upload-engine" ]]; then
  current=$(shasum -a 256 "$root/Resources/ps5upload-engine" | awk '{print $1}')
  if [[ "$current" == "$expected" ]]; then
    print -r -- "$version" > "$root/Resources/engine-version.txt"
    print "Already using latest ps5upload engine $version ($platform)"
    exit 0
  fi
fi
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
gh release download "$tag" --repo "$repo" --pattern "$asset" --dir "$temporary"
actual=$(shasum -a 256 "$temporary/$asset" | awk '{print $1}')
if [[ "$actual" != "$expected" ]]; then
  print -u2 "SHA-256 mismatch for $asset"
  exit 1
fi
chmod +x "$temporary/$asset"
mv -f "$temporary/$asset" "$root/Resources/ps5upload-engine"
print -r -- "$version" > "$root/Resources/engine-version.txt"
print "Using ps5upload engine $version ($platform)"
