import Foundation

private struct Row: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct GrabReplay {
  static func main() throws {
    var causes = [String: Int]()
    var e = Express()
    var v = ThrowMotion()
    var active = false
    var last = CGPoint.zero
    var start = 0.0
    var missed = 0
    var moves = 0
    var fling = 0
    var count = 0
    var paused = 0
    for line in try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])).split(
      separator: 10)
    {
      let f = try JSONDecoder().decode(Row.self, from: Data(line))
      let h: [Joints] = f.hands.map { $0.map { $0[2] >= 0.32 ? CGPoint(x: $0[0], y: $0[1]) : nil } }
      let events = e.read(h, time: f.t, windowThrows: true)
      if active && e.label == "Grip paused" {
        causes[e.pauseReason, default: 0] += 1
        if CommandLine.arguments.contains("--details") {
          print(
            "pause", String(format: "%.2f", f.t), e.pauseReason,
            h.map { p in
              [0, 5, 9, 13, 17, 4, 8].map { p[$0].map { String(Int($0.x)) } ?? "-" }.joined(
                separator: ",")
            }.joined(separator: " "))
        }
        missed += 1
        paused += 1
      }
      for a in events {
        switch a {
        case .begin(.fist):
          v = ThrowMotion()
          start = f.t
          count += 1
          last = .zero
          missed = 0
          moves = 0
          active = true
        case .move(let q) where active:
          if !e.wristMoved && !e.backupMoved { v.add(q - last, at: f.t) }
          last = q
          moves += 1
        case .end where active:
          let speed =
            e.canFling
            ? e.measuredThrow ?? v.windowVelocity(at: f.t, releaseTravel: e.releaseTravel) : nil
          if speed != nil { fling += 1 }
          print(
            String(format: "%.2f–%.2f", start, f.t), Int(last.x), Int(last.y), "moves", moves,
            "paused", missed,
            speed.map { "throw \(Int($0.x)) \(Int($0.y))" } ?? (e.canFling ? "slow" : "blocked"))
          active = false
        default: break
        }
      }
    }
    print("causes", causes)
    print("starts", count, "paused", paused, "throws", fling)
  }
}
