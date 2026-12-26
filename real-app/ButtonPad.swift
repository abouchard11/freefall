import AppKit
// Six tiles. "named": real buttons an app exposes by name. "drawn": painted, like a canvas or a game, so only their position is known.
let kind = CommandLine.arguments[1], logPath = CommandLine.arguments[2], life = Double(CommandLine.arguments[3])!
let app = NSApplication.shared; app.setActivationPolicy(.regular)
let names = ["Red", "Green", "Blue", "Yellow", "Purple", "Orange"]
let cols: [NSColor] = [.systemRed, .systemGreen, .systemBlue, .systemYellow, .systemPurple, .systemOrange]
func note(_ s: String) { let h = FileHandle(forWritingAtPath: logPath)!; h.seekToEndOfFile(); h.write(Data(String(format: "%.3f %@\n", Date().timeIntervalSince1970, s).utf8)); try? h.close() }
FileManager.default.createFile(atPath: logPath, contents: nil)
func cell(_ i: Int) -> NSRect { NSRect(x: 20 + (i % 3) * 130, y: 150 - (i / 3) * 110, width: 115, height: 95) }
class Pad: NSView {
  var hit = -1
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func isAccessibilityElement() -> Bool { false }
  override func draw(_ r: NSRect) { NSColor.windowBackgroundColor.setFill(); bounds.fill()
    guard kind == "drawn" else { return }
    for i in 0..<6 { cols[i].setFill(); NSBezierPath(roundedRect: cell(i), xRadius: 10, yRadius: 10).fill()
      (names[i] as NSString).draw(at: NSPoint(x: cell(i).minX + 12, y: cell(i).midY - 10), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 17), .foregroundColor: NSColor.white]) }
    if hit >= 0 { NSColor.black.setStroke(); let p = NSBezierPath(roundedRect: cell(hit).insetBy(dx: -4, dy: -4), xRadius: 12, yRadius: 12); p.lineWidth = 4; p.stroke() } }
  func land(_ screen: NSPoint) { let p = convert(window!.convertPoint(fromScreen: screen), from: nil); let i = (0..<6).first { cell($0).contains(p) } ?? -1; note("hit " + (i < 0 ? "none" : names[i])); hit = i; needsDisplay = true }
  @objc func press(_ b: NSButton) { note("hit " + b.title) }
}
let scr = NSScreen.screens.first { $0.localizedName.contains("Built-in") }!
let pad = Pad(frame: NSRect(x: 0, y: 0, width: 420, height: 265))
if kind == "named" { for i in 0..<6 { let b = NSButton(title: names[i], target: pad, action: #selector(Pad.press(_:))); b.frame = cell(i); b.bezelStyle = .regularSquare; b.bezelColor = cols[i]; pad.addSubview(b) } }
let w = NSWindow(contentRect: pad.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false); w.isReleasedWhenClosed = false
w.title = "ButtonPad"; w.contentView = pad; w.level = NSWindow.Level(rawValue: Int(ProcessInfo.processInfo.environment["PAD_LEVEL"] ?? "1002")!);
w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
w.setFrameOrigin(NSPoint(x: scr.frame.midX - 150, y: scr.frame.midY - 130)); w.orderFrontRegardless()
NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { e in if kind == "drawn" { pad.land(e.window == nil ? e.locationInWindow : e.window!.convertPoint(toScreen: e.locationInWindow)); return nil }; return e }
signal(SIGUSR1, SIG_IGN); signal(SIGUSR2, SIG_IGN)  // USR1 hides the app, USR2 shows it again
let hideSig = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main); hideSig.setEventHandler { app.hide(nil) }; hideSig.resume()
let showSig = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main); showSig.setEventHandler { app.unhideWithoutActivation(); w.orderFrontRegardless() }; showSig.resume()
Timer.scheduledTimer(withTimeInterval: life, repeats: false) { _ in exit(0) }
app.run()
