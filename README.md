# PS5 Portal

A native macOS app for discovering a PS5 on your local network and checking its connection through [PS5Upload](https://github.com/phantomptr/ps5upload). The current version covers login, saved consoles and a read-only dashboard. File browsing and transfers are planned.

[Changelog](CHANGELOG.md) · [Releases](https://github.com/ishtiaq156/ps5portal/releases)

## Connect a PS5

Use macOS 14 or later and a PS5 running a compatible PS5Upload helper on the same network.

1. Open PS5 Portal and allow Local Network access. If you previously declined, turn on PS5 Portal in System Settings → Privacy & Security → Local Network.
2. Choose **Log In** beside a console. Use **Login via IP…** for manual entry. On the PS5, find the IPv4 address under Settings → Network → Connection Status → View Connection Status.
3. Check the console name, connection result and helper version on Dashboard. The sidebar shows the active PS5 profile when available. Use the logout icon to return to Login.

A successful login adds the console to **Known Consoles**. Its menu offers **Rename…** and **Auto Login**. Only one console can be the launch default. Portal matches saved entries by IP, so a changed address can create a second entry. Names and preferences stay on the Mac.

## Updates

Choose **Check for Updates…** in the app menu or use the refresh button beside the version in About. Portal also checks GitHub quietly on launch and every six hours while open. A newer compatible build offers release notes, a cancellable download and **Install & Restart**. The app verifies the ZIP checksum, bundle identifier, version and signing identity before offering installation.

## Build from source

Install Xcode with Swift 6, XcodeGen, GitHub CLI and jq. Authenticate with `gh auth login`. Run these commands from the repository root.

```sh
scripts/update-engine.sh
xcodegen generate
open PS5Portal.xcodeproj
```

Build the PS5Portal scheme for the host Mac. Fetch the engine before generating the project so XcodeGen includes the executable and version marker. The build checks for newer releases and verifies the GitHub SHA-256 digest. The engine runs on loopback and uses a separate Application Support directory.

For a signed local install, quit Portal and run `scripts/install-signed-mac.sh <signing-identity>` using an Apple Development identity from `security find-identity -v -p codesigning`. Launch the copy in Applications for permission testing. If the system retains stale entries, macOS 27.2 and later offers Remove in the Local Network pane. Add the signed app again if needed.

## Release checks

- Update both version fields in `PS5Portal/Info.plist` and add a matching `## X.Y.Z` entry to CHANGELOG.md.
- Run `scripts/test-updates.sh` and `scripts/install-signed-mac.sh <signing-identity> --archive` on each supported architecture. The archive command builds, signs, packages upstream notices and verifies the extracted app without installing it.
- Run `scripts/test-updates.sh <signing-identity> <archive>` against the resulting ZIP. Test discovery, login, logout and update recovery on a separate install.
- Use the tag `vX.Y.Z` and the exact archive name `PS5Portal-vX.Y.Z-macOS-arm64.zip` or `PS5Portal-vX.Y.Z-macOS-x86_64.zip`. Keep versions immutable. Confirm the GitHub asset digest matches the local hash. Keep the same signing identity across releases.
- Review the distribution signature, notarization and upstream source and license notices before publishing a binary. Local development signing is intended for testing.

PS5 Portal is an independent project. The bundled engine comes from [PS5Upload](https://github.com/phantomptr/ps5upload), with its [GPL v3 license](https://github.com/phantomptr/ps5upload/blob/main/LICENSE) and [third-party notices](https://github.com/phantomptr/ps5upload/tree/main/LICENSES). About links to the exact engine release.
