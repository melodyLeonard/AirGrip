// Correlate Motion 13 landing counters with the front window on the LG.
// Only edge distances are logged. No screenshots, app names or input.
import AppKit

let screen = NSScreen.screens.max { $0.frame.width < $1.frame.width }!
let f = screen.visibleFrame
let bounds = CGRect(
  x: f.minX, y: NSScreen.screens[0].frame.maxY - f.maxY, width: f.width, height: f.height)
var prior: Int?
var last = CGRect.zero
let end = ProcessInfo.processInfo.systemUptime + 145
while ProcessInfo.processInfo.systemUptime < end {
  autoreleasepool {
    guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
      let windows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return }
    for w in windows
    where (w["kCGWindowOwnerPID"] as? Int32) == pid && (w["kCGWindowLayer"] as? Int) == 0 {
      guard let info = w["kCGWindowBounds"] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: info), rect.width > 150, rect.height > 100,
        let id = w["kCGWindowNumber"] as? Int
      else { continue }
      if rect != last || prior != id {
        let changed = id != prior || rect.size != last.size
        prior = id
        last = rect
        if bounds.intersects(rect) {
          print(
            Int(Date().timeIntervalSince1970 * 1000), changed ? "start" : "move",
            Int(rect.minX - bounds.minX), Int(bounds.maxX - rect.maxX),
            Int(rect.minY - bounds.minY), Int(bounds.maxY - rect.maxY))
          fflush(stdout)
        } else {
          prior = nil
        }
      }
      return
    }
    prior = nil
  }
  RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.035))
}
