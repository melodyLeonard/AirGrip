import AppKit
import SwiftUI

// A small ring beside the pointer while the zoom dial is on. It ignores the
// mouse and never takes focus from the app being zoomed.
private struct DialRing: View {
  private let inward = Color(red: 0.39, green: 0.91, blue: 0.77)
  private let outward = Color(red: 0.65, green: 0.61, blue: 1)
  let speed: Double
  let on: Bool
  init(speed: Double, on: Bool) {
    self.speed = speed
    self.on = on
  }
  var body: some View {
    let amount = min(1, abs(speed) / 3)
    ZStack {
      Circle().fill(.black.opacity(0.72))
      Circle().stroke(.white.opacity(0.18), lineWidth: 4).padding(5)
      Circle().trim(from: 0, to: max(0.03, amount)).stroke(
        speed < 0 ? outward : inward, style: StrokeStyle(lineWidth: 4, lineCap: .round)
      ).rotationEffect(.degrees(-90)).scaleEffect(x: speed < 0 ? -1 : 1).padding(5)
        .opacity(on && amount > 0.03 ? 1 : 0)
      Image(
        systemName: amount < 0.04 || !on
          ? "magnifyingglass" : speed > 0 ? "plus.magnifyingglass" : "minus.magnifyingglass"
      ).font(.system(size: 20, weight: .semibold)).foregroundStyle(on ? inward : .white.opacity(0.6))
    }.frame(width: 58, height: 58)
  }
}

final class DialHUD {
  private let size = CGSize(width: 58, height: 58)
  private lazy var host = NSHostingView(rootView: DialRing(speed: 0, on: false))
  private lazy var panel: NSPanel = {
    let p = NSPanel(
      contentRect: CGRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.ignoresMouseEvents = true
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    p.level = .statusBar
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    p.setAccessibilityElement(false)
    p.contentView = host
    return p
  }()
  private var visible = false

  // Zoom checks which app is under the target point, so the ring must not cover it.
  static func place(_ pointer: CGPoint, size: CGSize, avoid: CGPoint?, screens: [CGRect]) -> CGPoint {
    let room = screens.first { $0.contains(pointer) }
    let corners = [
      CGPoint(x: pointer.x + 24, y: pointer.y - 24 - size.height),
      CGPoint(x: pointer.x + 24, y: pointer.y + 24),
      CGPoint(x: pointer.x - 24 - size.width, y: pointer.y + 24),
      CGPoint(x: pointer.x - 24 - size.width, y: pointer.y - 24 - size.height),
    ]
    let free = corners.filter { corner in
      let r = CGRect(origin: corner, size: size)
      return !(avoid.map { r.insetBy(dx: -10, dy: -10).contains($0) } ?? false)
    }
    return free.first { corner in room?.contains(CGRect(origin: corner, size: size)) ?? true }
      ?? free.first ?? corners[0]
  }

  // The target point uses top-left coordinates, AppKit uses bottom-left.
  func show(speed: Double, on: Bool, target: CGPoint?) {
    let screens = NSScreen.screens.map { $0.frame }
    let top = screens.first?.maxY ?? 0
    let avoid = target.map { CGPoint(x: $0.x, y: top - $0.y) }
    host.rootView = DialRing(speed: speed, on: on)
    panel.setFrameOrigin(
      Self.place(NSEvent.mouseLocation, size: size, avoid: avoid, screens: screens))
    if !visible {
      panel.orderFrontRegardless()
      visible = true
    }
  }
  func hide() {
    guard visible else { return }
    panel.orderOut(nil)
    visible = false
  }
}
