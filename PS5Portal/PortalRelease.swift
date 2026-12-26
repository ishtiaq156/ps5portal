import Foundation

struct PortalRelease: Equatable, Sendable {
    static let repository = URL(string: "https://github.com/ishtiaq156/ps5portal")!
    static let feed = URL(string: "https://api.github.com/repos/ishtiaq156/ps5portal/releases")!
    static let installedVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"

    let version: String
    let download: URL
    let sha256: String
    let notes: String
    var signatureURL: URL { download.appendingPathExtension("sig") }

    private struct Entry: Decodable {
        let tag_name: String
        let draft: Bool
        let body: String?
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL?
            let digest: String?
        }
    }

    static func newest(in data: Data, newerThan current: String, architecture: String) throws -> PortalRelease? {
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard let installed = parts(current) else { throw UpdateError.invalidRelease }
        var best = installed
        var result: PortalRelease?
        for entry in entries where !entry.draft && entry.tag_name.hasPrefix("v") {
            let version = String(entry.tag_name.dropFirst())
            guard let candidate = parts(version), best.lexicographicallyPrecedes(candidate) else { continue }
            let name = "PS5Portal-\(entry.tag_name)-macOS-\(architecture).zip"
            let url = repository.appendingPathComponent("releases/download/\(entry.tag_name)/\(name)")
            guard entry.assets.contains(where: {
                $0.name == name + ".sig" && $0.browser_download_url == url.appendingPathExtension("sig")
            }), let asset = entry.assets.first(where: { $0.name == name }),
                  asset.browser_download_url == url,
                  let digest = asset.digest, digest.hasPrefix("sha256:") else { continue }
            let hash = String(digest.dropFirst(7)).lowercased()
            guard hash.utf8.count == 64, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { continue }
            best = candidate
            result = PortalRelease(version: version, download: url, sha256: hash, notes: entry.body ?? "")
        }
        return result
    }

    private static func parts(_ version: String) -> [Int]? {
        let fields = version.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3 else { return nil }
        let numbers = fields.compactMap { Int($0) }
        guard numbers.count == 3, numbers.map({ String($0) }).joined(separator: ".") == version,
              numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        return numbers
    }
}

enum UpdateError: LocalizedError {
    case invalidRelease, download, checksum, archive, signature, installation

    var errorDescription: String? {
        switch self {
        case .invalidRelease: "Couldn’t check for updates. Try again later."
        case .download: "The update download failed."
        case .checksum: "The download failed its checksum check."
        case .archive: "The archive doesn’t contain the expected version of PS5 Portal."
        case .signature: "The update’s signature couldn’t be verified."
        case .installation: "Couldn’t prepare the update. Check that you can write to the app’s folder."
        }
    }
}
