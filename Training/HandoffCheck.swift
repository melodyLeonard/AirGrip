import Foundation

// Fork the recognizer at each observed drag. Compare the same return
// sample with and without primary occlusion, preserving the pre-gap state.
private struct Row: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
private struct Frame {
  let t: Double
  let hands: [Joints]
  let other: [Joints]
}
private struct Track {
  var lag: Int
  var e = Express()
  var last = CGPoint.zero
  mutating func step(_ f: Frame, _ backup: [Joints], blind: Bool = false) -> CGPoint {
    var delta = CGPoint.zero
    for event in e.read(
      blind ? [] : f.hands, time: f.t, backup: backup, windowThrows: true,
      backupAge: Double(lag) / 30)
    {
      if case .begin = event { last = .zero }
      if case .move(let p) = event {
        delta = p - last
        last = p
      }
    }
    return delta
  }
}
@main struct HandoffCheck {
  static func main() throws {
    let angled = CommandLine.arguments.contains("--angled")
    let clips = try CommandLine.arguments.dropFirst().filter {
      $0 != "--angled" && $0 != "--smooth"
    }.map { path in
      try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10).enumerated().map {
        n, line -> Frame in
        let row = try JSONDecoder().decode(Row.self, from: Data(line))
        let hands: [Joints] = row.hands.map {
          $0.map { $0[2] >= 0.32 ? CGPoint(x: $0[0], y: $0[1]) : nil }
        }
        let other: [Joints] = hands.map { h in
          h.enumerated().map { i, p in
            p.map { point in
              let phase = Double(i + n)
              if angled {
                return CGPoint(
                  x: 125 + 0.67 * point.x - 0.11 * point.y + 1.6 * sin(phase),
                  y: 22 + 0.11 * point.x + 0.62 * point.y + 1.6 * cos(phase))
              }
              return point * 0.69 + CGPoint(x: 120 + sin(phase), y: 12 + cos(phase))
            }
          }
        }
        return Frame(t: row.t, hands: hands, other: other)
      }
    }
    for lag in 0...2 {
      for width in 1...3 {
        var active = 0
        var silent = 0
        var contrary = 0
        var quiet = 0
        var drift = 0
        var missedEnd = 0
        var changes = [Double]()
        var movingChanges = [Double]()
        var travel = 0.0
        for frames in clips {
          var main = Track(lag: lag)
          func aux(_ i: Int) -> [Joints] { frames[max(0, i - lag)].other }
          for i in frames.indices {
            defer { _ = main.step(frames[i], aux(i)) }
            guard main.e.active == .fist, i + width < frames.count else { continue }
            var baseline = main
            var gap = main
            var previous = CGPoint.zero
            var supported = true
            for j in i..<(i + width) {
              _ = baseline.step(frames[j], aux(j))
              previous = gap.step(frames[j], aux(j), blind: true)
              if !gap.e.backupMoved || baseline.e.active != .fist {
                supported = false
                break
              }
            }
            guard supported else { continue }
            let j = i + width
            let wanted = baseline.step(frames[j], aux(j))
            let got = gap.step(frames[j], aux(j))
            if baseline.e.active != .fist {
              if got != .zero { missedEnd += 1 }
              continue
            }
            if wanted.length < 1 {
              quiet += 1
              if got != .zero { drift += 1 }
            } else if wanted.x * previous.x + wanted.y * previous.y > 0 {
              active += 1
              if got == .zero {
                silent += 1
              } else {
                movingChanges.append((got - previous).length)
                travel += got.length
              }
              if wanted.x * got.x + wanted.y * got.y < 0 { contrary += 1 }
            }
            changes.append((got - previous).length)
          }
        }
        changes.sort()
        if CommandLine.arguments.contains("--smooth") {
          movingChanges.sort()
          let p95 = movingChanges.isEmpty ? 0 : movingChanges[movingChanges.count * 95 / 100]
          print(
            "moving", movingChanges.count, "distance", travel, "sumChange",
            movingChanges.reduce(0, +), "p95", p95)
        }
        print(
          "lag", lag, "gap", width, "moving", active, "stalls", silent, "contrary", contrary,
          "quiet", quiet, "extra", drift, "onEnd", missedEnd, "p95",
          changes.isEmpty ? 0 : Int(changes[changes.count * 95 / 100]))
      }
    }
  }
}
