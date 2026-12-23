import Foundation

struct ClipFrame: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct CheckClip {
  static func main() throws {
    guard CommandLine.arguments.count == 2 else {
      print("Usage: check /path/to/joints.jsonl")
      return
    }
    let rows = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    var engine = Express()
    var last = CGPoint.zero
    var down = 0.0
    var up = 0.0
    for line in rows.split(separator: 10) {
      let f = try JSONDecoder().decode(ClipFrame.self, from: Data(line))
      let hands: [Joints] = f.hands.map {
        $0.map { q in q.count == 3 && q[2] >= 0.32 ? CGPoint(x: q[0], y: q[1]) : nil }
      }
      for event in engine.read(hands, time: f.t) {
        let time = String(format: "%.3f", f.t)
        switch event {
        case .begin(let p):
          if p != .pinch { print(time, p, engine.label) }
          last = .zero
          down = 0
          up = 0
        case .end:
          if last.length > 0 {
            print(time, "end", Int(last.x), Int(last.y), "down", Int(down), "up", Int(up))
          }
        case .zoom(let z): print(time, "zoom", z, engine.label)
        case .move(let d):
          down += max(0, d.y - last.y)
          up += max(0, last.y - d.y)
          if last == .zero { print(time, "start", Int(d.x), Int(d.y)) }
          last = d
        }
      }
    }
  }
}
