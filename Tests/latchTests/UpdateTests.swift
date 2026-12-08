import CryptoKit
import XCTest
@testable import latch

final class UpdateVerifierTests: XCTestCase {

    private let payload = Data("pretend this is a pkg".utf8)

    private func makeKey() -> (priv: Curve25519.Signing.PrivateKey, pubB64: String) {
        let k = Curve25519.Signing.PrivateKey()
        return (k, k.publicKey.rawRepresentation.base64EncodedString())
    }

    func testValidSignatureAccepted() throws {
        let (k, pub) = makeKey()
        let sig = try k.signature(for: payload).base64EncodedString()
        XCTAssertTrue(UpdateVerifier.verify(data: payload, signatureBase64: sig, publicKeyBase64: pub))
        // trailing newline (as written by sign-update.swift) must be tolerated
        XCTAssertTrue(UpdateVerifier.verify(data: payload, signatureBase64: sig + "\n", publicKeyBase64: pub))
    }

    func testTamperedDataRejected() throws {
        let (k, pub) = makeKey()
        let sig = try k.signature(for: payload).base64EncodedString()
        var bad = payload; bad[0] ^= 0xFF
        XCTAssertFalse(UpdateVerifier.verify(data: bad, signatureBase64: sig, publicKeyBase64: pub))
    }

    func testSignatureFromOtherKeyRejected() throws {
        let (attacker, _) = makeKey()
        let (_, realPub) = makeKey()
        let sig = try attacker.signature(for: payload).base64EncodedString()
        XCTAssertFalse(UpdateVerifier.verify(data: payload, signatureBase64: sig, publicKeyBase64: realPub))
    }

    func testGarbageInputsRejected() {
        let (_, pub) = makeKey()
        XCTAssertFalse(UpdateVerifier.verify(data: payload, signatureBase64: "", publicKeyBase64: pub))
        XCTAssertFalse(UpdateVerifier.verify(data: payload, signatureBase64: "!!!not base64!!!", publicKeyBase64: pub))
        XCTAssertFalse(UpdateVerifier.verify(data: payload, signatureBase64: "AAAA", publicKeyBase64: pub))
        XCTAssertFalse(UpdateVerifier.verify(data: payload, signatureBase64: "AAAA", publicKeyBase64: "bad"))
    }

    func testEmbeddedPublicKeyIsValid() {
        let raw = Data(base64Encoded: UpdateVerifier.releasePublicKey)
        XCTAssertEqual(raw?.count, 32)
        XCTAssertNotNil(raw.flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) })
    }

    /// End-to-end: a pkg signed by tools/sign-update.swift must verify with the key embedded in the app.
    /// Run: LATCH_E2E_PKG=/path/x.pkg (with /path/x.pkg.sig next to it)
    func testScriptSignedPkgVerifiesWithEmbeddedKey() throws {
        let env = ProcessInfo.processInfo.environment["LATCH_E2E_PKG"]
        try XCTSkipUnless(env != nil, "set LATCH_E2E_PKG to run")
        let path = try XCTUnwrap(env)
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let sig  = try String(contentsOfFile: path + ".sig", encoding: .utf8)
        XCTAssertTrue(UpdateVerifier.verify(data: data, signatureBase64: sig))
        var bad = data; bad[bad.count / 2] ^= 1
        XCTAssertFalse(UpdateVerifier.verify(data: bad, signatureBase64: sig))
    }

    func testTrustedAssetURLs() {
        let base = "https://github.com/tinkermesomething/latch/releases/download/v1.4.0/"
        XCTAssertTrue(UpdateVerifier.isTrustedAssetURL(URL(string: base + "latch-1.4.0.pkg")!))
        XCTAssertFalse(UpdateVerifier.isTrustedAssetURL(URL(string: "http://github.com/tinkermesomething/latch/releases/download/v1/x.pkg")!))
        XCTAssertFalse(UpdateVerifier.isTrustedAssetURL(URL(string: "https://evil.example/tinkermesomething/latch/releases/download/v1/x.pkg")!))
        XCTAssertFalse(UpdateVerifier.isTrustedAssetURL(URL(string: "https://github.com.evil.example/tinkermesomething/latch/releases/download/v1/x.pkg")!))
        XCTAssertFalse(UpdateVerifier.isTrustedAssetURL(URL(string: "https://github.com/someone-else/latch/releases/download/v1/x.pkg")!))
        XCTAssertFalse(UpdateVerifier.isTrustedAssetURL(URL(string: "https://github.com/tinkermesomething/latch-evil/releases/download/v1/x.pkg")!))
    }
}

final class VersionCompareTests: XCTestCase {
    func testIsNewer() {
        XCTAssertTrue(UpdateChecker.isNewer("1.3.4", than: "1.3.3"))
        XCTAssertTrue(UpdateChecker.isNewer("1.10.0", than: "1.9.9"))   // numeric, not lexical
        XCTAssertTrue(UpdateChecker.isNewer("2.0", than: "1.9.9"))
        XCTAssertTrue(UpdateChecker.isNewer("1.3.3.1", than: "1.3.3"))
        XCTAssertFalse(UpdateChecker.isNewer("1.3.3", than: "1.3.3"))
        XCTAssertFalse(UpdateChecker.isNewer("1.3", than: "1.3.0"))
        XCTAssertFalse(UpdateChecker.isNewer("1.3.2", than: "1.3.3"))
    }
}
