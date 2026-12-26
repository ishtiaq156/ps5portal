import CryptoKit
import Foundation
import Security

struct PreparedUpdate: Sendable {
    let release: PortalRelease
    let directory: URL
    var app: URL { directory.appendingPathComponent("PS5 Portal.app") }

    static func prepare(_ archive: URL, release: PortalRelease) throws -> PreparedUpdate {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent("PS5Portal-\(UUID())")
        try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        let update = PreparedUpdate(release: release, directory: directory)
        do {
            let file = try FileHandle(forReadingFrom: archive)
            defer { try? file.close() }
            var hash = SHA256()
            while let bytes = try file.read(upToCount: 1024 * 1024), !bytes.isEmpty {
                hash.update(data: bytes)
            }
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == release.sha256 else {
                throw UpdateError.checksum
            }
            let extract = Process()
            extract.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            extract.arguments = ["-x", "-k", archive.path, directory.path]
            extract.standardError = FileHandle.nullDevice
            try extract.run()
            extract.waitUntilExit()
            guard extract.terminationStatus == 0 else { throw UpdateError.archive }
            try update.verify(update.app)
            return update
        } catch {
            update.discard()
            throw error
        }
    }

    func discard() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func verify(_ app: URL) throws {
        guard try app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              let bundle = Bundle(url: app), bundle.bundleIdentifier == "com.ps5portal.mac",
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == release.version else {
            throw UpdateError.archive
        }
        var current: SecCode?
        var original: SecStaticCode?
        var requirement: SecRequirement?
        var candidate: SecStaticCode?
        guard SecCodeCopySelf([], &current) == errSecSuccess, let current,
              SecCodeCopyStaticCode(current, [], &original) == errSecSuccess, let original,
              SecCodeCopyDesignatedRequirement(original, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &candidate) == errSecSuccess, let candidate,
              SecStaticCodeCheckValidity(candidate, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures),
                                         requirement) == errSecSuccess,
              let team = signingTeam(original), !team.isEmpty, team == signingTeam(candidate) else {
            throw UpdateError.signature
        }
    }

    private func signingTeam(_ code: SecStaticCode) -> String? {
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let fields = info as? [String: Any] else { return nil }
        return fields[kSecCodeInfoTeamIdentifier as String] as? String
    }

    func install() throws {
        let current = Bundle.main.bundleURL.standardizedFileURL
        guard current.lastPathComponent == "PS5 Portal.app",
              try current.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
            throw UpdateError.installation
        }
        let parent = current.deletingLastPathComponent()
        let replacement = parent.appendingPathComponent(".PS5Portal-update-\(UUID()).app")
        let backup = parent.appendingPathComponent(".PS5Portal-backup-\(UUID()).app")
        do {
            try FileManager.default.copyItem(at: app, to: replacement)
            try verify(replacement)
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/sh")
            helper.arguments = ["-c", Self.swap, "portal-update", current.path, replacement.path,
                                backup.path, String(ProcessInfo.processInfo.processIdentifier), directory.path]
            helper.standardInput = FileHandle.nullDevice
            helper.standardOutput = FileHandle.nullDevice
            helper.standardError = FileHandle.nullDevice
            try helper.run()
        } catch {
            try? FileManager.default.removeItem(at: replacement)
            throw error
        }
    }

    // Keep both bundles on the same volume. Pass paths as arguments, never as shell source.
    static let swap = """
        old="$1"
        new="$2"
        backup="$3"
        pid="$4"
        work="$5"
        for i in $(/usr/bin/seq 1 300); do
            /bin/kill -0 "$pid" 2>/dev/null || break
            /bin/sleep 0.2
        done
        if /bin/kill -0 "$pid" 2>/dev/null; then exit 1; fi
        if /bin/mv "$old" "$backup"; then
            if /bin/mv "$new" "$old"; then
                if /usr/bin/open -a "$old"; then
                    /bin/rm -rf "$backup" "$work"
                    exit 0
                fi
                /bin/mv "$old" "$new" || exit 1
            fi
            /bin/mv "$backup" "$old" || exit 1
        fi
        /usr/bin/open -a "$old"
        exit 1
        """
}
