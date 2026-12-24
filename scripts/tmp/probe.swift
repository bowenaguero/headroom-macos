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
func click(_ d: CGEventType, _ u: CGEventType, _ b: CGMouseButton, _ n: Int64) {
    print("click", n)
    for t in [d, u] {
        let e = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: t, mouseCursorPosition: p, mouseButton: b)!
        e.setIntegerValueField(.mouseEventButtonNumber, value: n); e.setIntegerValueField(.mouseEventClickState, value: 1)
        e.post(tap: .cghidEventTap); usleep(200_000)
    }
    sleep(1)
}
click(.otherMouseDown, .otherMouseUp, .center, 2)
click(.rightMouseDown, .rightMouseUp, .right, 1)
