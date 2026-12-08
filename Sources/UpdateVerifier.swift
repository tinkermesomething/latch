import CryptoKit
import Foundation

/// Verifies that an update package was signed by the latch release key.
/// A hash published next to the pkg would not help: whoever can replace the pkg can replace the hash.
/// The public key lives in the app binary, so an attacker needs the private key (held outside GitHub assets).
enum UpdateVerifier {

    /// Public half of the release signing key. Regenerate with `swift tools/sign-update.swift keygen`.
    static let releasePublicKey = "GTmk+JRTSOwIRryd38TUBJWSuYyhH0SyVwIj0N8UxZw="

    /// Only https downloads from this repo's GitHub release assets are trusted as a source.
    static func isTrustedAssetURL(_ url: URL) -> Bool {
        url.scheme == "https"
            && url.host == "github.com"
            && url.path.hasPrefix("/tinkermesomething/latch/releases/download/")
    }

    /// - Parameters:
    ///   - data: the raw pkg bytes
    ///   - signatureBase64: contents of the `.sig` asset (whitespace tolerated)
    ///   - publicKeyBase64: defaults to the embedded release key; overridable for tests
    static func verify(data: Data, signatureBase64: String, publicKeyBase64: String = releasePublicKey) -> Bool {
        guard let keyRaw = Data(base64Encoded: publicKeyBase64),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyRaw),
              let sig = Data(base64Encoded: signatureBase64.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return false }
        return key.isValidSignature(sig, for: data)
    }
}
