import Foundation

// Replay the timed cues without feeding their labels to the recognizer.
struct Sample: Decodable {
  let stage: Int
  let video: Double
  let t: Double
  let points: [[Double]]?
  let attempt: Int?
  let cue: String
  let hands: [[[Double]]]?
}
@main struct Evaluate {
  static func main() throws {
    guard CommandLine.arguments.count > 1 else {
      print("evaluate gestures.jsonl [round]")
      return
    }
    let round = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) : nil
    let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    let rows = data.split(separator: 10).compactMap {
      try? JSONDecoder().decode(Sample.self, from: Data($0))
    }
    var engine = Express()
    var last = CGPoint.zero
    for i in 0..<24 where round == nil || i / 12 + 1 == round {
      let stage = rows.filter { $0.stage == i }
      for attempt in Set(stage.map { $0.attempt ?? 0 }).sorted() {
        let batch = stage.filter { ($0.attempt ?? 0) == attempt }
        if attempt > 0 {
          engine = Express()
          last = .zero
          print("Attempt", attempt, terminator: "  ")
        }
        guard let head = batch.first else { continue }
        var dx = 0.0
        var dy = 0.0
        var path = 0.0
        var plus = 0
        var minus = 0
        var active = [String: Int]()
        for f in batch {
          let points: [CGPoint?] = (f.points ?? []).map {
            $0.count == 2 && $0[0] >= 0 ? CGPoint(x: $0[0], y: $0[1]) : nil
          }
          let all: [Joints] =
            f.hands?.map { hand in
              hand.map { q in q.count == 2 && q[0] >= 0 ? CGPoint(x: q[0], y: q[1]) : nil }
            } ?? [points]
          for event in engine.read(all, time: f.t) {
            switch event {
            case .begin: last = .zero
            case .move(let p):
              let d = p - last
              dx += d.x
              dy += d.y
              path += d.length
              last = p
            case .zoom(let step): if step > 0 { plus += 1 } else { minus += 1 }
            case .end: break
            }
          }
          if let pose = engine.active { active[pose.rawValue, default: 0] += 1 }
        }
        print(
          i, head.cue, batch.count, active, "xy", Int(dx), Int(dy), "travel", Int(path), "zoom",
          plus,
          minus)
      }
    }
  }
}
