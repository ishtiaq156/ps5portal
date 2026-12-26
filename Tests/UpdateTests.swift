import Foundation

@main
struct UpdateTests {
    static func main() throws {
        let hash = String(repeating: "a", count: 64)
        func entry(_ version: String, arch: String = "arm64", digest: String? = nil,
                   host: String = "github.com", draft: Bool = false) -> [String: Any] {
            let name = "PS5Portal-v\(version)-macOS-\(arch).zip"
            return [
                "tag_name": "v\(version)", "draft": draft, "body": "Release notes",
                "assets": [["name": name, "digest": digest ?? "sha256:\(hash)",
                            "browser_download_url": "https://\(host)/ishtiaq156/ps5portal/releases/download/v\(version)/\(name)"],
                           ["name": name + ".sig", "browser_download_url": "https://\(host)/ishtiaq156/ps5portal/releases/download/v\(version)/\(name).sig"]]
            ]
        }
        let releases = [
            entry("0.9.1"), entry("0.10.0"), entry("1.0.0", draft: true),
            entry("2.0.0", arch: "x86_64"), entry("3.0.0", digest: "sha256:bad"),
            entry("4.0.0", host: "example.org"), entry("5.0.0-beta")
        ]
        let data = try JSONSerialization.data(withJSONObject: releases)
        let arm = try PortalRelease.newest(in: data, newerThan: "0.1.0", architecture: "arm64")
        precondition(arm?.version == "0.10.0" && arm?.notes == "Release notes")
        let intel = try PortalRelease.newest(in: data, newerThan: "0.1.0", architecture: "x86_64")
        precondition(intel?.version == "2.0.0")
        let current = try PortalRelease.newest(in: data, newerThan: "0.10.0", architecture: "arm64")
        precondition(current == nil)
        print("Release selection passed")

        let args = CommandLine.arguments
        if args.count == 1 { return }
        guard args.count == 4 else { throw UpdateError.archive }
        let archive = URL(fileURLWithPath: args[1])
        let release = PortalRelease(version: args[2], download: archive, sha256: args[3], notes: "")
        let signature = try Data(contentsOf: release.signatureURL)
        let prepared = try PreparedUpdate.prepare(archive, release: release, signature: signature)
        do {
            _ = try PreparedUpdate.prepare(archive, release: release, signature: Data(repeating: 0, count: 64))
            preconditionFailure("Accepted a forged release signature")
        } catch UpdateError.signature {}
        defer { prepared.discard() }
        do {
            let bad = PortalRelease(version: release.version, download: archive, sha256: hash, notes: "")
            _ = try PreparedUpdate.prepare(archive, release: bad, signature: signature)
            preconditionFailure("Accepted a mismatched checksum")
        } catch UpdateError.checksum {}
        do {
            let bad = PortalRelease(version: "99.0.0", download: archive, sha256: args[3], notes: "")
            _ = try PreparedUpdate.prepare(archive, release: bad, signature: signature)
            preconditionFailure("Accepted a mismatched version")
        } catch UpdateError.archive {}
        print("Signed archive, checksum and version checks passed")
    }
}
