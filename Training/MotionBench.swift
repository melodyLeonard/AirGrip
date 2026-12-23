import Foundation

private struct Row: Decodable {
  let video: Double
  let stage, attempt: Int
  let hands: [[[Double]]]
}
private struct Choice: Decodable {
  let index, attempt: Int
  let status: String
}
@main struct MotionBench {
  static func main() throws {
    guard CommandLine.arguments.count == 2 else {
      print("motion session.jsonl")
      exit(2)
    }
    var keep = [Int: Int]()
    var rows = [Row]()
    let decoder = JSONDecoder()
    for line in try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])).split(
      separator: 10)
    {
      let data = Data(line)
      if let r = try? decoder.decode(Row.self, from: data) {
        rows.append(r)
      } else if let c = try? decoder.decode(Choice.self, from: data), c.status == "accepted" {
        keep[c.index] = c.attempt
      }
    }
    for k in keep.keys.sorted() {
      var engine = Express(canvas: k != 2)
      var pan = CanvasPan()
      var stroke = PageStroke()
      var pose: Pose?
      var last = CGPoint.zero
      var total = CGPoint.zero
      var prior = 0.0
      var travel = 0.0
      var blocked = 0
      var lengths = [Double]()
      var rawLengths = [Double]()
      var rawScroll=[Double](), newScroll=[Double](),segment=0.0
      func median(_ values:[Double])->Int {
        if values.isEmpty {return 0}
        let a=values.sorted()
        return Int(((a[(a.count-1)/2]+a[a.count/2])/2).rounded())
      }
      var count = 0
      var scrolls = 0
      var oldNet = 0.0
      var newNet = 0.0
      for r in rows where r.stage == k && r.attempt == keep[k] {
        let hands: [Joints] = r.hands.map { h in
          h.map { q in q.count == 2 && q[0] >= 0 ? CGPoint(x: q[0], y: q[1]) : nil }
        }
        for event in engine.read(hands, time: r.video) {
          switch event {
          case .begin(let p):
            pose = p
            last = .zero
            total = .zero
            pan = CanvasPan()
            if p == .two {
              segment=0
              stroke.begin()
              scrolls += 1
            } else {
              stroke = PageStroke()
            }
            if p == .fist { count += 1 }
          case .move(let p):
            if pose == .fist {
              let delta = pan.delta(p, time: r.video)
              total = total + delta
              prior += (p - last).length
              travel += delta.length
            } else if pose == .two {
              let dy = stroke.delta(p.y, time: r.video)
              if dy == 0 && abs(p.y - last.y) >= 6 { blocked += 1 }
              oldNet += (p.y - last.y) * 0.65
              newNet += dy
              segment+=dy
            }
            last = p
          case .end:
            if pose == .fist { lengths.append(total.length);rawLengths.append(last.length) }
            if k == 2 && pose == .two {
              rawScroll.append(abs(last.y*0.65));newScroll.append(abs(segment))
              print("scroll end", String(format: "%.2f", r.video), Int(last.y * 0.65), Int(segment))
            }
            pose = nil
          case .zoom: break
          }
        }
      }
      print(
        "case", k, "grabs", count, "travel", Int(prior), Int(travel), "median",
        median(rawLengths),median(lengths),"median scroll",median(rawScroll),median(newScroll), "scrolls", scrolls, "blocked",
        blocked, "net", Int(oldNet), Int(newNet))
    }
  }
}
