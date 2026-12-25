// SPDX-License-Identifier: MIT
//
// JSON that keeps the order of its keys and its numbers as they were written.
// JSONSerialization does neither, and Headroom edits a settings file that
// belongs to someone else.

import Foundation

enum OrderedJSON: Equatable {
    struct Member: Equatable {
        var key: String
        var value: OrderedJSON
    }

    case null
    case bool(Bool)
    /// The number's own text.
    case number(String)
    case string(String)
    case array([OrderedJSON])
    case object([Member])

    /// Reads a whole JSON document, or returns nil if it isn't valid.
    static func parse(_ data: Data) -> OrderedJSON? {
        // Invalid UTF-8 would be written back as something else.
        guard String(data: data, encoding: .utf8) != nil else { return nil }
        var parser = Parser(bytes: [UInt8](data))
        return parser.document()
    }

    var members: [Member]? { if case .object(let m) = self { return m } else { return nil } }
    var items: [OrderedJSON]? { if case .array(let a) = self { return a } else { return nil } }
    var text: String? { if case .string(let s) = self { return s } else { return nil } }

    subscript(key: String) -> OrderedJSON? { members?.last { $0.key == key }?.value }

    /// The object with a key set in place, added at the end, or taken out.
    func setting(_ key: String, to value: OrderedJSON?) -> OrderedJSON {
        guard var members else { return self }
        guard let value else { return .object(members.filter { $0.key != key }) }
        if let i = members.lastIndex(where: { $0.key == key }) {
            members[i].value = value
        } else {
            members.append(Member(key: key, value: value))
        }
        return .object(members)
    }

    /// The document with two spaces of indentation, as Claude Code writes it.
    func serialized() -> Data {
        var out = ""
        write(to: &out, indent: "")
        return Data((out + "\n").utf8)
    }

    private func write(to out: inout String, indent: String) {
        let inner = indent + "  "
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let n): out += n
        case .string(let s): Self.write(s, to: &out)
        case .array(let items):
            if items.isEmpty { out += "[]"; return }
            for (i, item) in items.enumerated() {
                out += (i == 0 ? "[\n" : ",\n") + inner
                item.write(to: &out, indent: inner)
            }
            out += "\n\(indent)]"
        case .object(let members):
            if members.isEmpty { out += "{}"; return }
            for (i, member) in members.enumerated() {
                out += (i == 0 ? "{\n" : ",\n") + inner
                Self.write(member.key, to: &out)
                out += ": "
                member.value.write(to: &out, indent: inner)
            }
            out += "\n\(indent)}"
        }
    }

    private static func write(_ string: String, to out: inout String) {
        out += "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
    }
}

private struct Parser {
    var bytes: [UInt8]
    var i = 0
    static let maxDepth = 256

    init(bytes: [UInt8]) { self.bytes = bytes }

    private var next: UInt8? { i < bytes.count ? bytes[i] : nil }

    private mutating func skipSpace() {
        while let c = next, c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 { i += 1 }
    }

    private mutating func take(_ character: Unicode.Scalar) -> Bool {
        guard next == UInt8(ascii: character) else { return false }
        i += 1
        return true
    }

    private mutating func word(_ word: String) -> Bool {
        guard bytes[i...].starts(with: word.utf8) else { return false }
        i += word.utf8.count
        return true
    }

    mutating func document() -> OrderedJSON? {
        guard let value = value(depth: 0) else { return nil }
        skipSpace()
        return i == bytes.count ? value : nil
    }

    private mutating func value(depth: Int) -> OrderedJSON? {
        guard depth < Self.maxDepth else { return nil }
        skipSpace()
        switch next {
        case UInt8(ascii: "{"): return object(depth: depth)
        case UInt8(ascii: "["): return array(depth: depth)
        case UInt8(ascii: "\""): return string().map { .string($0) }
        case UInt8(ascii: "t"): return word("true") ? .bool(true) : nil
        case UInt8(ascii: "f"): return word("false") ? .bool(false) : nil
        case UInt8(ascii: "n"): return word("null") ? .null : nil
        default: return number()
        }
    }

    private mutating func object(depth: Int) -> OrderedJSON? {
        i += 1
        var members: [OrderedJSON.Member] = []
        skipSpace()
        if take("}") { return .object([]) }
        while true {
            skipSpace()
            guard next == UInt8(ascii: "\""), let key = string() else { return nil }
            skipSpace()
            guard take(":"), let value = value(depth: depth + 1) else { return nil }
            members.append(.init(key: key, value: value))
            skipSpace()
            if take("}") { return .object(members) }
            guard take(",") else { return nil }
        }
    }

    private mutating func array(depth: Int) -> OrderedJSON? {
        i += 1
        var items: [OrderedJSON] = []
        skipSpace()
        if take("]") { return .array([]) }
        while true {
            guard let value = value(depth: depth + 1) else { return nil }
            items.append(value)
            skipSpace()
            if take("]") { return .array(items) }
            guard take(",") else { return nil }
        }
    }

    private mutating func digits() -> Bool {
        let start = i
        while let c = next, (0x30...0x39).contains(c) { i += 1 }
        return i > start
    }

    private mutating func number() -> OrderedJSON? {
        let start = i
        _ = take("-")
        if !take("0") { guard digits() else { return nil } }
        if take(".") { guard digits() else { return nil } }
        if take("e") || take("E") {
            if !take("+") { _ = take("-") }
            guard digits() else { return nil }
        }
        return .number(String(decoding: bytes[start..<i], as: UTF8.self))
    }

    private mutating func string() -> String? {
        i += 1
        var units: [UInt8] = []
        while let c = next {
            i += 1
            switch c {
            case UInt8(ascii: "\""):
                return String(decoding: units, as: UTF8.self)
            case UInt8(ascii: "\\"):
                guard let e = next else { return nil }
                i += 1
                switch e {
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): units.append(e)
                case UInt8(ascii: "b"): units.append(0x08)
                case UInt8(ascii: "f"): units.append(0x0C)
                case UInt8(ascii: "n"): units.append(0x0A)
                case UInt8(ascii: "r"): units.append(0x0D)
                case UInt8(ascii: "t"): units.append(0x09)
                case UInt8(ascii: "u"):
                    guard let scalar = escapedScalar() else { return nil }
                    units.append(contentsOf: String(Character(scalar)).utf8)
                default: return nil
                }
            case 0..<0x20: return nil
            default: units.append(c)
            }
        }
        return nil
    }

    private mutating func hex() -> UInt32? {
        guard i + 4 <= bytes.count else { return nil }
        var value: UInt32 = 0
        for c in bytes[i..<i + 4] {
            guard let digit = Character(Unicode.Scalar(c)).hexDigitValue, c < 0x80 else { return nil }
            value = value * 16 + UInt32(digit)
        }
        i += 4
        return value
    }

    /// The character after "\u", which can take two escapes. Half of a pair
    /// can't be kept, so it makes the document invalid.
    private mutating func escapedScalar() -> Unicode.Scalar? {
        guard let high = hex() else { return nil }
        guard (0xD800..<0xDC00).contains(high) else { return Unicode.Scalar(high) }
        guard take("\\"), take("u"), let low = hex(), (0xDC00..<0xE000).contains(low) else { return nil }
        return Unicode.Scalar(0x10000 + (high - 0xD800) << 10 + (low - 0xDC00))
    }
}
