import Foundation

// Fork each recorded drag and suppress both views. Count a resumed grip
// only if the reference stayed active throughout and the first return.
private struct Sample: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct PalmLoss {
  static func main() throws {
    let args = CommandLine.arguments.dropFirst()
    let trace = args.contains("--trace")
    let follow = args.contains("--follow") || trace
    let clips = try args.filter { $0 != "--follow" && $0 != "--trace" }.map { path in
      try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10).map {
        line -> (Double, [Joints]) in
        let row = try JSONDecoder().decode(Sample.self, from: Data(line))
        return (
          row.t, row.hands.map { $0.map { $0[2] < 0.32 ? nil : CGPoint(x: $0[0], y: $0[1]) } }
        )
      }
    }
    for width in 3...10 {
      var earlyEnds = 0
      var missed = 0
      var unexpected = 0
      var moving = 0
      var eligible = 0
      var survived = 0
      var hiddenMoves = 0
      var afterEnd = 0
      var extra = 0
      var retainedAfterEnd = 0
      var lateMoves = 0
      for (clip, frames) in clips.enumerated() {
        var main = Express()
        for i in frames.indices {
          defer { _ = main.read(frames[i].1, time: frames[i].0, windowThrows: true) }
          guard main.active == .fist, i + width < frames.count else { continue }
          var gap = main
          var reference = main
          var continuous = true
          var held = true
          for j in i...i + width {
            let (t, hands) = frames[j]
            let real = reference.read(hands, time: t, windowThrows: true)
            let blind = j < i + width
            let result = gap.read(blind ? [] : hands, time: t, windowThrows: true)
            continuous = continuous && reference.active == .fist && !real.contains(.end)
            held = held && gap.active == .fist && !result.contains(.end)
            for case .move in result {
              if blind {
                hiddenMoves += 1
              } else if !continuous {
                afterEnd += 1
              } else if real.isEmpty {
                extra += 1
              }
            }
          }
          if continuous {
            eligible += 1
            guard held else { continue }
            survived += 1
            // Compare movement timing for nine more samples while the
            // unmasked grip remains active. Count early ends once per gap.
            guard follow, i + width + 9 < frames.count else { continue }
            for j in (i + width + 1)...(i + width + 9) {
              let (t, hands) = frames[j]
              let real = reference.read(hands, time: t, windowThrows: true)
              if reference.active != .fist || real.contains(.end) { break }
              let result = gap.read(hands, time: t, windowThrows: true)
              if held && (gap.active != .fist || result.contains(.end)) {
                if trace { print("end", clip, width, i) }
                earlyEnds += 1
                held = false
              }
              let expected = real.contains {
                if case .move = $0 { return true }
                return false
              }
              let observed = result.contains {
                if case .move = $0 { return true }
                return false
              }
              if trace && observed != expected {
                print(expected ? "miss" : "extra", clip, width, i, j)
              }
              if expected {
                moving += 1
                if !observed { missed += 1 }
              } else if observed {
                unexpected += 1
              }
            }
          } else if held {
            retainedAfterEnd += 1
            // Detect carryover from a previous drag on the next nine
            // frames. Stop once either path starts another gesture.
            for j in (i + width + 1)..<min(frames.count, i + width + 10) {
              let (t, hands) = frames[j]
              let real = reference.read(hands, time: t, windowThrows: true)
              let result = gap.read(hands, time: t, windowThrows: true)
              if reference.active != nil || !real.isEmpty || result.contains(.end) { break }
              if result.contains(where: {
                if case .move = $0 { return true }
                return false
              }) {
                lateMoves += 1
                break
              }
            }
          }
        }
      }
      if follow {
        print(
          width, "early ends", earlyEnds, "moving", moving, "missed", missed, "extra", unexpected)
      }
      print(
        width, "held", survived, "of", eligible, "blind moves", hiddenMoves, "moves after end",
        afterEnd, "extra on quiet return", extra, "held beyond reference", retainedAfterEnd,
        "late moves", lateMoves)
    }
  }
}
