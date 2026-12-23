import CoreGraphics
import Foundation

// Repairs short gaps in a tracked hand before gesture recognition.
//
// Fast movement blurs the hand and Vision drops a few joints for a frame or
// two. A missing joint is carried along with the joints still visible for at
// most 100 ms. The thumb and index tips are never estimated: they decide
// whether a pinch is open or closed, so only measured tips may do that.
// Wrist and knuckles get a speed-adaptive filter: steady when the hand is
// still, about one millisecond of lag when it moves.
struct Smoothing {
  static let palm = [0, 5, 9, 13, 17]
  private static let tips: Set<Int> = [4, 8]
  private static let hold = 0.10

  private struct Track {
    var raw: Joints
    var smooth: Joints
    var speed: [CGPoint]
    var seen: [Double]
    var time: Double
    var span: Double?
    var grip = -9.0
    init(_ hand: Joints, _ t: Double) {
      raw = hand
      smooth = hand
      speed = Array(repeating: .zero, count: hand.count)
      seen = hand.map { $0 == nil ? -9 : t }
      time = t
      span = Smoothing.span(hand)
      if let a = hand[4], let b = hand[8], let span, (a - b).length < 0.5 * span { grip = t }
    }
  }
  var repair = true
  // Repair only a gripping hand. Filling joints while pointing or scrolling
  // changes the finger shape the recognizer relies on.
  var gripOnly = true
  var filter = true
  var cutoff = 1.5
  private var tracks = [Track]()

  private static func span(_ hand: Joints) -> Double? {
    guard let w = hand[0], let m = hand[9] else { return nil }
    return max(32, (m - w).length)
  }
  private static func median(_ values: [Double]) -> Double {
    let a = values.sorted()
    let n = a.count
    guard n > 0 else { return 0 }
    return n % 2 == 1 ? a[n / 2] : (a[n / 2 - 1] + a[n / 2]) / 2
  }

  // Hands keep the order Vision returned them in.
  mutating func read(_ hands: [Joints], time t: Double) -> [Joints] {
    tracks.removeAll { t - $0.time > Self.hold || t <= $0.time }
    var free = tracks
    var next = [Track]()
    var output = [Joints]()
    for hand in hands {
      guard hand.count == 21 else {
        output.append(hand)
        continue
      }
      var best: (index: Int, distance: Double)?
      for (k, track) in free.enumerated() {
        let shared = (0..<21).filter { hand[$0] != nil && track.raw[$0] != nil }
        guard shared.count >= 6, let span = Self.span(hand) ?? track.span else { continue }
        let distance = Self.median(shared.map { (hand[$0]! - track.raw[$0]!).length }) / span
        if distance <= 1.6 && distance < (best?.distance ?? .infinity) { best = (k, distance) }
      }
      if let best {
        var track = free.remove(at: best.index)
        output.append(advance(&track, hand, t))
        next.append(track)
      } else {
        next.append(Track(hand, t))
        output.append(hand)
      }
    }
    // A hand missing from this frame may still return within the hold time.
    tracks = next + free
    return output
  }

  private func advance(_ track: inout Track, _ hand: Joints, _ t: Double) -> Joints {
    let dt = t - track.time
    if let measured = Self.span(hand) { track.span = measured }
    let unit = track.span ?? 100
    let shared = (0..<21).filter { hand[$0] != nil && track.raw[$0] != nil }
    for j in 0..<21 where hand[j] != nil { track.seen[j] = t }

    // The last measured thumb and index tips decide whether this is a grip.
    if let a = hand[4], let b = hand[8] {
      track.grip = (a - b).length < 0.5 * unit ? t : -9
    }
    let mend = repair && (!gripOnly || t - track.grip <= Self.hold)

    var filled = hand
    let count = Double(shared.count)
    let from = shared.reduce(CGPoint.zero) { $0 + track.raw[$1]! } * (1 / count)
    let to = shared.reduce(CGPoint.zero) { $0 + hand[$1]! } * (1 / count)
    var scale = 0.0
    var turn = 0.0
    var energy = 0.0
    for j in shared {
      let a = track.raw[j]! - from
      let b = hand[j]! - to
      scale += Double(a.x * b.x + a.y * b.y)
      turn += Double(a.x * b.y - a.y * b.x)
      energy += Double(a.x * a.x + a.y * a.y)
    }
    if energy > 1 {
      scale = min(1.25, max(0.8, scale / energy))
      turn = min(0.35, max(-0.35, turn / energy))
    } else {
      scale = 1
      turn = 0
    }
    for j in 0..<21 where mend && hand[j] == nil && !Self.tips.contains(j) {
      guard let old = track.raw[j], t - track.seen[j] <= Self.hold else { continue }
      let q = old - from
      let x = scale * Double(q.x) - turn * Double(q.y)
      let y = turn * Double(q.x) + scale * Double(q.y)
      let whole = to + CGPoint(x: x, y: y)
      let near = shared.sorted {
        (track.raw[$0]! - old).length < (track.raw[$1]! - old).length
      }.prefix(3)
      let shifts = near.map { hand[$0]! - track.raw[$0]! }
      let local =
        old
        + CGPoint(
          x: Self.median(shifts.map { Double($0.x) }), y: Self.median(shifts.map { Double($0.y) }))
      filled[j] = (whole + local) * 0.5
    }

    var output = filled
    for j in Self.palm where filter {
      guard let now = filled[j], let before = track.raw[j], let prior = track.smooth[j] else {
        track.speed[j] = .zero
        continue
      }
      let v = (now - before) * (1 / (dt * unit))
      let settle = 1 - exp(-dt * 2 * Double.pi * 1.2)
      track.speed[j] = track.speed[j] + (v - track.speed[j]) * settle
      let rate = cutoff + 9 * track.speed[j].length
      output[j] = prior + (now - prior) * (1 - exp(-dt * 2 * Double.pi * rate))
    }
    track.raw = filled
    track.smooth = output
    track.time = t
    return output
  }
}
