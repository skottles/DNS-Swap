// a11y — locate DNS Swap UI elements by accessibility identifier or title, then click.
// Usage:
//   a11y <identifier>          find + click element with this AXIdentifier
//   a11y --title "<text>"      find + click element whose AXTitle matches (menu items etc.)
//   a11y --dump                 print window tree with identifiers/titles
//   a11y --dump-app             print full app tree (incl. menu bar elements)
import Cocoa
import ApplicationServices

let bundleID = "com.skottles.dnsswap"

guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
    fputs("error: DNS Swap is not running\n", stderr); exit(1)
}
let axApp = AXUIElementCreateApplication(app.processIdentifier)

func attr(_ el: AXUIElement, _ name: String) -> Any? {
    var v: AnyObject?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
    return v
}

func find(byIdentifier id: String, in el: AXUIElement) -> AXUIElement? {
    if let ident = attr(el, "AXIdentifier") as? String, ident == id { return el }
    for c in (attr(el, "AXChildren") as? [Any] ?? []) {
        if let r = find(byIdentifier: id, in: c as! AXUIElement) { return r }
    }
    return nil
}

func findByTitle(_ title: String, in el: AXUIElement) -> AXUIElement? {
    if let t = attr(el, "AXTitle") as? String, t == title { return el }
    for c in (attr(el, "AXChildren") as? [Any] ?? []) {
        if let r = findByTitle(title, in: c as! AXUIElement) { return r }
    }
    return nil
}

func dump(_ el: AXUIElement, depth: Int = 0) {
    let indent = String(repeating: "  ", count: min(depth, 12))
    let role = (attr(el, "AXRole") as? String) ?? "?"
    let title = (attr(el, "AXTitle") as? String) ?? ""
    let ident = (attr(el, "AXIdentifier") as? String) ?? ""
    print("\(indent)\(role) | title=\(title.isEmpty ? "-" : title) | id=\(ident.isEmpty ? "-" : ident)")
    for c in (attr(el, "AXChildren") as? [Any] ?? []) { dump(c as! AXUIElement, depth: depth + 1) }
}

/// Bring the app forward first — SwiftUI reliably processes synthetic clicks
/// only when its windows are key (matches what System Events does with
/// "set frontmost to true").
func activateApp() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "tell application \"System Events\" to tell process \"DNS Swap\" to set frontmost to true"]
    try? p.run(); p.waitUntilExit()
    Thread.sleep(forTimeInterval: 0.15)
}

func click(_ el: AXUIElement) {
    activateApp()
    guard let posAny = attr(el, "AXPosition"), let sizeAny = attr(el, "AXSize") else {
        fputs("error: could not read element position\n", stderr); exit(1)
    }
    let pos = posAny as! AXValue, size = sizeAny as! AXValue
    var pt = CGPoint.zero, sz = CGSize.zero
    guard AXValueGetValue(pos, AXValueType(rawValue: kAXValueCGPointType)!, &pt),
          AXValueGetValue(size, AXValueType(rawValue: kAXValueCGSizeType)!, &sz) else {
        fputs("error: could not unwrap element geometry\n", stderr); exit(1)
    }
    let center = CGPoint(x: pt.x + sz.width / 2, y: pt.y + sz.height / 2)
    print("clicking \(attr(el, "AXRole") as? String ?? "?") at (\(Int(center.x)), \(Int(center.y)))")
    let src = CGEventSource(stateID: .hidSystemState)
    let down = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: center, mouseButton: .left)!
    let up = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: center, mouseButton: .left)!
    down.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.05)
    up.post(tap: .cghidEventTap)
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "--dump":
    for w in (attr(axApp, "AXWindows") as? [Any] ?? []) { dump(w as! AXUIElement) }
case "--dump-app":
    dump(axApp)
default:
    if let t = args.first == "--title" ? args.dropFirst().first : nil {
        guard let el = findByTitle(t, in: axApp) else {
            fputs("error: no element with title '\(t)' (is the menu/window open?)\n", stderr); exit(1)
        }
        click(el)
    } else if let id = args.first {
        guard let el = find(byIdentifier: id, in: axApp) else {
            fputs("error: no element with identifier '\(id)' (is the window open?)\n", stderr); exit(1)
        }
        click(el)
    } else {
        fputs("usage: a11y <identifier> | --title \"<text>\" | --dump | --dump-app\n", stderr); exit(2)
    }
}
