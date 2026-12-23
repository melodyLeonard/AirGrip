import Foundation

struct Frame: Decodable {
  let stage: Int
  let t: Double
  let points: [[Double]]
}
@main struct Replay {
  static func main() throws {
    guard CommandLine.arguments.count > 1 else {
      print("Usage: replay path.jsonl [quietStart quietEnd ...]")
      return
    }
    let args = CommandLine.arguments.dropFirst(2).compactMap { Double($0) }
    let quiet = stride(from: 0, to: args.count - 1, by: 2).compactMap { k in
      args[k] <= args[k + 1] ? args[k]...args[k + 1] : nil
    }
    let raw = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
    let frames = raw.split(separator: "\n").compactMap {
      try? JSONDecoder().decode(Frame.self, from: Data($0.utf8))
    }.filter { $0.stage >= 0 }
    guard let first = frames.first else { return }
    var engine = GestureEngine()
    var last = CGPoint.zero
    var sum = 0.0
    var held = 0.0
    var n = 0
    var count = 0
    var zoom = 0
    for f in frames {
      let t = f.t - first.t
      let h = engine.resolve(
        f.points.map { $0.count != 2 || $0[0] < 0 ? nil : CGPoint(x: $0[0], y: $0[1]) }, time: f.t)
      if h?.pose == .fist { count += 1 }
      for a in engine.read(h, time: f.t) {
        switch a {
        case .move(let p):
          let d = (p - last).length
          if quiet.contains(where: { $0.contains(t) }) {
            held += d
          }
          if n == 0 { print("first movement", t) }
          sum += d
          last = p
          n += 1
        case .zoom(let step):
          zoom += step
          print(t, step)
        default:
          print(String(format: "%.2f", t), a, last)
          last = .zero
        }
      }
    }
    print("fist frames", count, "moves", n, "travel", sum, "quiet travel", held, "net zoom", zoom)
  }
}
