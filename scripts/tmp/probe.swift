import AppKit
let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
for w in info where (w[kCGWindowLayer as String] as? Int ?? 0) >= 20 && (w[kCGWindowLayer as String] as? Int ?? 0) <= 30 { print(w[kCGWindowOwnerName as String] ?? "", w[kCGWindowBounds as String] ?? "", w[kCGWindowLayer as String] ?? "") }
guard let w = info.first(where: { $0[kCGWindowOwnerName as String] as? String == "Headroom" && $0[kCGWindowLayer as String] as? Int == 25 }),
      let b = CGRect(dictionaryRepresentation: w[kCGWindowBounds as String] as! CFDictionary) else { print("NO STATUS WINDOW"); exit(1) }
let p = CGPoint(x: b.midX, y: b.midY)
print("trusted", AXIsProcessTrusted(), "at", p)
CGWarpMouseCursorPosition(p); usleep(300_000)
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); usleep(300_000)
for (units, d) in [(CGScrollEventUnit.line, Int32(-1)), (.pixel, -40)] {
    let e = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 1, wheel1: d, wheel2: 0, wheel3: 0)!
    e.location = p; e.post(tap: .cghidEventTap); usleep(300_000)
}
CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: p, mouseButton: .center)?.post(tap: .cghidEventTap); usleep(100_000)
CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp, mouseCursorPosition: p, mouseButton: .center)?.post(tap: .cghidEventTap); sleep(1)
