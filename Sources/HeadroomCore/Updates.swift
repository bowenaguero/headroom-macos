// SPDX-License-Identifier: MIT
//
// Looks for a newer Headroom on GitHub, after the GNOME extension's
// lib/updates.js. It runs only when a button in Settings is pressed, never in
// the background.
//
// The Release workflow publishes a release only once its zip is attached, so
// the latest release can always be installed.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Parses "1.2.3" or "v1.2.3" into numbers; nil if it is anything else.
public func parseVersion(_ text: String?) -> [Int]? {
    guard var rest = text?.trimmingCharacters(in: .whitespacesAndNewlines)[...] else { return nil }
    if rest.hasPrefix("v") { rest = rest.dropFirst() }
    let parts = rest.split(separator: ".", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { part in part.allSatisfy { ("0"..."9").contains($0) } ? Int(part) : nil }
    return parts.count == 3 && numbers.count == 3 ? numbers : nil
}

/// Whether `candidate` is a later version than `current`; false if either is not a version.
public func isNewer(_ candidate: String?, than current: String?) -> Bool {
    guard let a = parseVersion(candidate), let b = parseVersion(current) else { return false }
    return b.lexicographicallyPrecedes(a)
}

public struct UpdateError: Error, Equatable, LocalizedError, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// What the updater needs from a GitHub release.
public struct AppRelease: Equatable, Sendable {
    public var version: String
    public var page: URL
    public var download: URL
    /// The zip's SHA-256, in lowercase hex.
    public var sha256: String

    public init(version: String, page: URL, download: URL, sha256: String) {
        self.version = version
        self.page = page
        self.download = download
        self.sha256 = sha256
    }

    /// Reads a release from GitHub's API; nil if it has no app zip with a checksum.
    public init?(json: Any) {
        guard let json = json as? [String: Any],
              let version = parseVersion(json["tag_name"] as? String),
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)),
              let assets = json["assets"] as? [[String: Any]],
              let asset = assets.first(where: { $0["name"] as? String == UpdateClient.asset }),
              let download = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)),
              let digest = (asset["digest"] as? String)?.lowercased(), digest.hasPrefix("sha256:") else { return nil }
        let sha256 = String(digest.dropFirst("sha256:".count))
        guard sha256.count == 64, sha256.allSatisfy({ "0123456789abcdef".contains($0) }) else { return nil }
        self.init(version: version.map(String.init).joined(separator: "."), page: page, download: download, sha256: sha256)
    }
}

public struct UpdateClient: Sendable {
    public static let asset = "Headroom-macOS.zip"
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/bowenaguero/headroom-macos/releases/latest")!
    public static let releasesPage = URL(string: "https://github.com/bowenaguero/headroom-macos/releases/latest")!

    let version: String
    let session: URLSession
    let latestURL: URL

    public init(version: String, session: URLSession? = nil, latestURL: URL = UpdateClient.latestReleaseURL) {
        self.version = version
        self.latestURL = latestURL
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.httpAdditionalHeaders = ["User-Agent": "Headroom/\(version) (macOS)"]
            self.session = URLSession(configuration: config)
        }
    }

    /// Asks GitHub for the latest release; nil when this version is current.
    public func check() async throws -> AppRelease? {
        let data = try await get(latestURL, accept: "application/json")
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw UpdateError("GitHub returned a response that is not JSON.")
        }
        let tag = (json as? [String: Any])?["tag_name"] as? String
        if parseVersion(tag) != nil && !isNewer(tag, than: version) { return nil }
        guard let release = AppRelease(json: json) else {
            throw UpdateError("The latest release has no download Headroom can check.")
        }
        return release
    }

    /// Downloads a release's zip. The installer checks it.
    public func download(_ release: AppRelease) async throws -> Data {
        try await get(release.download)
    }

    private func get(_ url: URL, accept: String? = nil) async throws -> Data {
        var request = URLRequest(url: url)
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        let (data, response) = try await session.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return data
        case 404: throw UpdateError("Couldn’t find a public release on GitHub.")
        case 403, 429: throw UpdateError("GitHub is limiting requests from your network. Try again in an hour.")
        case let status: throw UpdateError("GitHub returned HTTP \(status).")
        }
    }
}
