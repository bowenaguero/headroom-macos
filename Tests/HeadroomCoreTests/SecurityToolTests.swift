// SPDX-License-Identifier: MIT

import Foundation
import XCTest
@testable import HeadroomCore

final class SecurityToolTests: XCTestCase {
    func testPlainPassword() {
        XCTAssertEqual(decodeSecurityToolPassword("{\"a\": 1}\n"), "{\"a\": 1}")
        XCTAssertEqual(decodeSecurityToolPassword("\n"), "")
    }

    func testHexPassword() {
        let json = "{\"org\": \"Café\"}"
        let hex = json.utf8.map { String(format: "%02x", Int($0)) }.joined()
        XCTAssertEqual(decodeSecurityToolPassword(hex + "\n"), json)
        XCTAssertEqual(decodeSecurityToolPassword(hex.uppercased()), json)
    }

    #if os(macOS)
    private let service = "Headroom test credentials"
    private var keychain = ""

    override func setUpWithError() throws {
        keychain = NSTemporaryDirectory() + "headroom-\(UUID().uuidString).keychain-db"
        try security("create-keychain", "-p", "test", keychain)
        try security("unlock-keychain", "-p", "test", keychain)
    }

    override func tearDownWithError() throws {
        try security("delete-keychain", keychain)
    }

    /// Saves a password the way Claude Code does.
    private func save(_ text: String) throws {
        let hex = text.utf8.map { String(format: "%02x", Int($0)) }.joined()
        try security("add-generic-password", "-U", "-a", "me", "-s", service, "-X", hex, keychain)
    }

    private func security(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "security \(arguments[0])")
    }

    private func read() throws -> String? {
        // A prompt would hang; the timeout turns it into a failure.
        try readPasswordWithSecurityTool(service: service, keychain: keychain, timeout: 15)
    }

    func testReadsWithoutAPromptAfterEachRewrite() throws {
        XCTAssertNil(try read())
        try save(#"{"token": "one"}"#)
        XCTAssertEqual(try read(), #"{"token": "one"}"#)
        try save(#"{"token": "two"}"#)
        XCTAssertEqual(try read(), #"{"token": "two"}"#)
        try save(#"{"org": "Café"}"#)
        XCTAssertEqual(try read(), #"{"org": "Café"}"#)
    }
    #endif
}
