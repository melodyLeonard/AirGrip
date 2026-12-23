import Foundation

private struct Frame: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
private struct Stats {
  var raw = [Double](), smooth = [Double]()
  var rawTravel = 0.0, newTravel = 0.0
  var starts = 0, throwsCount = 0
  var priorRaw = CGPoint.zero, priorSmooth = CGPoint.zero
  mutating func measure(_ d: CGPoint, page: Bool) {
    var step = DisplayStep()
    let a = step.start(d, page: page)
    let b = step.finish()
    precondition((a + b - d).length < 0.001)
    for (p, q) in [(d, a), (CGPoint.zero, b)] {
      raw.append((p - priorRaw).length)
      smooth.append((q - priorSmooth).length)
      priorRaw = p
      priorSmooth = q
      rawTravel += p.length
      newTravel += q.length
    }
  }
  func report(_ label: String) {
    func p95(_ a: [Double]) -> Int {
      a.isEmpty ? 0 : Int(a.sorted()[Int(Double(a.count) * 0.95)].rounded())
    }
    print(
      label, "starts", starts, "fast releases", throwsCount, "p95 change in step", p95(raw),
      p95(smooth), "path", Int(rawTravel), Int(newTravel))
  }
}
@main struct SmoothBench {
  static func main() throws {
    let rows = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])).split(
      separator: 10
    ).map { try JSONDecoder().decode(Frame.self, from: Data($0)) }
    print(
      rows.count,
      "frames. Nominal two display updates per camera frame, before fling. Original and split commands."
    )
    for canvas in [false, true] {
      var model = Express(canvas: canvas)
      var stats = [Stats(), Stats()]
      var pan = CanvasPan()
      var page = PageStroke()
      var motion = ThrowMotion()
      var last = CGPoint.zero
      var pose: Pose?
      var zoom = 0
      for r in rows {
        var delta = CGPoint.zero
        let hands: [Joints] = r.hands.map {
          $0.map { x in x[2] >= 0.32 ? CGPoint(x: x[0], y: x[1]) : nil }
        }
        for action in model.read(hands, time: r.t) {
          switch action {
          case .begin(let kind):
            pose = kind
            last = .zero
            motion = ThrowMotion()
            pan = CanvasPan()
            page.begin()
            if kind != .pinch { stats[kind == .fist ? 0 : 1].starts += 1 }
          case .move(let p):
            let raw = p - last
            if pose == .fist {
              delta = canvas ? pan.delta(p, time: r.t) : raw
            } else {
              delta = CGPoint(x: 0, y: page.delta(p.y, time: r.t))
            }
            if delta != .zero { motion.add(raw, at: r.t) }
            last = p
          case .end:
            if model.canFling && pose != .pinch
              && motion.velocity(at: r.t, scroll: pose == .two, releaseTravel: model.releaseTravel)
                != nil
            {
              stats[pose == .fist ? 0 : 1].throwsCount += 1
              print("fast candidate", pose!.rawValue, r.t)
            }
            if model.didRelease && pose != .two { page = PageStroke() }
            pose = nil
          case .zoom: zoom += 1
          }
        }
        if pose == .fist || pose == .two {
          stats[pose == .fist ? 0 : 1].measure(delta, page: pose == .two && !canvas)
        }
      }
      stats[0].report(canvas ? "Canvas" : "Window")
      if !canvas {
        stats[1].report("Browser")
        print("zoom commands", zoom)
      }
    }
  }
}
