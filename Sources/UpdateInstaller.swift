import Foundation

struct UpdateError: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

/// Downloads an update pkg + signature and verifies it before anything reaches disk or Installer.
enum UpdateInstaller {

    typealias Fetcher = (URL) -> Data?

    /// Blocking network fetch (call off the main thread). Returns nil on any non-200 or error.
    static let urlSessionFetch: Fetcher = { url in
        var result: Data?
        let sem = DispatchSemaphore(value: 0)
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { data, resp, error in
            if error == nil, (resp as? HTTPURLResponse)?.statusCode == 200 { result = data }
            sem.signal()
        }.resume()
        sem.wait()
        return result
    }

    /// Verifies in memory, then writes the verified bytes to a fresh owner-only directory.
    /// Writing only after verification closes the swap-between-check-and-open window.
    static func fetchAndVerify(pkgURL: URL, sigURL: URL, version: String,
                               fetch: Fetcher = urlSessionFetch,
                               publicKeyBase64: String = UpdateVerifier.releasePublicKey,
                               tempRoot: URL = FileManager.default.temporaryDirectory) -> Result<URL, UpdateError> {
        guard let pkg = fetch(pkgURL), !pkg.isEmpty else {
            return .failure(UpdateError("Could not download the installer."))
        }
        guard let sigData = fetch(sigURL), let sig = String(data: sigData, encoding: .utf8) else {
            return .failure(UpdateError("Could not download the signature."))
        }
        guard UpdateVerifier.verify(data: pkg, signatureBase64: sig, publicKeyBase64: publicKeyBase64) else {
            return .failure(UpdateError("The installer's signature is invalid."))
        }
        do {
            let dir = tempRoot.appendingPathComponent("latch-update-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            let dest = dir.appendingPathComponent("latch-\(version).pkg")
            try pkg.write(to: dest, options: .atomic)
            return .success(dest)
        } catch {
            return .failure(UpdateError("Could not save the installer: \(error.localizedDescription)"))
        }
    }
}
