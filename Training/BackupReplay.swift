import Foundation

// Perturb a copy of each recording as a second viewpoint. Only the
// primary loses short stretches of landmarks. This is not live data.
private struct Row: Decodable {
  let t: Double
  let hands: [[[Double]]]
}

@main struct BackupReplay {
  static func main() throws {
    for path in CommandLine.arguments.dropFirst() {
      let rows = try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10).map {
        try JSONDecoder().decode(Row.self, from: Data($0))
      }
      var paused = 0
      var recovered = 0
      var jumps = 0
      var falseDrift = 0
      var gaps = 0
      var silentReturns = 0
      var resumed = 0
      var backsteps = 0
      var changes = [Double]()
      for phase in 0..<16 {
        var e = Express()
        var last = CGPoint.zero
        var prior = CGPoint.zero
        var supported = 0
        for (index, row) in rows.enumerated() {
          let hands: [Joints] = row.hands.map { hand in
            hand.map { a in
              a[2] >= 0.32 ? CGPoint(x: a[0], y: a[1]) : nil
            }
          }
          let aux: [Joints] = hands.map { h in
            h.enumerated().map { i, p in
              p.map {
                $0 * 0.69 + CGPoint(x: 120 + sin(Double(i + index)), y: 12 + cos(Double(index + i)))
              }
            }
          }
          let obscured = (index + phase) % 16 < 2 && e.active == .fist
          var primary = hands
          if obscured {
            gaps += 1
            var low = [CGPoint?](repeating: nil, count: 21)
            low[5] = CGPoint(x: 50, y: 1020)
            low[9] = CGPoint(x: 80, y: 1000)
            low[8] = CGPoint(x: 85, y: 1040)
            primary = [low]
          }
          let returning = !obscured && supported >= 2 && e.active == .fist
          var delta = CGPoint.zero
          let events = e.read(primary, time: row.t, backup: aux, windowThrows: true)
          if obscured && e.label == "Grip paused" { paused += 1 }
          if obscured && e.backupMoved { recovered += 1 }
          for event in events {
            if case .begin = event { last = .zero }
            if case .move(let q) = event {
              if obscured && (q - last).length > 149 { jumps += 1 }
              if obscured && !e.backupMoved { falseDrift += 1 }
              delta = q - last
              last = q
            }
          }
          if returning && e.active == .fist {
            if delta == .zero { silentReturns += 1 } else { resumed += 1 }
            if delta.x * prior.x + delta.y * prior.y < 0 { backsteps += 1 }
          }
          if e.active == .fist && (obscured || returning) { changes.append((delta - prior).length) }
          supported = obscured && e.backupMoved ? supported + 1 : 0
          prior = delta
        }
      }
      changes.sort()
      let p95 = changes.isEmpty ? 0 : changes[changes.count * 95 / 100]
      print(
        URL(fileURLWithPath: path).lastPathComponent, "masked", gaps, "paused", paused, "backup",
        recovered, "unverified", falseDrift, "overLimit", jumps, "silentReturn", silentReturns,
        "resumed", resumed, "backsteps", backsteps, "deltaP95", Int(p95))
    }
  }
}
