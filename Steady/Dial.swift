import CoreGraphics
import Foundation

// One-hand zoom dial. Touch thumb and index with the other three fingers up,
// then raise the hand to zoom in or lower it to zoom out. Opening the hand,
// folding the fingers or leaving the picture stops it.
//
// The palm drives the zoom, because it stays visible when fingertips do not.
struct Dial {
  // The sign has to be seen for this long before anything reacts.
  static let arm = 0.15
  // Other gestures wait this long after the dial, so opening the hand to stop
  // is not read as the start of something else.
  static let settle = 0.30
  private static let lost = 0.20
  private static let palm = [0, 5, 9, 13, 17]

  private struct Shape {
    let span: Double
    let raised: Bool
    let gap: Double?
    let middle: Double?
    let ring: Double?
    let little: Double?
    let spread: Double?

    init?(_ p: Joints) {
      guard p.count == 21, let w = p[0], let m = p[9] else { return nil }
      let axis = (m - w).length
      var size = axis * 0.84
      if let i = p[5], let l = p[17] { size = max(size, (i - l).length) }
      guard size >= 32 else { return nil }
      func ratio(_ a: Int, _ b: Int) -> Double? {
        guard let x = p[a], let y = p[b] else { return nil }
        return (x - y).length / size
      }
      span = size
      raised = m.y < w.y - max(20, axis * 0.46)
      gap = ratio(4, 8)
      middle = ratio(0, 12)
      ring = ratio(0, 16)
      little = ratio(0, 20)
      spread = ratio(8, 12)
    }
    // A missing finger never counts as a match.
    var sign: Bool {
      guard raised, let gap, let middle, let ring, let little, let spread else { return false }
      return gap < 0.50 && middle > 1.60 && ring > 1.40 && little > 1.10 && spread > 0.50
    }
  }

  private(set) var active = false
  // Zoom position in palm widths since the dial started. Up is positive.
  private(set) var position = 0.0
  // Palm widths per second, for the on-screen ring.
  private(set) var speed = 0.0
  private var since: Double?
  private var last = -9.0
  private var seen = -9.0
  private var ended = -9.0
  private var unit = 0.0
  private var hand: Joints = []
  private var raw = 0.0
  private var band = 0.08
  private var openFrames = 0
  private var foldedFrames = 0

  var arming: Bool { since != nil && !active }
  func holding(_ t: Double) -> Bool { active || arming || t - ended < Self.settle }

  mutating func reset() { self = Dial() }

  private mutating func stop(_ t: Double) {
    let finished = active ? t : ended
    let time = last
    self = Dial()
    ended = finished
    last = time
  }

  // Returns the change in zoom position for this frame, in palm widths.
  mutating func read(_ hands: [Joints], time t: Double, allowed: Bool) -> Double {
    let dt = t - last
    if dt <= 0 || dt > 0.5 { stop(t) }
    last = t
    if active { return follow(hands, t, dt) }

    let ready = hands.compactMap { h in Shape(h).map { (h, $0) } }.filter { $0.1.raised }
    guard allowed, t - ended >= Self.settle, ready.count == 1, ready[0].1.sign else {
      // One unclear frame does not cancel a sign that is being made.
      if since != nil && t - seen > 0.05 { since = nil }
      return 0
    }
    if since == nil { since = t }
    seen = t
    guard t - (since ?? t) >= Self.arm else { return 0 }
    active = true
    hand = ready[0].0
    unit = ready[0].1.span
    position = 0
    raw = 0
    speed = 0
    band = 0.08
    return 0
  }

  private mutating func follow(_ hands: [Joints], _ t: Double, _ dt: Double) -> Double {
    // Stay with the hand that started, even if the other one appears.
    var best: (hand: Joints, shift: Double, distance: Double)?
    for h in hands where h.count == 21 {
      let shared = Self.palm.filter { h[$0] != nil && hand[$0] != nil }
      guard shared.count >= 2 else { continue }
      let move = shared.reduce(CGPoint.zero) { $0 + (h[$1]! - hand[$1]!) } * (1 / Double(shared.count))
      let distance = move.length / unit
      if distance < 0.9 && distance < (best?.distance ?? .infinity) {
        best = (h, -Double(move.y) / unit, distance)
      }
    }
    guard let best else {
      speed = 0
      if t - seen > Self.lost { stop(t) }
      return 0
    }
    let gap = t - seen
    seen = t
    hand = best.hand

    var paused = false
    if let shape = Shape(best.hand) {
      if let open = shape.gap {
        openFrames = open > 0.75 ? openFrames + 1 : 0
        // Hold still while the fingers start to part, so letting go adds nothing.
        paused = open > 0.60
        if open > 1.15 || openFrames >= 2 {
          stop(t)
          return 0
        }
      }
      if let middle = shape.middle, let ring = shape.ring {
        foldedFrames = middle < 1.30 && ring < 1.25 ? foldedFrames + 1 : 0
        if foldedFrames >= 3 || !shape.raised {
          stop(t)
          return 0
        }
      }
    }
    // Movement across a longer gap was not seen, so it does not count.
    guard !paused, gap <= 0.12 else {
      speed = 0
      return 0
    }

    let shift = max(-0.35, min(0.35, best.shift))
    let pace = abs(shift) / max(0.008, dt)
    // Slow is precise. Fast travels up to twice as far.
    raw += shift * (1 + min(1, max(0, (pace - 1.5) / 4)))
    // Ignore tremor: the output only follows once the hand leaves a small band.
    let before = position
    if raw > position + band {
      position = raw - band
    } else if raw < position - band {
      position = raw + band
    }
    let change = position - before
    if change != 0 { band = max(0.03, band - 0.01) }
    speed += (change / max(0.008, dt) - speed) * 0.4
    return change
  }
}
