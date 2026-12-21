// SPDX-License-Identifier: MIT

import XCTest
@testable import HeadroomCore

final class ShortcutTests: XCTestCase {
    func testDisplayUsesMenuOrder() {
        let s = Shortcut(keyCode: 32, modifiers: [.command, .shift, .control, .option], key: "U")
        XCTAssertEqual(s.display, "⌃⌥⇧⌘U")
        XCTAssertEqual(Shortcut(keyCode: 32, modifiers: [.command], key: "U").display, "⌘U")
    }

    func testRoundTrip() {
        let s = Shortcut(keyCode: 49, modifiers: [.control, .option], key: "Space")
        XCTAssertEqual(Shortcut(serialized: s.serialized), s)
        XCTAssertNil(Shortcut(serialized: ""))
        XCTAssertNil(Shortcut(serialized: "x:1:U"))
        XCTAssertNil(Shortcut(serialized: "32:1:"))
        // A key that is itself a colon survives.
        XCTAssertEqual(Shortcut(serialized: "41:8::")?.key, ":")
    }

    func testValidity() {
        XCTAssertTrue(Shortcut(keyCode: 32, modifiers: [.command], key: "U").isValid)
        XCTAssertFalse(Shortcut(keyCode: 32, modifiers: [], key: "U").isValid)
        XCTAssertFalse(Shortcut(keyCode: 32, modifiers: [.shift], key: "U").isValid)
        XCTAssertTrue(Shortcut(keyCode: 96, modifiers: [], key: "F5").isValid)
    }

    func testKeyNames() {
        XCTAssertEqual(Shortcut.keyName(keyCode: 49, characters: " "), "Space")
        XCTAssertEqual(Shortcut.keyName(keyCode: 96, characters: nil), "F5")
        XCTAssertEqual(Shortcut.keyName(keyCode: 32, characters: "u"), "U")
        XCTAssertEqual(Shortcut.keyName(keyCode: 200, characters: ""), "Key 200")
    }
}
