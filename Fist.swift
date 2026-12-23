import CoreGraphics
import Foundation

// Lets a tightly closed fist grab like a pinch does.
//
// The recognizer expects the thumb and index tips to meet in front of the
// palm. In a tight fist they fold back against it, so the grab never starts.
// While a fist is clearly closed, its tips are moved to where a pinch would
// hold them. The palm is untouched and still drives the movement. As soon as
// the fingers open, the measured hand is passed on and the grab releases.
struct Fist {
  private struct Held {
    var wrist: CGPoint
    var time: Double
    var since: Double
    var opened: Double
    var on = false
  }
  private var held = [Held]()

  static func reach(_ p: Joints) -> (span: Double, axis: CGPoint, index: Double?, middle: Double?, ring: Double?)? {
    guard p.count == 21, let w = p[0], let m = p[9] else { return nil }
    let line = m - w
    var span = line.length * 0.84
    if let i = p[5], let l = p[17] { span = max(span, (i - l).length) }
    guard span >= 32, m.y < w.y - max(20, line.length * 0.46) else { return nil }
    func far(_ j: Int) -> Double? { p[j].map { ($0 - w).length / span } }
    return (span, line * (1 / line.length), far(8), far(12), far(16))
  }

  // grabbing: a grab is already running. If it began without this help, leave
  // it alone, because changing the hand halfway would end it.
  mutating func read(_ hands: [Joints], time t: Double, grabbing: Bool) -> [Joints] {
    held.removeAll { t - $0.time > 0.25 || t <= $0.time }
    var free = held
    var next = [Held]()
    let output = hands.map { hand -> Joints in
      guard let shape = Self.reach(hand), let wrist = hand[0] else { return hand }
      let near = free.indices.min { (free[$0].wrist - wrist).length < (free[$1].wrist - wrist).length }
      var state: Held
      if let near, (free[near].wrist - wrist).length < 1.6 * shape.span {
        state = free.remove(at: near)
      } else {
        state = Held(wrist: wrist, time: t, since: -1, opened: -9)
      }
      state.wrist = wrist
      state.time = t
      defer { next.append(state) }

      if let i = shape.index, let m = shape.middle, i > 1.6, m > 1.6 { state.opened = t }
      // Every visible finger has to be folded, and at least two must be seen.
      let limit = state.on ? 1.35 : 1.25
      let seen = [shape.index, shape.middle, shape.ring].compactMap { $0 }
      let folded = seen.count >= 2 && seen.allSatisfy { $0 < limit }
      if !folded {
        state.since = -1
        state.on = false
        return hand
      }
      if state.since < 0 { state.since = t }
      // Only a fist closed from an open hand is a grab. A resting hand is not.
      if !state.on && !grabbing && t - state.since >= 0.06 && state.since - state.opened < 0.6 { state.on = true }
      guard state.on else { return hand }

      var p = hand
      let side = CGPoint(x: -shape.axis.y, y: shape.axis.x)
      p[8] = wrist + shape.axis * (1.35 * shape.span)
      p[4] = p[8]! + side * (0.15 * shape.span)
      p[12] = wrist + shape.axis * (1.05 * shape.span)
      // Without the last two tips the older hold-to-zoom cannot mistake a
      // closing fist for its gathering gesture and swallow the grab.
      p[16] = nil
      p[20] = nil
      return p
    }
    held = next + free
    return output
  }
}
