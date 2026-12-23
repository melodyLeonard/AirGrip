import Foundation

private struct Sample: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct ThrowBench {
  static func main() throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    // Manually reviewed outbound portions in IMG_0018. Times only score replay.
    let windows = [
      (0.94, 1.48), (2.39, 2.95), (3.88, 4.96), (5.78, 6.36), (7.26, 7.77), (8.59, 9.44),
      (10.35, 11.0),
    ]
    var engine = Express()
    var detector = ThrowMotion()
    var offset = CGPoint.zero
    var n = 0
    var delayed = [Int](repeating: 0, count: 6)
    var missed = 0
    var starts = 0
    var backward = 0
    var net = 0.0
    var dist = Array(repeating: 0.0, count: windows.count)
    for line in data.split(separator: 10) {
      let f = try JSONDecoder().decode(Sample.self, from: Data(line))
      let hands: [Joints] = f.hands.map {
        $0.map { a in a[2] >= 0.32 ? CGPoint(x: a[0], y: a[1]) : nil }
      }
      let i = windows.firstIndex { $0.0 <= f.t && f.t <= $0.1 }
      let before = engine
      let events = engine.read(hands, time: f.t, windowThrows: true)
      if engine.label == "Grip paused", i != nil { missed += 1 }
      for a in events {
        switch a {
        case .begin(let p):
          if p != .fist {
            print("other gesture", p)
            continue
          }
          detector = ThrowMotion()
          offset = .zero
          starts += 1
        case .move(let q):
          let d = q - offset
          offset = q
          if !engine.wristMoved && !engine.backupMoved { detector.add(d, at: f.t) }
          if let i {
            dist[i] -= d.x
            net -= d.x
            if d.x > 20 { backward += 1 }
          }
        case .end:
          // Delay the observed opening with empty frames, preserving the
          // last real displacement and exercising the tracker timeout.
          for i in delayed.indices {
            var sim = before
            for n in 0..<i { _ = sim.read([], time: f.t + Double(n) / 30, windowThrows: true) }
            let now = f.t + Double(i) / 30
            let end = sim.read(hands, time: now, windowThrows: true)
            if sim.canFling, end.contains(.end),
              let v = sim.measuredThrow
                ?? detector.windowVelocity(at: now, releaseTravel: sim.releaseTravel),
              v.x < 0
            {
              delayed[i] += 1
            }
          }
          if engine.canFling,
            let v = engine.measuredThrow
              ?? detector.windowVelocity(at: f.t, releaseTravel: engine.releaseTravel)
          {
            print("throw", f.t, Int(v.x), Int(v.y))
            n += 1
          }
        default: break
        }
      }
    }
    print("left throws, extra frames of release delay 0...5", delayed)
    print(
      "starts", starts, "throws", n, "paused outbound frames", missed, "reverse steps >20",
      backward, "net outbound", Int(net), dist.map { Int($0) })
  }
}
