// SPDX-License-Identifier: MIT
//
// Replaces the running Headroom.app with a downloaded one.
//
// The new app is unpacked and checked next to the old one, then swapped in,
// so a failure at any step leaves the old app in place. Headroom downloads the
// zip itself, so macOS doesn't quarantine it and there is no "Open Anyway"
// step after an update, even for builds that are signed ad hoc.

#if os(macOS)
import CryptoKit
import Foundation
import Security

public struct AppInstaller: Sendable {
    /// The app to replace.
    public let app: URL

    public init(app: URL) { self.app = app }

    /// Whether the app can be replaced where it is. It can't when run outside
    /// a bundle, from a folder the user can't change, or straight from
    /// Downloads, where macOS runs a read-only copy from another path.
    public var canReplace: Bool {
        let files = FileManager.default
        return app.pathExtension == "app" && !app.path.contains("/AppTranslocation/")
            && files.isWritableFile(atPath: app.path)
            && files.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// Checks a downloaded zip and puts the app in it in place of this one.
    /// Blocks until done, so call it off the main thread.
    public func install(zip: Data, release: AppRelease) throws {
        let digest = SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined()
        guard digest == release.sha256 else {
            throw UpdateError("The download didn’t match its checksum, so nothing was installed.")
        }

        let files = FileManager.default
        // On the same volume as the app, so the swap is a rename.
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: folder) }
        let archive = folder.appendingPathComponent(UpdateClient.asset)
        try zip.write(to: archive)
        try unpack(archive, into: folder)

        let new = folder.appendingPathComponent("Headroom.app", isDirectory: true)
        try check(new, version: release.version)
        _ = try files.replaceItemAt(app, withItemAt: new, options: .usingNewMetadataOnly)
    }

    /// Opens the app again once this process has quit. `open` would only bring
    /// the running copy forward, so a small shell waits for it to end.
    public func reopenAfterQuit() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"", "sh",
                             String(ProcessInfo.processInfo.processIdentifier), app.path]
        try process.run()
    }

    private func unpack(_ archive: URL, into folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, folder.path]
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError("The download couldn’t be unpacked.") }
    }

    /// The new app must be Headroom, in the version promised, able to run on
    /// this Mac, and intact.
    private func check(_ new: URL, version: String) throws {
        guard let info = Self.info(new), let identifier = info["CFBundleIdentifier"] as? String,
              identifier == Self.info(app)?["CFBundleIdentifier"] as? String,
              info["CFBundleShortVersionString"] as? String == version else {
            throw UpdateError("The download isn’t Headroom \(version), so nothing was installed.")
        }
        if let minimum = info["LSMinimumSystemVersion"] as? String {
            let parts = minimum.split(separator: ".").map { Int($0) ?? 0 } + [0, 0, 0]
            let system = OperatingSystemVersion(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2])
            guard ProcessInfo.processInfo.isOperatingSystemAtLeast(system) else {
                throw UpdateError("Version \(version) needs macOS \(minimum) or later.")
            }
        }
        guard let code = Self.staticCode(new),
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate), nil) == errSecSuccess else {
            throw UpdateError("The download’s signature isn’t valid, so nothing was installed.")
        }
        // Ad hoc signatures have no team. Once a copy is signed with a
        // Developer ID, only the same developer's builds can replace it.
        if let team = Self.team(app), Self.team(new) != team {
            throw UpdateError("The download is signed by someone else, so nothing was installed.")
        }
    }

    /// Read from the file, since Bundle caches what it read before a swap.
    static func info(_ app: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    private static func staticCode(_ app: URL) -> SecStaticCode? {
        var code: SecStaticCode?
        return SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess ? code : nil
    }

    private static func team(_ app: URL) -> String? {
        var info: CFDictionary?
        guard let code = staticCode(app),
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
#endif
