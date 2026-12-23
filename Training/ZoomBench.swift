import Foundation

private struct Sample: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct ZoomBench {
  static func main() throws {
    for path in CommandLine.arguments.dropFirst() {
      let data = try Data(contentsOf: URL(fileURLWithPath: path))
      let rows = try data.split(separator: 10).map {
        try JSONDecoder().decode(Sample.self, from: Data($0))
      }
      let name = URL(fileURLWithPath: path).lastPathComponent
      var counts = [Int]()
      var releases = [Int]()
      var wrong = 0
      for run in 0...12 {
        var seed = UInt64(run)
        func random() -> Double {
          seed = seed &* 6_364_136_223_846_793_005 &+ 1
          return Double(seed >> 32) / 4_294_967_296
        }
        var e = Express(canvas: true)
        var prior = -1.0
        var groups = [String]()
        var steps = 0
        var heldOut = 0
        var heldOutWrong = 0
        var travel = 0.0
        var bad = 0
        var released = 0
        for row in rows {
          var hands: [Joints] = row.hands.map {
            $0.map { p in
              p[2] < 0.32
                ? nil
                : CGPoint(
                  x: p[0] + (run == 0 ? 0 : random() * 4 - 2),
                  y: p[1] + (run == 0 ? 0 : random() * 4 - 2))
            }
          }
          if run > 0 && hands.count == 2 && random() < 0.16 {
            hands[random() < 0.5 ? 0 : 1][random() < 0.5 ? 4 : 8] = nil
          }
          let actions = e.read(run > 0 && random() < 0.03 ? [] : hands, time: row.t)
          if e.didRelease { released += 1 }
          for case .zoom(let n) in actions {
            if row.t - prior > 0.5 { groups.append(String(format: "%.2f", row.t)) }
            steps += 1
            travel += abs(e.zoomPixels)
            if row.t >= (rows.last?.t ?? 0) * 2 / 3 {
              heldOut += 1
              if (name == "zoom" && n < 0) || (name == "out" && n > 0) { heldOutWrong += 1 }
            }
            prior = row.t
            if (name == "zoom" && n < 0) || (name == "out" && n > 0) { bad += 1 }
          }
        }
        if run == 0 {
          print(
            name, "pixels", Int(travel), "lastThird", heldOut, "lastThirdWrong", heldOutWrong,
            "releases", released, "packets", steps, "wrong", bad, "bursts", groups.count,
            groups.joined(separator: " "))
        } else {
          counts.append(steps)
          releases.append(released)
          wrong += bad
        }
      }
      print(
        name, "stress min/median/max", counts.min()!, counts.sorted()[6], counts.max()!, "wrong",
        wrong, "median releases", releases.sorted()[6])
    }
  }
}
