import Foundation

// MARK: - Model

struct ReleaseInfo {
    let version:      String   // e.g. "1.1.0"
    let releaseNotes: String
    let htmlURL:      URL
    let pkgURL:       URL?     // direct download URL for the installer .pkg, nil if not in release assets
    let sigURL:       URL?     // detached ed25519 signature (<pkg>.sig); without it the app will not auto-install
}

enum UpdateFailure: Equatable {
    case network                // no response at all
    case rateLimited            // GitHub 403/429
    case badResponse(Int?)      // non-200, or JSON we can't read

    var message: String {
        switch self {
        case .network:            return "Could not reach GitHub. Check your internet connection and try again."
        case .rateLimited:        return "GitHub is rate-limiting update checks. Try again in a few minutes."
        case .badResponse(let c): return "GitHub sent an unexpected response\(c.map { " (HTTP \($0))" } ?? ""). Try again later."
        }
    }
}

enum UpdateResult {
    case available(ReleaseInfo)
    case upToDate
    case failed(UpdateFailure)
}

// MARK: - UpdateChecker

final class UpdateChecker {

    private let currentVersion: String
    private let releasesURL = URL(string: "https://api.github.com/repos/tinkermesomething/latch/releases/latest")!

    /// Called on main queue when a newer, non-skipped release is found (background/auto checks).
    var onUpdateAvailable: ((ReleaseInfo) -> Void)?

    init() {
        if let versionURL = Bundle.main.url(forResource: "VERSION", withExtension: nil),
           let v = try? String(contentsOf: versionURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           !v.isEmpty {
            currentVersion = v
        } else {
            currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        }
    }

    // MARK: - Public

    /// Background auto-check — only calls `onUpdateAvailable` if a newer non-skipped version exists.
    func checkAsync(skippedVersions: [String]) {
        fetch { [weak self] result in
            guard let self else { return }
            switch result {
            case .available(let info):
                guard !skippedVersions.contains(info.version) else { return }
                self.onUpdateAvailable?(info)
            case .failed(let why):
                log("UpdateChecker: background check failed — \(why)")
            case .upToDate:
                break
            }
        }
    }

    /// Manual check — always delivers a result (update found, up to date, or failed).
    func checkManual(skippedVersions: [String], completion: @escaping (UpdateResult) -> Void) {
        fetch { result in
            if case .available(let info) = result, skippedVersions.contains(info.version) {
                completion(.upToDate)
            } else {
                if case .failed(let why) = result { log("UpdateChecker: manual check failed — \(why)") }
                completion(result)
            }
        }
    }

    // MARK: - Private

    private func fetch(completion: @escaping (UpdateResult) -> Void) {
        var request = URLRequest(url: releasesURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let current = currentVersion

        URLSession.shared.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            let result = UpdateChecker.interpret(data: data, status: status, transportError: error != nil,
                                                 currentVersion: current)
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    /// Pure function (no I/O) so the whole decision path is unit-testable.
    static func interpret(data: Data?, status: Int?, transportError: Bool, currentVersion: String) -> UpdateResult {
        if transportError || (data == nil && status == nil) { return .failed(.network) }
        if status == 403 || status == 429 { return .failed(.rateLimited) }
        guard status == 200, let data else { return .failed(.badResponse(status)) }

        guard
            let json    = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let tagName = json["tag_name"] as? String,
            let htmlStr = json["html_url"] as? String,
            let htmlURL = URL(string: htmlStr)
        else { return .failed(.badResponse(status)) }

        let remote = tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName
        let notes  = json["body"] as? String ?? ""

        // Find the installer .pkg asset (exclude the uninstaller)
        let assets = json["assets"] as? [[String: Any]] ?? []
        let pkgAsset = assets.first {
            let name = $0["name"] as? String ?? ""
            return name.hasSuffix(".pkg") && !name.contains("uninstaller")
        }
        let pkgName  = pkgAsset?["name"] as? String
        let sigAsset = assets.first { ($0["name"] as? String) == pkgName.map { $0 + ".sig" } }
        // Untrusted hosts/paths are dropped here, so the UI falls back to the release page.
        func trusted(_ asset: [String: Any]?) -> URL? {
            (asset?["browser_download_url"] as? String)
                .flatMap { URL(string: $0) }
                .flatMap { UpdateVerifier.isTrustedAssetURL($0) ? $0 : nil }
        }

        guard isNewer(remote, than: currentVersion) else { return .upToDate }
        return .available(ReleaseInfo(version: remote, releaseNotes: notes, htmlURL: htmlURL,
                                      pkgURL: trusted(pkgAsset), sigURL: trusted(sigAsset)))
    }

    /// Semantic version compare — returns true if `a` > `b`.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let av = a.split(separator: ".").compactMap { Int($0) }
        let bv = b.split(separator: ".").compactMap { Int($0) }
        let len = max(av.count, bv.count)
        for i in 0..<len {
            let ai = i < av.count ? av[i] : 0
            let bi = i < bv.count ? bv[i] : 0
            if ai != bi { return ai > bi }
        }
        return false
    }
}
