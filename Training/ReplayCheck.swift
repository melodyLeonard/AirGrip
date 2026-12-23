import Foundation

// Replays saved hand landmarks through the real recognizer twice: as recorded,
// then through the smoothing and fist grab. No camera and no input events.
struct Row: Decodable {
  let t: Double
  let cue: String?
  let attempt: Int?
  let stage: Int?
  let hands: [[[Double]]]?
  let points: [[Double]]?
  // The first recording stored one hand as points.
  var all: [[[Double]]]? { hands ?? points.map { $0.isEmpty ? [] : [$0] } }
}
struct Tally {
  var starts = 0, breaks = 0, zooms = 0, activeFrames = 0
  var travel = 0.0
}
@main struct ReplayCheck {
  static func run(_ rows: [Row], _ mode: Int) -> [Tally] {
    var engine = Express()
    var filter = Smoothing()
    var fist = Fist()
    filter.repair = mode == 1 || mode >= 3
    filter.filter = mode == 2 || mode >= 3
    filter.gripOnly = mode >= 4
    var done = [Tally]()
    var group = key(rows[0])
    var tally = Tally()
    var last = CGPoint.zero
    var ended = -9.0
    for row in rows {
      if key(row) != group {
        done.append(tally)
        tally = Tally()
        group = key(row)
        // Self-paced attempts are separate. Timed cues are one continuous take.
        if row.attempt != nil {
          engine = Express()
          filter = Smoothing()
          fist = Fist()
          filter.repair = mode == 1 || mode >= 3
          filter.filter = mode == 2 || mode >= 3
    filter.gripOnly = mode >= 4
          last = .zero
          ended = -9
        }
      }
      var hands: [Joints] = (row.all ?? []).map { hand in
        hand.map { q in
          q.count >= 2 && q[0] >= 0 && (q.count < 3 || q[2] >= 0.32)
            ? CGPoint(x: q[0], y: q[1]) : nil
        }
      }
      if mode > 0 { hands = filter.read(hands, time: row.t) }
      if mode == 5 { hands = fist.read(hands, time: row.t, grabbing: engine.active == .fist) }
      for event in engine.read(hands, time: row.t) {
        switch event {
        case .begin(let pose):
          last = .zero
          if pose != .pinch {
            tally.starts += 1
            if row.t - ended < 0.35 { tally.breaks += 1 }
          }
        case .move(let p):
          tally.travel += (p - last).length
          last = p
        case .zoom: tally.zooms += 1
        case .end: ended = row.t
        }
      }
      if engine.active != nil { tally.activeFrames += 1 }
    }
    done.append(tally)
    return done
  }
  static func key(_ row: Row) -> String {
    "\(row.stage ?? 0) \(row.cue ?? "all") #\(row.attempt ?? 0)"
  }
  static func main() throws {
    // Without arguments, use the saved recordings and keep a copy of the report.
    let root = URL.moviesDirectory.appending(path: "AirGrip")
    var paths = Array(CommandLine.arguments.dropFirst())
    var report = ""
    func say(_ line: String) {
      print(line)
      report += line + "\n"
    }
    let bare = paths.isEmpty
    if bare {
      for folder in try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() {
        for name in [
          "session.jsonl", "gestures.jsonl", "Motion9/grab29.jsonl", "Motion11/grab30.jsonl",
          "Motion20/pinch32.jsonl", "Motion12/grab31.jsonl",
        ] {
          let file = root.appending(path: folder).appending(path: name).path
          if FileManager.default.fileExists(atPath: file) { paths.append(file) }
        }
      }
    }
    defer {
      if bare {
        try? report.write(
          to: root.appending(path: "fist-result.txt"), atomically: true, encoding: .utf8)
      }
    }
    say("breaks = gesture restarted within 0.35 s of ending (a cut-out)")
    for path in paths {
      let data = try Data(contentsOf: URL(fileURLWithPath: path))
      let rows = data.split(separator: 10).compactMap {
        try? JSONDecoder().decode(Row.self, from: Data($0))
      }
      say("\n" + path)
      let usable = rows.filter { $0.all != nil }
      guard !usable.isEmpty else { continue }
      var names = [String]()
      for row in usable where names.last != key(row) { names.append(key(row)) }
      let modes = [0, 4, 5].map { run(usable, $0) }
      say("each value: original / smoothed / smoothed + fist")
      for i in names.indices {
        func line(_ f: (Tally) -> Int) -> String {
          modes.map { String(f($0[i])) }.joined(separator: "/")
        }
        say(
          "\(names[i]) | starts " + line { $0.starts } + " breaks " + line { $0.breaks }
            + " active " + line { $0.activeFrames } + " zoom " + line { $0.zooms } + " travel "
            + line { Int($0.travel) })
      }
    }
  }
}
