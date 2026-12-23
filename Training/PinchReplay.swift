import Foundation

@main struct PinchReplay {
  struct Sample: Decodable {
    let t: Double
    let hands: [[[Double]]]
  }
  static func main() throws {
    let rows = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])).split(
      separator: 10
    )
    .map { try JSONDecoder().decode(Sample.self, from: Data($0)) }
    // Preserve real timestamps while skipping callbacks. A slow capture
    // stream differs from images delivered on time without landmarks.
    let stride =
      CommandLine.arguments.contains("--5fps")
      ? 6
      : CommandLine.arguments.contains("--10fps")
        ? 3
        : CommandLine.arguments.contains("--15fps") ? 2 : 1
    // Sweep a single outage through the gesture sequence independently
    // of the recurring one-per-second stress test.
    let single = CommandLine.arguments.contains("--single")
    // Scan the entire duration of non-zoom clips for accidental commands.
    let control = CommandLine.arguments.contains("--control")
    let trace = CommandLine.arguments.contains("--trace")
    // Repeat all dropout positions with independent landmark perturbations.
    let batches = CommandLine.arguments.contains("--stress") ? 6 : 1
    for canvas in [false, true] {
      // IMG_0032. Count intended changes in direction once, even when a
      // canvas gesture is split into several proportional display updates.
      let closing = CommandLine.arguments.contains("--close")
      let fan = closing || CommandLine.arguments.contains("--fan")
      let region = fan ? 0.0...(closing ? 23.5 : 13.4) : 21.0...26.5
      let targets: [(Double, Double, Int)] = closing
        ? [1.6,3.8,5.25,6.7,8.1,9.6,11.1,12.5,13.9,15.3,16.95,18.85,20.5,21.8].map { ($0 - 0.20, $0 + 0.50, -1) }
        : fan
        ? [0.94, 2.12, 3.39, 4.60, 6.34, 8.29, 10.01, 11.57].map { ($0 - 0.10, $0 + 0.48, 1) }
        : [
        (21.8, 22.58, 1), (22.6, 23.42, -1), (23.85, 24.6, 1), (24.65, 25.4, -1), (25.65, 26.5, 1),
      ]
      let widths = ["--three", "--four", "--five", "--six", "--seven", "--eight"]
      let gapFrames = widths.firstIndex { CommandLine.arguments.contains($0) }.map { $0 + 3 } ?? 2
      let bursts = CommandLine.arguments.contains("--bursts")
      let dropout = bursts || gapFrames > 2 || CommandLine.arguments.contains("--dropout")
      let drift = CommandLine.arguments.contains("--drift")
      let runs =
        single
        ? 180
        : batches
          * (drift || dropout || stride > 1
            ? 30 : (CommandLine.arguments.contains("--noise") ? 24 : 0))
      var hits = Array(repeating: 0, count: targets.count)
      var reversedRuns = Set<Int>()
      var wrong = 0
      var conflicts = 0
      for run in 0...runs {
        // Independent, reproducible outages with changing cadence and length.
        // Keep mask generation separate from landmark noise.
        var lost = Set<Int>()
        if bursts {
          var maskSeed = UInt64(run + 7001)
          func draw(_ count: Int) -> Int {
            maskSeed = maskSeed &* 6_364_136_223_846_793_005 &+ 1
            return Int(maskSeed >> 32) % count
          }
          var first = (fan ? 0 : 600) + draw(30)
          while first <= (closing ? 705 : fan ? 405 : 810) {
            lost.formUnion(first..<(first + 5 + draw(4)))
            first += 21 + draw(20)
          }
        }
        var seed = UInt64(run + (bursts ? 1000 : 0))
        func noise() -> Double {
          seed = seed &* 6_364_136_223_846_793_005 &+ 1
          return Double(seed >> 32) / 4_294_967_296
        }
        var seen = Set<Int>()
        var model = Express(canvas: canvas)
        let smooth = CommandLine.arguments.contains("--smooth")
        model.continuousFan = canvas && smooth
        var router = SwipeRouter()
        var events = [String]()
        for (index, row) in rows.enumerated() {
          if stride > 1 && (index + run) % stride != 0 { continue }
          if !control && !fan && run > 0 && !(20...27).contains(row.t) { continue }
          var hands: [Joints] = row.hands.map {
            $0.map { $0[2] < 0.32 ? nil : CGPoint(x: $0[0], y: $0[1]) }
          }
          if run > 0 {
            for i in hands.indices {
              hands[i] = hands[i].map { p in
                p.map { $0 + CGPoint(x: noise() * 4 - 2, y: noise() * 4 - 2) }
              }
              if noise() < 0.03 { hands[i][noise() < 0.5 ? 4 : 8] = nil }
            }
          }
          // A full camera dropout differs from a missing fingertip. Rotate
          // the start of each loss across the entire second.
          let frame = Int((row.t * 30).rounded())
          let masked =
            bursts
            ? lost.contains(frame)
            : single
              ? (0..<gapFrames).contains(frame - (fan ? 0 : 615) - (run - 1))
              : (frame + run) % 30 < gapFrames
          if dropout && run > 0 && masked {
            hands = []
          }
          // Move the whole recorded hand, preserving finger geometry.
          if drift && run > 0 {
            let angle = Double(run) * 2 * Double.pi / 30
            let phase = row.t * 3.2 + angle
            hands = hands.map { hand in
              guard let w = hand[0], let m = hand[9] else { return hand }
              let offset =
                CGPoint(x: cos(angle), y: sin(angle)) * ((m - w).length * 0.09 * sin(phase))
              return hand.map { $0.map { $0 + offset } }
            }
          }
          let armed = model.zoomReady
          let dragging = model.active == .fist
          var output = model.read(hands, time: row.t, windowThrows: !canvas)
          if canvas && (smooth || CommandLine.arguments.contains("--steps")) {
            output = router.route(output, hands: hands, time: row.t, dragging: dragging || model.active == .fist)
            if model.singleZoomStep == nil || (!smooth && model.singleZoomStep == 0) {
              output.removeAll { if case .zoom = $0 { return true }; return false }
            }
          }
          if control {
            for case .zoom(let direction) in output {
              print("zoom", canvas, run, row.t, direction)
            }
            continue
          }
          let stamp = String(format: "%.2f", row.t)
          if !armed && model.zoomReady { events.append(stamp + "R") }
          for action in output {
            if run > 0 && region.contains(row.t) {
              if case .zoom(let d) = action {
                if let j = targets.firstIndex(where: { row.t >= $0.0 - (smooth ? 0.12 : 0) && row.t <= $0.1 + (smooth ? 0.25 : 0) && d == $0.2 }
                ) {
                  if seen.insert(j).inserted {
                    hits[j] += 1
                    if trace { print("match", canvas, run, j, d) }
                  }
                } else {
                  if trace { print("unexpected", canvas, run, stamp, d) }
                  if fan && (closing ? d > 0 : d < 0) { reversedRuns.insert(run) }
                  wrong += 1
                }
              }
              if case .begin(let p) = action, p != .pinch { conflicts += 1 }
              continue
            }
            switch action {
            case .begin(let p) where p != .pinch: events.append(stamp + String(describing: p))
            case .zoom(let d):
              events.append(stamp + (d > 0 ? "+" : "-") + String(Int(abs(model.zoomPixels))))
            default: break
            }
          }
        }
        if !control && run == 0 {
          print(canvas ? "Canvas" : "Windows", events.joined(separator: " "))
        }
      }
      if !control && runs > 0 {
        print(
          "matches", hits, "of", runs, "unexpected zoom packets", wrong, "other starts", conflicts, "reversed runs", reversedRuns.count)
      }
    }
  }
}
