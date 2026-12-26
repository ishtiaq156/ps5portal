import CryptoKit
import Foundation

enum ReleaseSignature {
    // The private release key stays outside the source tree.
    private static let publicKey = "Sey0gPfk/7k94St3VU57Y2ZDfY3pW6QUP7cQX41emIY="

    static func verify(_ signature: Data, filename: String, sha256: String) throws {
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: publicKey)!)
        let message = Data("PS5 Portal update v1\n\(filename)\n\(sha256)\n".utf8)
        guard key.isValidSignature(signature, for: message) else { throw UpdateError.signature }
    }
}
