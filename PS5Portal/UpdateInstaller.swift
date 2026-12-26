import CryptoKit
import Foundation
import Security

struct PreparedUpdate: Sendable {
    let release: PortalRelease
    let directory: URL
    private let codeHash: Data
    var app: URL { directory.appendingPathComponent("PS5 Portal.app") }

    static func prepare(_ archive: URL, release: PortalRelease, signature: Data) throws -> PreparedUpdate {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent("PS5Portal-\(UUID())")
        try files.createDirectory(at: directory, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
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
            try ReleaseSignature.verify(signature, filename: release.download.lastPathComponent, sha256: release.sha256)
            let extract = Process()
            extract.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            extract.arguments = ["-x", "-k", archive.path, directory.path]
            extract.standardError = FileHandle.nullDevice
            try extract.run()
            extract.waitUntilExit()
            guard extract.terminationStatus == 0 else { throw UpdateError.archive }
            let app = directory.appendingPathComponent("PS5 Portal.app")
            let codeHash = try verify(app, version: release.version)
            return PreparedUpdate(release: release, directory: directory, codeHash: codeHash)
        } catch {
            try? files.removeItem(at: directory)
            throw error
        }
    }

    func discard() {
        try? FileManager.default.removeItem(at: directory)
    }

    private static func verify(_ app: URL, version: String) throws -> Data {
        guard try app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              let bundle = Bundle(url: app), bundle.bundleIdentifier == "com.ps5portal.mac",
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == version else {
            throw UpdateError.archive
        }
        var candidate: SecStaticCode?
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &candidate) == errSecSuccess, let candidate,
              SecStaticCodeCheckValidity(candidate, flags, nil) == errSecSuccess,
              SecCodeCopySigningInformation(candidate, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let fields = info as? [String: Any],
              let hash = fields[kSecCodeInfoUnique as String] as? Data else {
            throw UpdateError.signature
        }
        return hash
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
            guard try Self.verify(replacement, version: release.version) == codeHash else {
                throw UpdateError.signature
            }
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
