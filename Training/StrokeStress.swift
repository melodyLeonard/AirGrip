import Foundation

private struct Sample: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct StrokeStress {
  static func main() throws {
    for path in CommandLine.arguments.dropFirst() {
      let name = URL(fileURLWithPath: path).lastPathComponent
      let rows = try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10).map {
        try JSONDecoder().decode(Sample.self, from: Data($0))
      }
      let sign = name == "down" ? 1 : (["scroll", "swipe"].contains(name) ? -1 : 0)
      var counts = [Int]()
      var wrong = 0
      var slowWrong = 0
      var travel = [Int]()
      var flings = [Int]()
      var failed = 0
      // Reviewed vertical releases in IMG_0031. Only used for scoring.
      let vertical: [(Double, Double)] = [
        (18.7, 1), (20.6, 1), (33.45, -1), (34.8, -1), (36.25, 1), (38.05, 1), (39.7, 1),
        (41.1, -1), (42.55, -1),
      ]
      var hits = [Int](repeating: 0, count: vertical.count)
      var extra = [Int: Int]()
      for trial in 1...30 {
        var seed = UInt64(trial)
        func random() -> Double {
          seed = seed &* 6_364_136_223_846_793_005 &+ 1
          return Double(seed >> 32) / 4_294_967_296
        }
        var e = Express()
        var router = SwipeRouter()
        var page = PageStroke()
        var motion = ThrowMotion()
        var last = CGPoint.zero
        var pose: Pose?
        var n = 0
        var s = 0
        var toss = 0
        var used = Set<Int>()
        for row in rows {
          var hands: [Joints] = row.hands.map {
            $0.map { p in
              p[2] < 0.32 ? nil : CGPoint(x: p[0] + random() * 4 - 2, y: p[1] + random() * 4 - 2)
            }
          }
          if random() < 0.03 { hands = [] }
          let was = e.active
          let a = e.read(hands, time: row.t, windowThrows: true)
          let output = router.route(
            a, hands: hands, time: row.t, dragging: was == .fist || e.active == .fist)
          if router.swipe != 0 {
            if router.swipe * Double(sign) > 0 { n += 1 } else { wrong += 1 }
            page = PageStroke()
            pose = nil
          }
          for event in output {
            switch event {
            case .begin(let p):
              pose = p
              page.begin()
              motion = ThrowMotion()
              last = .zero
            case .move(let q):
              if pose == .two {
                let d = Int(page.delta(q.y, time: row.t))
                if d * sign > 0 { s += abs(d) } else { slowWrong += abs(d) }
              } else if pose == .fist {
                if !e.wristMoved && !e.backupMoved { motion.add(q - last, at: row.t) }
                last = q
              }
            case .end:
              if pose == .fist && e.canFling,
                let v = e.measuredThrow
                  ?? motion.windowVelocity(at: row.t, releaseTravel: e.releaseTravel)
              {
                if name == "grab31" {
                  if abs(v.y) > abs(v.x) {
                    if let i = vertical.firstIndex(where: {
                      abs($0.0 - row.t) < 0.32 && $0.1 * v.y > 0
                    }), used.insert(i).inserted {
                      hits[i] += 1
                      toss += 1
                    } else {
                      failed += 1
                      extra[Int(row.t * 10), default: 0] += 1
                    }
                  }
                } else if name == "grab30" {
                  let right = (8.35...9.30).contains(row.t) || (19.3...21.3).contains(row.t)
                  let good =
                    row.t < 3.4
                    ? v.y > abs(v.x) : row.t < 23.3 && abs(v.x) > abs(v.y) && (v.x > 0) == right
                  if good { toss += 1 } else { failed += 1 }
                } else if name == "grab29" {
                  let right =
                    (3.2...6.8).contains(row.t) || (19.5...20.4).contains(row.t)
                    || (24.2...25.0).contains(row.t)
                  if (v.x > 0) == right { toss += 1 } else { failed += 1 }
                } else if name == "throw" && row.t < 11.1 && v.x < 0 {
                  toss += 1
                } else {
                  failed += 1
                }
              }
              pose = nil
            default: break
            }
          }
        }
        counts.append(n)
        travel.append(s)
        flings.append(toss)
      }
      if name == "grab31" {
        print(
          "vertical hits", hits, "other vertical times in tenths", extra, "median",
          flings.sorted()[15])
        continue
      }
      print(
        name, "median flicks", counts.sorted()[15], "wrong flicks total", wrong, "slow median",
        travel.sorted()[15], "wrong travel total", slowWrong, "throws median", flings.sorted()[15],
        "other tosses", failed)
    }
  }
}
