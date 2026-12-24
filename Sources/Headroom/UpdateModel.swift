// SPDX-License-Identifier: MIT
//
// The running version, and the state behind Settings → General → About.

import AppKit
import HeadroomCore

@MainActor
final class UpdateModel: ObservableObject {
    enum State {
        case idle, checking, current
        case available(AppRelease)
        case installing(AppRelease)
        case failed(String)
    }

    @Published var state = State.idle

    static let version: String = {
        #if DEBUG
        // `swift run` has no app bundle; read it from the source tree.
        if Bundle.main.bundleURL.pathExtension != "app" {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            if let text = try? String(contentsOf: root.appendingPathComponent("VERSION"), encoding: .utf8) {
                return text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        #endif
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }()

    private let client = UpdateClient(version: UpdateModel.version)
    private let installer = AppInstaller(app: Bundle.main.bundleURL)

    /// Settable for snapshots.
    lazy var canInstall = installer.canReplace

    func check() {
        state = .checking
        Task {
            do {
                state = try await client.check().map(State.available) ?? .current
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    /// Installs a release and restarts into it.
    func install(_ release: AppRelease) {
        state = .installing(release)
        let client = self.client, installer = self.installer
        Task {
            do {
                let zip = try await client.download(release)
                try await Task.detached { try installer.install(zip: zip, release: release) }.value
                try installer.reopenAfterQuit()
                NSApp.terminate(nil)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}
