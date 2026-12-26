#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
testapp="$stage/PS5 Portal.app"
mkdir -p "$testapp/Contents/MacOS"
cp PS5Portal/Info.plist "$testapp/Contents/Info.plist"
plist="$testapp/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleExecutable PS5 Portal' -c 'Set :CFBundleIdentifier com.ps5portal.mac' "$plist"
swiftc -swift-version 6 -warnings-as-errors PS5Portal/PortalRelease.swift PS5Portal/ReleaseSignature.swift PS5Portal/UpdateInstaller.swift \
  Tests/UpdateTests.swift -o "$testapp/Contents/MacOS/PS5 Portal"
if [[ $# -eq 0 ]]; then
  "$testapp/Contents/MacOS/PS5 Portal"
else
  [[ $# -eq 2 ]] || { print -u2 "Usage: $0 [signing-identity archive]"; exit 2; }
  codesign --force --sign "$1" --timestamp=none "$testapp"
  version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")
  digest=$(shasum -a 256 "$2" | awk '{print $1}')
  "$testapp/Contents/MacOS/PS5 Portal" "$2" "$version" "$digest"
fi
