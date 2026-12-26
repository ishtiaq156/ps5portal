#!/bin/zsh
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || ( $# -eq 2 && $2 != --archive ) ]]; then
  print -u2 "Usage: $0 <Apple Development signing identity or SHA-1> [--archive]"
  exit 2
fi

identity=$1
if [[ ${2:-} == --archive && "$identity" != "-" ]]; then
  print -u2 'Use - --archive for a public ad hoc build. Keep development certificates private.'
  exit 1
fi
root=${0:A:h:h}
cd "$root"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
installed='/Applications/PS5 Portal.app'
if [[ ${2:-} != --archive ]] && pgrep -f '^/Applications/PS5 Portal.app/Contents/MacOS/PS5 Portal$' >/dev/null; then
  print -u2 'Quit PS5 Portal before installing.'
  exit 1
fi
scripts/update-engine.sh
xcodegen generate
xcodebuild -quiet -project PS5Portal.xcodeproj -scheme PS5Portal \
  -destination "platform=macOS,arch=$(uname -m)" -configuration Release -derivedDataPath "$stage/DerivedData" build CODE_SIGNING_ALLOWED=NO \
  CONFIGURATION_BUILD_DIR="$stage"

signed="$stage/PS5 Portal.app"
iconset="$stage/AppIcon.iconset"
mkdir "$iconset"
source_icons='PS5Portal/Assets.xcassets/AppIcon.appiconset'
cp "$source_icons/icon-16.png" "$iconset/icon_16x16.png"
cp "$source_icons/icon-32.png" "$iconset/icon_16x16@2x.png"
cp "$source_icons/icon-32.png" "$iconset/icon_32x32.png"
cp "$source_icons/icon-64.png" "$iconset/icon_32x32@2x.png"
cp "$source_icons/icon-128.png" "$iconset/icon_128x128.png"
cp "$source_icons/icon-256.png" "$iconset/icon_128x128@2x.png"
cp "$source_icons/icon-256.png" "$iconset/icon_256x256.png"
cp "$source_icons/icon-512.png" "$iconset/icon_256x256@2x.png"
cp "$source_icons/icon-512.png" "$iconset/icon_512x512.png"
cp "$source_icons/icon-1024.png" "$iconset/icon_512x512@2x.png"
iconutil -c icns "$iconset" -o "$signed/Contents/Resources/AppIcon.icns"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$signed/Contents/Info.plist")
engine=$(cat "$signed/Contents/Resources/engine-version.txt")
[[ "$engine" == "$(cat Resources/engine-version.txt)" ]]
[[ -f "$signed/Contents/Resources/CHANGELOG.md" ]]
if [[ ${2:-} == --archive ]]; then
  grep -Fxq "## $version" CHANGELOG.md
  notices="$signed/Contents/Resources/PS5Upload"
  mkdir -p "$notices"
  gh api "repos/phantomptr/ps5upload/tarball/v$engine" > "$stage/upstream.tar.gz"
  tar -xzf "$stage/upstream.tar.gz" -C "$notices" --strip-components 1 '*/LICENSE' '*/LICENSES/*'
  [[ -f "$notices/LICENSE" && -f "$notices/LICENSES/UnRAR-license.txt" ]]
  print -r -- "https://github.com/phantomptr/ps5upload/tree/v$engine" > "$notices/SOURCE.txt"
fi
codesign --force --sign "$identity" --timestamp=none \
  "$signed/Contents/Resources/ps5upload-engine"
codesign --force --sign "$identity" --timestamp=none "$signed"
codesign --verify --deep --strict --verbose=2 "$signed"

if [[ ${2:-} == --archive ]]; then
  mkdir -p dist
  archive="dist/PS5Portal-v$version-macOS-$(uname -m).zip"
  [[ ! -e "$archive" ]] || { print -u2 "Archive already exists. Use a new version."; exit 1; }
  ditto -c -k --keepParent "$signed" "$stage/update.zip"
  ditto -x -k "$stage/update.zip" "$stage/check"
  codesign --verify --strict --deep "$stage/check/PS5 Portal.app"
  mv -n "$stage/update.zip" "$archive"
  digest=$(shasum -a 256 "$archive" | awk '{print $1}')
  key="$HOME/Library/Application Support/PS5Portal/ReleaseSigning/ed25519.pem"
  [[ -f "$key" ]] || { print -u2 'Missing private release key.'; exit 1; }
  printf 'PS5 Portal update v1\n%s\n%s\n' "${archive:t}" "$digest" > "$stage/manifest"
  openssl pkeyutl -sign -rawin -inkey "$key" -in "$stage/manifest" -out "$archive.sig"
  scripts/test-updates.sh - "$archive"
  print "$digest  $archive"
  exit 0
fi
# Replace the bundle as a unit. Merging with ditto can retain obsolete signed resources.
localStage=$(mktemp -d /Applications/.PS5Portal.XXXXXXXX)
ditto "$signed" "$localStage/new.app"
codesign --verify --deep --strict "$localStage/new.app"
if [[ -e "$installed" ]]; then
  mv "$installed" "$localStage/previous.app"
fi
if ! mv "$localStage/new.app" "$installed" || ! codesign --verify --deep --strict "$installed"; then
  if [[ -e "$installed" ]]; then mv "$installed" "$localStage/failed.app"; fi
  if [[ -e "$localStage/previous.app" ]]; then mv "$localStage/previous.app" "$installed"; fi
  print -u2 "Installation failed. Staging directory: $localStage"
  exit 1
fi
rm -rf "$localStage"
print "Installed signed PS5 Portal with engine $(cat Resources/engine-version.txt)"
