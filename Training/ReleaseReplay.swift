import Foundation

// Mask consecutive primary samples around a known release. The second
// viewpoint is a scaled copy for testing, never an independent live feed.
private struct Frame: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct ReleaseReplay {
  static func main() throws {
    // Horizontal anchors are previously detected throws in IMG_0029 and
    // IMG_0030. They test retention under masking, not overall recall.
    let flags = CommandLine.arguments
    // Independent deterministic landmark noise for the two simulated views.
    // Preserve the original timestamps and release labels.
    let perturb = flags.contains("--perturb")
    let primaryClosed = flags.contains("--primary-closed")
    func noisy(_ view: [Joints], _ phase: Double) -> [Joints] {
      view.map { hand in
        hand.enumerated().map { j, point in
          point.map { p in
            let a = phase + Double(j) * 4.17
            return p + CGPoint(x: 2.5 * sin(a), y: 2.5 * cos(a * 1.41))
          }
        }
      }
    }
    let leftRight = flags.contains("--29")
    let mixed = flags.contains("--30")
    let usualWidth =
      flags.contains("--three")
      ? 3 : flags.contains("--five") ? 5 : flags.contains("--long") ? 4 : 2
    let width =
      flags.contains("--six")
      ? 6 : flags.contains("--seven") ? 7 : flags.contains("--eight") ? 8 : usualWidth
    let times: [Double] =
      leftRight
      ? [
        2.43, 3.83, 5.13, 6.37, 7.67, 9.17, 10.97, 12.23, 13.90, 15.53, 17.07, 20.04, 21.40, 22.93,
        24.54, 26.37, 27.64, 29.23,
      ]
      : mixed
        ? [
          1.53, 3.03, 4.50, 6.37, 7.67, 9.03, 10.80, 12.50, 14.27, 15.94, 17.80, 19.54, 20.87,
          22.80,
        ]
        : [18.668, 20.568, 33.435, 34.802, 36.235, 38.035, 39.668, 41.068, 42.568]
    let frames = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
      .split(separator: 10).map { try JSONDecoder().decode(Frame.self, from: Data($0)) }
    // 4 and 5 suppress the opening while retaining the recorded wrist trajectory.
    // 6 and 7 lag the secondary by one and two samples respectively.
    // 8 and 9 add a continuous vertical lead-in to each recorded toss.
    // 9 keeps the pinch closed as a negative control.
    // 10...12 shift the angle, aspect and noise of the second view.
    // 13 and 14 suppress the primary opening despite backup motion.
    for mode
      in (width > 2 || leftRight || mixed
      ? [0, 1, 6, 7, 10, 11, 12] : Array(0...14))
    {
      var counts = [Int]()
      var extra = 0
      for (index, time) in times.enumerated() {
        let horizontal = leftRight || (mixed && index >= 2)
        let positive = leftRight ? [1, 2, 3, 11, 14].contains(index) : [5, 11, 12].contains(index)
        let sign =
          horizontal
          ? (positive ? 1.0 : -1.0) : (!mixed && [2, 3, 7, 8].contains(index) ? -1.0 : 1.0)
        let group = frames.filter { $0.t > time - 3 && $0.t < time + 0.4 }
        var hits = 0
        // Also exercise loss of the grip before the hand accelerates.
        let starts = flags.contains("--early") ? (-12 ... -6) : (-6...0)
        for start in starts {
          var e = Express()
          var motion = ThrowMotion()
          var last = CGPoint.zero
          var hit = false
          var history = [[Joints]]()
          for f in group {
            var raw: [Joints] = f.hands.map {
              $0.map { $0[2] < 0.32 ? nil : CGPoint(x: $0[0], y: $0[1]) }
            }
            if flags.contains("--closed"), f.t >= time - 0.32 {
              for i in raw.indices { raw[i][4] = raw[i][8] }
            }
            var hands = raw
            let offset = Int(((f.t - time) * 30).rounded())
            if (8...9).contains(mode) {
              let speed = Double(start + 8) * 45
              let travel = min(0.0, max(-0.70, f.t - time + 0.17)) * sign * speed
              hands = raw.map { h in
                guard let m = h[9], m.y < 980 else { return h }
                return h.map { p in p.map { $0 + CGPoint(x: 0, y: travel) } }
              }
            } else if (start...start + width - 1).contains(offset) {
              if mode < 2 || mode >= 4 {
                hands = []
              } else {
                for i in hands.indices { hands[i][4] = nil }
              }
            }
            if ((4...5).contains(mode) || mode == 9 || mode >= 13) && offset >= -4 {
              for i in hands.indices { hands[i][4] = hands[i][8] }
            }
            history.append(raw)
            let lag = mode >= 10 ? (mode - 10) % 3 : max(0, mode - 5)
            let feed = history.count > lag ? history[history.count - lag - 1] : []
            var aux: [Joints] =
              mode < 8 && (mode % 2 == 1 || lag > 0)
              ? feed.map { $0.map { $0.map { $0 * 0.75 } } } : []
            if mode >= 10 {
              let angle = Double(start + 3) * 0.055
              aux = feed.map { h in
                h.enumerated().map { j, q in
                  q.map { pt in
                    let phase = Double(j + history.count)
                    return CGPoint(
                      x: 120 + 0.68 * (pt.x * cos(angle) - pt.y * sin(angle)) + 1.5 * sin(phase),
                      y: 35 + 0.61 * (pt.x * sin(angle) + pt.y * cos(angle)) + 1.5 * cos(phase))
                  }
                }
              }
            }
            if perturb {
              hands = noisy(hands, f.t * 73 + Double(start))
              aux = noisy(aux, f.t * 93 - Double(index))
            }
            // An opening seen by just one camera must not override
            // a closed grip that is positively visible in the other.
            if primaryClosed && offset >= -10 {
              for k in hands.indices { hands[k][4] = hands[k][8] }
            }
            let actions = e.read(
              hands, time: f.t, backup: aux, windowThrows: true,
              backupAge: aux.isEmpty ? 0 : Double(lag) / 30)
            for action in actions {
              switch action {
              case .begin(.fist):
                motion = ThrowMotion()
                last = .zero
              case .move(let p):
                if !e.backupMoved && !e.wristMoved { motion.add(p - last, at: f.t) }
                last = p
              case .end where abs(f.t - time) < 0.32 && e.canFling:
                if let v = e.measuredThrow
                  ?? motion.windowVelocity(at: f.t, releaseTravel: e.releaseTravel)
                {
                  if (horizontal ? v.x * sign > abs(v.y) : v.y * sign > abs(v.x)) && !hit {
                    hits += 1
                    hit = true
                  } else {
                    extra += 1
                  }
                }
              default: break
              }
            }
          }
          if flags.contains("--trace"), hit { print("hit", mode, index, start) }
        }
        counts.append(hits)
      }
      print(mode, counts, counts.reduce(0, +), "of", 7 * times.count, "wrong or duplicate", extra)
    }
  }
}
