import Foundation

private struct Frame: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
private struct Noise {
  var seed: UInt64
  mutating func next() -> Double {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return Double(seed >> 32) / 4_294_967_296
  }
  mutating func offset() -> CGPoint { CGPoint(x: next() * 4 - 2, y: next() * 4 - 2) }
}
@main struct DragStress {
  static func main() throws {
    for path in CommandLine.arguments.dropFirst() {
      let name = URL(fileURLWithPath: path).lastPathComponent
      let rows = try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10).map {
        try JSONDecoder().decode(Frame.self, from: Data($0))
      }
      for canvas in [false, true] {
        var results = [[Double]]()
        for run in 1...30 {
          var rng = Noise(seed: UInt64(run))
          var engine = Express(canvas: canvas)
          var pan = CanvasPan()
          var last = CGPoint.zero
          var prev = CGPoint.zero
          var starts = 0
          var active = false
          var forward = 0.0
          var reverse = 0.0
          var changes = [Double]()
          for f in rows {
            let hands: [Joints] = f.hands.map {
              $0.map { a in a[2] >= 0.32 ? CGPoint(x: a[0], y: a[1]) + rng.offset() : nil }
            }
            let was = active
            var d = CGPoint.zero
            for event in engine.read(rng.next() < 0.03 ? [] : hands, time: f.t) {
              switch event {
              case .begin(let p):
                active = p == .fist
                last = .zero
                pan = CanvasPan()
                if active { starts += 1 }
              case .end: active = false
              case .move(let q) where active:
                d = canvas ? pan.delta(q, time: f.t) : q - last
                last = q
              default: break
              }
            }
            if was || active {
              var display = DisplayStep()
              let first = display.start(d)
              for q in [first, display.finish()] {
                changes.append((q - prev).length)
                prev = q
              }
              let x = d.x * (name == "left" ? -1 : 1)
              forward += max(0, x)
              reverse += max(0, -x)
            }
          }
          results.append([
            Double(starts), forward, reverse,
            changes.isEmpty ? 0 : changes.sorted()[Int(Double(changes.count) * 0.95)],
          ])
        }
        print(
          "start counts", Dictionary(grouping: results, by: { Int($0[0]) }).mapValues { $0.count })
        print(
          name, canvas ? "canvas" : "window", "median starts / forward / reverse / p95 change",
          (0..<4).map { i in Int(results.map { $0[i] }.sorted()[15]) }, "max starts",
          Int(results.map { $0[0] }.max() ?? 0), "min starts", Int(results.map { $0[0] }.min() ?? 0)
        )
      }
    }
  }
}
