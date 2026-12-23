// An isolated movable window for testing AirGrip without moving a project.
// Does not synthesize gestures or use a camera. Closes automatically after 90s.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let screen = NSScreen.screens.max { $0.visibleFrame.width < $1.visibleFrame.width }!
let frame = screen.visibleFrame
let window = NSWindow(
  contentRect: NSRect(x: frame.midX - 265, y: frame.midY - 102, width: 530, height: 204),
  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
window.isReleasedWhenClosed = false
window.title = "AirGrip  •  Window toss test"
let label = NSTextField(
  wrappingLabelWithString:
    "Grab this window in the air.\nMove slowly, then sweep quickly and open your hand.\n\nThe window should glide to the display edge."
)
label.alignment = .center
label.font = NSFont.systemFont(ofSize: 19, weight: .medium)
label.frame = NSRect(x: 20, y: 10, width: 490, height: 164)
window.contentView?.addSubview(label)
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
let start = ProcessInfo.processInfo.systemUptime
var last: NSPoint?
let timer = Timer(timeInterval: 1 / 60, repeats: true) { _ in
  let elapsed = ProcessInfo.processInfo.systemUptime - start
  let r = window.frame
  if r.origin != last {
    let s = window.screen?.visibleFrame ?? frame
    print(
      Int(elapsed * 1000), Int(r.minX), Int(r.minY), "edge distances", Int(r.minX - s.minX),
      Int(s.maxX - r.maxX), Int(r.minY - s.minY), Int(s.maxY - r.maxY))
    fflush(stdout)
    last = r.origin
  }
  if !window.isVisible || elapsed > 90 { app.terminate(nil) }
}
RunLoop.main.add(timer, forMode: .common)
app.run()
