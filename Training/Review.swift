import Foundation

// Render the accepted attempts as a private, self-contained offline timeline.
private struct Capture: Decodable {
  let cue: String
  let stage, attempt: Int
  let t, video: Double
  let events: [String]
  let hands: [[[Double]]]
}
private struct Choice: Decodable {
  let index, attempt: Int
  let status: String
}
private struct Clip: Encodable {
  let name: String
  var times = [Int]()
  var frames = [[[Int]]]()
  var live = [[Int]]()
  var replay = [[Int]]()
}
@main struct Review {
  static func main() throws {
    let args = CommandLine.arguments
    guard args.count == 4 else {
      print("review session.jsonl Training/Review.html output.html")
      exit(2)
    }
    let data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
    let decoder = JSONDecoder()
    var accepted = [Int: Int]()
    var frames = [Capture]()
    for line in data.split(separator: 10) {
      if let f = try? decoder.decode(Capture.self, from: Data(line)) {
        frames.append(f)
      } else if let b = try? decoder.decode(Choice.self, from: Data(line)), b.status == "accepted" {
        accepted[b.index] = b.attempt
      }
    }
    var clips = [Clip]()
    for key in accepted.keys.sorted() {
      let group = frames.filter { $0.stage == key && $0.attempt == accepted[key] }
      guard let first = group.first else { continue }
      var clip = Clip(name: first.cue)
      var model = Express()
      for (i, f) in group.enumerated() {
        let hands: [Joints] = f.hands.filter { $0.count == 21 }.map { hand in
          hand.map { $0.count == 2 && $0[0] >= 0 ? CGPoint(x: $0[0], y: $0[1]) : nil }
        }
        clip.times.append(Int((f.video * 1000).rounded()))
        clip.frames.append(
          hands.map {
            $0.flatMap { p in
              p.map { [Int($0.x.rounded()), Int($0.y.rounded())] } ?? [-1, -1]
            }
          })
        for e in f.events {
          if e.hasPrefix("begin(") && e.hasSuffix(".fist)") { clip.live.append([i, 0]) }
          if e.hasPrefix("begin(") && e.hasSuffix(".two)") { clip.live.append([i, 1]) }
          if e == "zoom(1)" || e == "zoom(-1)" { clip.live.append([i, e == "zoom(1)" ? 2 : 3]) }
        }
        for a in model.read(hands, time: f.t) {
          switch a {
          case .begin(.fist): clip.replay.append([i, 0])
          case .begin(.two): clip.replay.append([i, 1])
          case .zoom(let step): clip.replay.append([i, step > 0 ? 2 : 3])
          default: break
          }
        }
      }
      clips.append(clip)
    }
    guard !clips.isEmpty else { exit(2) }
    let payload = String(decoding: try JSONEncoder().encode(clips), as: UTF8.self)
      .replacingOccurrences(of: "<", with: "\\u003c")
    let html = try String(contentsOfFile: args[2], encoding: .utf8).replacingOccurrences(
      of: "/*DATA*/", with: payload)
    let output = URL(fileURLWithPath: args[3])
    try Data(html.utf8).write(to: output, options: .withoutOverwriting)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: output.path)
  }
}
