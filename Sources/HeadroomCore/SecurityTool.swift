// SPDX-License-Identifier: MIT
//
// Reads another app's Keychain password through Apple's /usr/bin/security.
//
// Claude Code writes its login with that tool, and each time it refreshes the
// token the item's access list goes back to allowing only Apple's tools. An
// "Always Allow" given to Headroom is dropped with it, so reading the item with
// SecItemCopyMatching prompts again every few hours. Reading it with the tool
// that wrote it doesn't.

import Foundation

/// The password in the output of `security find-generic-password -w`, which
/// prints it as hex when it has anything but printable ASCII in it. Claude
/// Code's login is a JSON object, so it never looks like hex itself.
public func decodeSecurityToolPassword(_ output: String) -> String {
    let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
    let digits = Array(text.utf8)
    guard !digits.isEmpty, digits.count.isMultiple(of: 2) else { return text }
    var bytes: [UInt8] = []
    bytes.reserveCapacity(digits.count / 2)
    for i in stride(from: 0, to: digits.count, by: 2) {
        guard let high = hexValue(digits[i]), let low = hexValue(digits[i + 1]) else { return text }
        bytes.append(high << 4 | low)
    }
    return String(bytes: bytes, encoding: .utf8) ?? text
}

private func hexValue(_ c: UInt8) -> UInt8? {
    switch c {
    case UInt8(ascii: "0")...UInt8(ascii: "9"): return c - UInt8(ascii: "0")
    case UInt8(ascii: "a")...UInt8(ascii: "f"): return c - UInt8(ascii: "a") + 10
    case UInt8(ascii: "A")...UInt8(ascii: "F"): return c - UInt8(ascii: "A") + 10
    default: return nil
    }
}

#if os(macOS)
public struct SecurityToolError: LocalizedError {
    public var message: String
    public var errorDescription: String? { message }
}

/// The generic password saved for a service, or nil if there is none.
/// `keychain` limits the search to one keychain file, for tests.
public func readPasswordWithSecurityTool(service: String, keychain: String? = nil,
                                         timeout: TimeInterval = 60) throws -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    process.arguments = ["find-generic-password", "-s", service, "-w"] + (keychain.map { [$0] } ?? [])
    let output = Pipe()
    let errors = Pipe()
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = errors
    try process.run()

    // A locked keychain makes the tool wait for the user; don't wait forever.
    let watchdog = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
    defer { watchdog.cancel() }

    let data = output.fileHandleForReading.readDataToEndOfFile()
    let errorText = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    process.waitUntilExit()

    if process.terminationReason == .uncaughtSignal {
        throw SecurityToolError(message: "the Keychain didn’t answer")
    }
    switch process.terminationStatus {
    case 0:
        return decodeSecurityToolPassword(String(decoding: data, as: UTF8.self))
    case 44: // errSecItemNotFound
        return nil
    case let status:
        throw SecurityToolError(message: errorText.isEmpty ? "security exited with \(status)" : errorText)
    }
}
#endif
