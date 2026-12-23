import Foundation

// Compose short transitions from saved measured poses. No camera or desktop events.
private struct Frame: Decodable {
  let video: Double
  let stage, attempt: Int
  let hands: [[[Double]]]
  var points: [Joints] {
    hands.map { h in h.map { p in p.count == 2 && p[0] >= 0 ? CGPoint(x: p[0], y: p[1]) : nil } }
  }
}
private struct Accepted: Decodable {
  let index, attempt: Int
  let status: String
}
private struct Clip {
  let t: Double
  let p: [Joints]
}
private struct Source {
  let clip: [Clip]
  let index: Int
  var t: Double { clip[index].t }
}
private struct Stats {
  var runs = 0, started = 0, wrong = 0, duplicated = 0
  var delay = [Double]()
  mutating func run(_ state: Express, _ clip: [Clip], _ target: Pose) {
    var model = state
    runs += 1
    var found = false
    for f in clip {
      for a in model.read(f.p, time: 10 + f.t) {
        if case .begin(let kind) = a {
          if kind != target {
            wrong += 1
          } else if found {
            duplicated += 1
          } else {
            started += 1
            delay.append(f.t)
            found = true
          }
        }
      }
    }
  }
  func report(_ name: String) {
    let sorted = delay.sorted()
    let median = sorted.isEmpty ? -1 : Int((sorted[sorted.count / 2] * 1000).rounded())
    print(
      name, "starts", started, "trials", runs, "wrong", wrong, "repeated", duplicated,
      "median ms from cut", median)
  }
}
@main struct SwitchBench {
  static func main() throws {
    guard CommandLine.arguments.count == 2 else {
      print("switch-bench session.jsonl")
      exit(2)
    }
    let raw = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    var rows = [Frame]()
    var keep = [Int: Int]()
    let decoder = JSONDecoder()
    for line in raw.split(separator: 10) {
      if let f = try? decoder.decode(Frame.self, from: Data(line)) {
        rows.append(f)
      } else if let b = try? decoder.decode(Accepted.self, from: Data(line)), b.status == "accepted"
      {
        keep[b.index] = b.attempt
      }
    }
    func starts(_ stage: Int, _ label: String) -> [Source] {
      let clip = rows.filter { $0.stage == stage && $0.attempt == keep[stage] }.map {
        Clip(t: $0.video, p: $0.points)
      }
      var model = Express()
      var hits = [Source]()
      for (i, r) in clip.enumerated() {
        let actions = model.read(r.p, time: r.t + 1)
        if actions.contains(where: {
          if case .begin = $0 { return true }
          return false
        }), model.label == label {
          hits.append(Source(clip: clip, index: i))
        }
      }
      return hits
    }
    let zoom = starts(4, "Two-hand zoom")
    let scroll = starts(2, "Finger scroll")
    let grab = starts(1, "Pinch sweep")
    guard !zoom.isEmpty && !scroll.isEmpty && !grab.isEmpty else {
      print("Missing source movements")
      exit(2)
    }
    print("source starts", zoom.count, scroll.count, grab.count)
    for (from, to, pose, name) in [
      (zoom, scroll, Pose.two, "Zoom to scroll"), (scroll, grab, Pose.fist, "Scroll to grab"),
    ] {
      var stats = Stats()
      for src in from {
        var warm = Express()
        for r in src.clip.prefix(src.index + 1) { _ = warm.read(r.p, time: 10 + (r.t - src.t)) }
        guard let wrist = warm.selected.first ?? nil else { continue }
        for suffix in to {
          for lead in 1...4 where suffix.index >= lead {
            let cut = suffix.index - lead
            let first = suffix.clip[cut]
            guard first.p.count == 1, let start = first.p[0][0] else { continue }
            let translated = suffix.clip[cut...].prefix(while: { $0.t - first.t <= 0.31 }).map {
              f in
              Clip(t: f.t - first.t, p: f.p.map { h in h.map { $0.map { $0 + (wrist - start) } } })
            }
            for rate in [0.85, 1.0, 1.15] {
              let sequence = translated.map { Clip(t: ($0.t + 1.0 / 30.0) * rate, p: $0.p) }.filter
              { $0.t <= 0.25 }
              stats.run(warm, sequence, pose)
            }
          }
        }
      }
      stats.report(name)
    }
  }
}
