import Foundation

private struct Frame: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct DragBench {
  static func main() throws {
    for path in CommandLine.arguments.dropFirst() {
      let name = URL(fileURLWithPath: path).lastPathComponent
      let rows = try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10).map {
        try JSONDecoder().decode(Frame.self, from: Data($0))
      }
      for canvas in [false, true] {
        var model = Express(canvas: canvas)
        var pan = CanvasPan()
        var last = CGPoint.zero
        var prev = CGPoint.zero
        var active = false
        var changes = [Double]()
        var left = 0.0
        var right = 0.0
        var vertical = 0.0
        var peak = 0.0
        var starts = 0
        var pauses = 0
        var observed = 0
        for r in rows {
          let joints: [Joints] = r.hands.map {
            $0.map { $0[2] >= 0.32 ? CGPoint(x: $0[0], y: $0[1]) : nil }
          }
          var d = CGPoint.zero
          let was = active
          for a in model.read(joints, time: r.t, windowThrows: !canvas) {
            switch a {
            case .begin(let p):
              active = p == .fist
              pan = CanvasPan()
              last = .zero
              if active { starts += 1 }
            case .move(let p) where active:
              d = canvas ? pan.delta(p, time: r.t) : p - last
              last = p
            case .end: active = false
            default: break
            }
          }
          if was || active {
            if model.label == "Grip paused" { pauses += 1 }
            observed += 1
            var step = DisplayStep()
            let first = step.start(d)
            for v in [first, step.finish()] {
              changes.append((v - prev).length)
              prev = v
              peak = max(peak, v.length)
            }
            left += max(0, -d.x)
            right += max(0, d.x)
            vertical += abs(d.y)
          }
        }
        let p95 = changes.isEmpty ? 0 : changes.sorted()[Int(Double(changes.count) * 0.95)]
        let rms = sqrt(changes.reduce(0.0) { $0 + $1 * $1 } / Double(max(changes.count, 1)))
        print(
          name, canvas ? "canvas" : "window", "L/R/Y", Int(left), Int(right), Int(vertical),
          "step change p95/rms", Int(p95), Int(rms), "peak", Int(peak), "starts", starts,
          "pause/frames", pauses, observed)
      }
    }
  }
}
