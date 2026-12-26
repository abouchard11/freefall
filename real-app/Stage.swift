import AppKit
// Covers the built-in display so nothing of the user's is captured, and plays controlled activity on top.
// Usage: Stage quiet|corners|beside <seconds>
let kind = CommandLine.arguments[1], life = Double(CommandLine.arguments[2])!
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let scr = NSScreen.screens.first { $0.localizedName.contains("Built-in") }!
let base = NSWindow.Level(rawValue: 1000)
func win(_ r: NSRect, _ lvl: Int, _ v: NSView) -> NSWindow {
  let w = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  w.level = NSWindow.Level(rawValue: lvl); w.contentView = v; w.isOpaque = true; w.hasShadow = false; w.hidesOnDeactivate = false
  w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]; w.orderFrontRegardless(); return w }
class Fill: NSView { var c = NSColor.darkGray; override func draw(_ r: NSRect) { c.setFill(); bounds.fill() } }
class Lines: NSView { var t = 0; let n: Int; init(_ n: Int) { self.n = n; super.init(frame: .zero) }; required init?(coder: NSCoder) { fatalError() }
  override func draw(_ r: NSRect) { NSColor.white.setFill(); bounds.fill()
    for i in 0..<n { ("Item \(t + i): note number \((t + i) * 37 % 1000)" as NSString).draw(at: NSPoint(x: 8, y: bounds.height - 20 - CGFloat(i) * 20), withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.black]) } } }
let bg = Fill(); bg.c = NSColor(srgbRed: 0.16, green: 0.19, blue: 0.23, alpha: 1)
var keep = [win(scr.frame, 1000, bg)]
let f = scr.frame; var movers: [Lines] = []
func panel(_ r: NSRect, _ n: Int) { let v = Lines(n); keep.append(win(r, 1001, v)); movers.append(v) }
if kind == "corners" || kind == "light" { panel(NSRect(x: f.minX + 10, y: f.maxY - 70, width: 240, height: 60), 2); panel(NSRect(x: f.maxX - 250, y: f.minY + 10, width: 240, height: 60), 2) }
if kind.hasPrefix("beside") { panel(NSRect(x: f.minX + 10, y: f.minY + 150, width: 330, height: 560), 27) }
if kind == "besideclock" { panel(NSRect(x: f.maxX - 250, y: f.maxY - 90, width: 240, height: 50), 2) }
if kind == "blink" || kind == "blinkclock" {  // a 5x7 frame-pixel light, 16 px left of and 15 px above the green tile's centre (Rubarius's Gmail distances)
  let u = f.width / 1280, cx = f.midX + 57.5, cy = f.midY + 67.5; let dot = Fill(); dot.c = .white
  let w = win(NSRect(x: cx - 21 * u, y: cy + 15 * u, width: 5 * u, height: 7 * u), 1003, dot); w.ignoresMouseEvents = true; keep.append(w)
  var on = true; Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in on.toggle(); dot.c = on ? .white : .black; dot.needsDisplay = true } }
if kind == "blinkclock" { panel(NSRect(x: f.maxX - 250, y: f.minY + 10, width: 240, height: 60), 2) }
func tick(_ m: Lines) { m.t += 1; m.needsDisplay = true }
if kind == "light" {  // a clock that ticks once a second, and something else that updates every 1 to 2 seconds, not in step
  Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in tick(movers[0]) }
  func later() { DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 1.0...2.0)) { tick(movers[1]); later() } }; later()
} else { Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in movers.forEach(tick) } }
Timer.scheduledTimer(withTimeInterval: life, repeats: false) { _ in exit(0) }
app.run()
