import XCTest
@testable import latch

/// Run against a throwaway dir so the real ~/.config/latch is never touched:
///   LATCH_CONFIG_DIR=$(mktemp -d)/latch swift test
/// CONFIG_DIR is a global resolved once per process; these tests refuse to run without the override.
final class ConfigPermissionsTests: XCTestCase {

    private func mode(_ url: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    private func requireSandboxedConfigDir() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LATCH_CONFIG_DIR"] != nil,
                          "LATCH_CONFIG_DIR not set — refusing to touch real config")
    }

    func testLegacyLoosePermissionsAreTightenedAndSaveStaysPrivate() throws {
        try requireSandboxedConfigDir()

        let fm = FileManager.default
        try? fm.removeItem(at: CONFIG_DIR)
        // Simulate a config written by an older version: dir 0755, file 0644
        try fm.createDirectory(at: CONFIG_DIR, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o755])
        try Data("{}".utf8).write(to: CONFIG_URL)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: CONFIG_URL.path)

        let mgr = ConfigManager()          // init must tighten
        XCTAssertEqual(try mode(CONFIG_DIR), 0o700)
        XCTAssertEqual(try mode(CONFIG_URL), 0o600)

        mgr.skipVersion("9.9.9")           // save() must keep 0600 after the atomic replace
        XCTAssertEqual(try mode(CONFIG_URL), 0o600)
        XCTAssertFalse(fm.fileExists(atPath: CONFIG_DIR.appendingPathComponent("config.json.tmp").path))
    }

    func testFreshInstallCreatesPrivateDir() throws {
        try requireSandboxedConfigDir()
        try? FileManager.default.removeItem(at: CONFIG_DIR)
        let mgr = ConfigManager()
        mgr.skipVersion("1.0.0")
        XCTAssertEqual(try mode(CONFIG_DIR), 0o700)
        XCTAssertEqual(try mode(CONFIG_URL), 0o600)
    }
}
