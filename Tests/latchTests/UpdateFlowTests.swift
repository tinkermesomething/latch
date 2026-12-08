import CryptoKit
import XCTest
@testable import latch

final class UpdateInterpretTests: XCTestCase {

    private let base = "https://github.com/tinkermesomething/latch/releases/download/v1.4.0/"

    private func release(tag: String = "v1.4.0", assets: [(String, String)]) -> Data {
        let a = assets.map { "{\"name\":\"\($0.0)\",\"browser_download_url\":\"\($0.1)\"}" }.joined(separator: ",")
        return Data("{\"tag_name\":\"\(tag)\",\"html_url\":\"https://github.com/tinkermesomething/latch/releases/tag/\(tag)\",\"body\":\"notes\",\"assets\":[\(a)]}".utf8)
    }
    private func interpret(_ d: Data?, status: Int? = 200, err: Bool = false, current: String = "1.3.3") -> UpdateResult {
        UpdateChecker.interpret(data: d, status: status, transportError: err, currentVersion: current)
    }

    func testSignedReleaseYieldsPkgAndSigURLs() {
        let d = release(assets: [("latch-1.4.0.pkg", base + "latch-1.4.0.pkg"),
                                 ("latch-1.4.0.pkg.sig", base + "latch-1.4.0.pkg.sig"),
                                 ("latch-uninstaller-1.4.0.pkg", base + "latch-uninstaller-1.4.0.pkg")])
        guard case .available(let info) = interpret(d) else { return XCTFail("expected available") }
        XCTAssertEqual(info.version, "1.4.0")
        XCTAssertEqual(info.pkgURL?.lastPathComponent, "latch-1.4.0.pkg")      // not the uninstaller
        XCTAssertEqual(info.sigURL?.lastPathComponent, "latch-1.4.0.pkg.sig")
    }

    func testReleaseWithoutSigHasNoSigURL() {
        let d = release(assets: [("latch-1.4.0.pkg", base + "latch-1.4.0.pkg")])
        guard case .available(let info) = interpret(d) else { return XCTFail() }
        XCTAssertNotNil(info.pkgURL); XCTAssertNil(info.sigURL)   // UI will refuse to auto-install
    }

    func testUntrustedAssetHostIsDropped() {
        let evil = "https://evil.example/tinkermesomething/latch/releases/download/v1.4.0/"
        let d = release(assets: [("latch-1.4.0.pkg", evil + "latch-1.4.0.pkg"),
                                 ("latch-1.4.0.pkg.sig", evil + "latch-1.4.0.pkg.sig")])
        guard case .available(let info) = interpret(d) else { return XCTFail() }
        XCTAssertNil(info.pkgURL); XCTAssertNil(info.sigURL)
    }

    func testSigForADifferentPkgNameIsNotUsed() {
        let d = release(assets: [("latch-1.4.0.pkg", base + "latch-1.4.0.pkg"),
                                 ("latch-1.3.0.pkg.sig", base + "latch-1.3.0.pkg.sig")])
        guard case .available(let info) = interpret(d) else { return XCTFail() }
        XCTAssertNil(info.sigURL)
    }

    func testUpToDateAndOlder() {
        let d = release(tag: "v1.3.3", assets: [])
        guard case .upToDate = interpret(d) else { return XCTFail() }
        guard case .upToDate = interpret(release(tag: "v1.0.0", assets: [])) else { return XCTFail() }
    }

    func testFailureModes() {
        XCTAssertEqual(failure(interpret(nil, status: nil, err: true)), .network)
        XCTAssertEqual(failure(interpret(Data(), status: 403)), .rateLimited)
        XCTAssertEqual(failure(interpret(Data(), status: 429)), .rateLimited)
        XCTAssertEqual(failure(interpret(Data(), status: 500)), .badResponse(500))
        XCTAssertEqual(failure(interpret(Data("not json".utf8))), .badResponse(200))
        XCTAssertEqual(failure(interpret(Data("{\"tag_name\":\"v9\"}".utf8))), .badResponse(200)) // missing html_url
    }

    private func failure(_ r: UpdateResult) -> UpdateFailure? { if case .failed(let f) = r { return f }; return nil }
}

final class UpdateInstallerTests: XCTestCase {

    private let pkgURL = URL(string: "https://github.com/tinkermesomething/latch/releases/download/v1/latch-1.pkg")!
    private let sigURL = URL(string: "https://github.com/tinkermesomething/latch/releases/download/v1/latch-1.pkg.sig")!
    private let pkg = Data("fake-pkg-bytes".utf8)
    private var root: URL!
    private let key = Curve25519.Signing.PrivateKey()
    private var pub: String { key.publicKey.rawRepresentation.base64EncodedString() }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("latch-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func run(pkgData: Data?, sig: String?, publicKey: String? = nil) -> Result<URL, UpdateError> {
        UpdateInstaller.fetchAndVerify(pkgURL: pkgURL, sigURL: sigURL, version: "1",
            fetch: { $0 == self.pkgURL ? pkgData : sig.map { Data($0.utf8) } },
            publicKeyBase64: publicKey ?? pub, tempRoot: root)
    }
    private var leftovers: [String] { (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [] }

    func testValidSignatureWritesPrivateFile() throws {
        let sig = try key.signature(for: pkg).base64EncodedString()
        guard case .success(let path) = run(pkgData: pkg, sig: sig) else { return XCTFail("expected success") }
        XCTAssertEqual(try Data(contentsOf: path), pkg)
        XCTAssertEqual(path.lastPathComponent, "latch-1.pkg")
        let mode = try FileManager.default.attributesOfItem(atPath: path.deletingLastPathComponent().path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o700)
    }

    func testBadSignatureWritesNothing() throws {
        let other = try Curve25519.Signing.PrivateKey().signature(for: pkg).base64EncodedString()
        guard case .failure = run(pkgData: pkg, sig: other) else { return XCTFail("must reject") }
        XCTAssertTrue(leftovers.isEmpty, "nothing may be written before verification passes: \(leftovers)")
    }

    func testTamperedPkgWritesNothing() throws {
        let sig = try key.signature(for: pkg).base64EncodedString()
        guard case .failure = run(pkgData: Data("tampered".utf8), sig: sig) else { return XCTFail() }
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testMissingPieceFailsClosed() throws {
        let sig = try key.signature(for: pkg).base64EncodedString()
        guard case .failure = run(pkgData: nil, sig: sig) else { return XCTFail("no pkg") }
        guard case .failure = run(pkgData: Data(), sig: sig) else { return XCTFail("empty pkg") }
        guard case .failure = run(pkgData: pkg, sig: nil) else { return XCTFail("no sig") }
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testWrongEmbeddedKeyRejectsOtherwiseValidSignature() throws {
        let sig = try key.signature(for: pkg).base64EncodedString()
        let otherPub = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        guard case .failure = run(pkgData: pkg, sig: sig, publicKey: otherPub) else { return XCTFail() }
        XCTAssertTrue(leftovers.isEmpty)
    }
}
