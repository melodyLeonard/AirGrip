import Foundation

// Counterfactual releases. Replace the next frame of real gestures with measured
// open-hand poses at the same wrist, then move the open hands for a third of a second.
private struct Row: Decodable {
  let stage, attempt: Int
  let video: Double
  let hands: [[[Double]]]
  var joints: [Joints] {
    hands.map { $0.map { p in p.count == 2 && p[0] >= 0 ? CGPoint(x: p[0], y: p[1]) : nil } }
  }
}
private struct Choice: Decodable {
  let status: String
  let index, attempt: Int
}
private struct Count {
  var n = 0, missed = 0, extra = 0
  mutating func test(_ model: Express, _ frame: Row, _ open: Joints, pair: Bool) {
    let anchors = frame.joints.compactMap { $0[0] }
    guard let source = open[0], !anchors.isEmpty, !pair || anchors.count == 2 else { return }
    for sign in [-1.0, 1.0] {
      n += 1
      var sim = model
      var leaked = false
      for i in 1...10 {
        let hands = anchors.enumerated().map { j, anchor -> Joints in
          let delta = CGPoint(
            x: sign * (j == 0 ? -1 : 1) * Double(i) * 28, y: sign * Double(i) * 18)
          return open.map { $0.map { $0 - source + anchor + delta } }
        }
        let a = sim.read(hands, time: frame.video + Double(i) / 30, windowThrows: true)
        if i == 1 && !pair && !a.contains(.end) { missed += 1 }
        if a.contains(where: { $0 != .end }) { leaked = true }
      }
      if leaked { extra += 1 }
    }
  }
}
@main struct ReleaseBench {
  static func main() throws {
    guard CommandLine.arguments.count == 2 else { exit(2) }
    let decoder = JSONDecoder()
    var rows = [Row]()
    var keep = [Int: Int]()
    for data in try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])).split(
      separator: 10)
    {
      if let f = try? decoder.decode(Row.self, from: Data(data)) {
        rows.append(f)
      } else if let c = try? decoder.decode(Choice.self, from: Data(data)), c.status == "accepted" {
        keep[c.index] = c.attempt
      }
    }
    let poses = rows.filter { $0.attempt == keep[$0.stage] }.flatMap { $0.joints }.filter { p in
      guard let h = Hand(p), h.pose == .open, let gap = h.gap, gap > 1.3, let tip = p[8],
        let little = p[20], let w = p[0], let m = p[9]
      else { return false }
      return (tip - little).length > h.size && m.y < w.y - 0.7 * h.size
    }
    guard !poses.isEmpty else {
      print("Missing open palm samples")
      exit(2)
    }
    let examples = stride(from: 0, to: poses.count, by: max(1, poses.count / 6)).prefix(6).map {
      poses[$0]
    }
    for k in [1, 2, 4, 6] {
      var model = Express(canvas: k == 1)
      var count = Count()
      for f in rows where f.stage == k && f.attempt == keep[k] {
        let events = model.read(f.joints, time: f.video, windowThrows: true)
        guard model.active != nil || (model.label == "Two-hand zoom" && !events.isEmpty) else {
          continue
        }
        for open in examples { count.test(model, f, open, pair: model.active == nil) }
      }
      print(
        "case", k + 1, "trials", count.n, "missed first end", count.missed,
        "trials with subsequent output", count.extra)
    }
  }
}
