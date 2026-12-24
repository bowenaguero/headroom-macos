// SPDX-License-Identifier: MIT
// After the GNOME extension's tests/updates.test.js.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import HeadroomCore

private let sha = String(repeating: "ab", count: 32)

private func releaseBody(tag: String = "v0.10.0", asset: String = "Headroom-macOS.zip", digest: String = "\"sha256:\(sha)\"") -> String {
    """
    {"tag_name": "\(tag)", "html_url": "https://stub.test/page",
     "assets": [{"name": "Headroom-macOS.zip.sha256"},
                {"name": "\(asset)", "digest": \(digest), "browser_download_url": "https://stub.test/zip"}]}
    """
}

final class UpdatesTests: XCTestCase {
    override func setUp() {
        StubProtocol.routes = [:]
        StubProtocol.requests = []
    }

    private func client(_ version: String) -> UpdateClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return UpdateClient(version: version, session: URLSession(configuration: config), latestURL: URL(string: "https://stub.test/latest")!)
    }

    private func assertFails(_ contains: String, _ body: () async throws -> Void) async {
        do {
            try await body()
            XCTFail("expected an error with “\(contains)”")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains(contains), "unexpected \(error.localizedDescription)")
        }
    }

    func testVersionsCompareAsNumbers() {
        XCTAssertEqual(parseVersion("v1.2.3"), [1, 2, 3])
        for text in ["1.2", "1.2.3.4", "v1.2.3-rc1", "1..3", "1.+2.3", "", nil] { XCTAssertNil(parseVersion(text)) }
        XCTAssertTrue(isNewer("0.10.0", than: "0.9.9"))
        XCTAssertTrue(isNewer("1.0.0", than: "0.99.0"))
        XCTAssertTrue(isNewer("v0.3.1", than: "0.3.0"))
        XCTAssertFalse(isNewer("0.3.0", than: "0.3.0"))
        XCTAssertFalse(isNewer("0.9.0", than: "0.10.0"))
        XCTAssertFalse(isNewer(nil, than: "0.3.0"))
    }

    func testCheckFindsANewerRelease() async throws {
        StubProtocol.routes["/latest"] = .init(status: 200, body: releaseBody())
        let found = try await client("0.9.0").check()
        XCTAssertEqual(found, AppRelease(version: "0.10.0", page: URL(string: "https://stub.test/page")!,
                                         download: URL(string: "https://stub.test/zip")!, sha256: sha))
    }

    func testUpToDateOrAhead() async throws {
        StubProtocol.routes["/latest"] = .init(status: 200, body: releaseBody())
        for version in ["0.10.0", "0.11.0"] {
            let found = try await client(version).check()
            XCTAssertNil(found)
        }
    }

    func testReleaseWithoutZipOrChecksumIsRefused() async {
        for body in [releaseBody(asset: "other.zip"), releaseBody(digest: "null"), releaseBody(digest: "\"sha256:zz\""), "{}"] {
            StubProtocol.routes["/latest"] = .init(status: 200, body: body)
            await assertFails("no download") { _ = try await client("0.9.0").check() }
        }
    }

    func testHTTPErrorsReadAsSentences() async {
        await assertFails("Couldn’t find a public release") { _ = try await client("0.9.0").check() }
        for (status, text) in [(403, "limiting requests"), (429, "limiting requests"), (500, "HTTP 500")] {
            StubProtocol.routes["/latest"] = .init(status: status, body: "{}")
            await assertFails(text) { _ = try await client("0.9.0").check() }
        }
    }
}

#if os(macOS)
import CryptoKit

/// Swaps small signed apps in a temporary folder.
final class AppInstallerTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(tool) \(arguments)")
    }

    private func makeApp(in name: String, version: String, id: String = "test.headroom", minimum: String = "13.0") throws -> URL {
        let app = folder.appendingPathComponent("\(name)/Headroom.app")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appendingPathComponent("Headroom"))
        let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "Headroom",
                    "CFBundlePackageType": "APPL", "LSMinimumSystemVersion": minimum]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try run("/usr/bin/codesign", "--force", "--sign", "-", app.path)
        return app
    }

    private func pack(_ app: URL, version: String) throws -> (Data, AppRelease) {
        let zip = folder.appendingPathComponent("\(UUID().uuidString).zip")
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path)
        let data = try Data(contentsOf: zip)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let page = URL(string: "https://stub.test")!
        return (data, AppRelease(version: version, page: page, download: page, sha256: digest))
    }

    private func version(_ app: URL) -> String? { AppInstaller.info(app)?["CFBundleShortVersionString"] as? String }

    func testReplacesTheApp() throws {
        let app = try makeApp(in: "installed", version: "0.1.0")
        let (zip, release) = try pack(makeApp(in: "new", version: "0.2.0"), version: "0.2.0")
        let installer = AppInstaller(app: app)
        XCTAssertTrue(installer.canReplace)
        try installer.install(zip: zip, release: release)
        XCTAssertEqual(version(app), "0.2.0")
        try run("/usr/bin/codesign", "--verify", "--strict", app.path)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path), ["Headroom.app"])
    }

    func testBadDownloadsLeaveTheAppAlone() throws {
        let app = try makeApp(in: "installed", version: "0.1.0")
        let installer = AppInstaller(app: app)

        var (zip, release) = try pack(makeApp(in: "good", version: "0.2.0"), version: "0.2.0")
        release.sha256 = sha
        XCTAssertThrowsError(try installer.install(zip: zip, release: release)) { XCTAssertTrue($0.localizedDescription.contains("checksum")) }

        (zip, release) = try pack(makeApp(in: "other", version: "0.2.0", id: "test.other"), version: "0.2.0")
        XCTAssertThrowsError(try installer.install(zip: zip, release: release)) { XCTAssertTrue($0.localizedDescription.contains("isn’t Headroom")) }

        (zip, release) = try pack(makeApp(in: "future", version: "0.2.0", minimum: "99.0"), version: "0.2.0")
        XCTAssertThrowsError(try installer.install(zip: zip, release: release)) { XCTAssertTrue($0.localizedDescription.contains("needs macOS 99.0")) }

        let tampered = try makeApp(in: "tampered", version: "0.2.0")
        let resources = tampered.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: resources.appendingPathComponent("added"))
        (zip, release) = try pack(tampered, version: "0.2.0")
        XCTAssertThrowsError(try installer.install(zip: zip, release: release)) { XCTAssertTrue($0.localizedDescription.contains("signature")) }

        XCTAssertEqual(version(app), "0.1.0")
    }

    func testOnlyAnAppInAWritableFolderCanBeReplaced() {
        XCTAssertFalse(AppInstaller(app: folder).canReplace)
        XCTAssertFalse(AppInstaller(app: URL(fileURLWithPath: "/System/Applications/Calculator.app")).canReplace)
        XCTAssertFalse(AppInstaller(app: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/y/d/Headroom.app")).canReplace)
    }
}
#endif
