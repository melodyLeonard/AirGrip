import Foundation

// Checks the zoom dial without a camera and without sending any input:
// made-up hand movements first, then every saved recording, where the dial
// should never start because nobody was making the sign.
struct Row: Decodable {
  let t: Double
  let cue: String?
  let hands: [[[Double]]]?
  let points: [[Double]]?
  var all: [[[Double]]]? { hands ?? points.map { $0.isEmpty ? [] : [$0] } }
}
@main struct DialCheck {
  static var report = ""
  static var failed = 0
  static func say(_ s: String) {
    print(s)
    report += s + "\n"
    try? report.write(
      to: URL.moviesDirectory.appending(path: "AirGrip/dial-result.txt"), atomically: false,
      encoding: .utf8)
  }
  static func expect(_ name: String, _ ok: Bool, _ detail: String) {
    if !ok { failed += 1 }
    say((ok ? "PASS " : "FAIL ") + name + "  " + detail)
  }
  // A plain hand with a 200-pixel palm. gap is thumb to index in palm widths.
  static func hand(y: Double, x: Double = 900, gap: Double = 0.2, fingers: Double = 1) -> Joints {
    func q(_ a: Double, _ b: Double) -> CGPoint { CGPoint(x: x + a * 200, y: y + b * 200) }
    var p = Joints(repeating: nil, count: 21)
    p[0] = q(0, 0)
    let touch = (-0.62, -1.25)
    for k in 1...4 {
      let f = Double(k) / 4
      p[k] = q(touch.0 * f - gap * 0.7 * f, touch.1 * f + gap * 0.2 * f)
    }
    p[5] = q(-0.42, -1.12)
    p[6] = q(-0.62, -1.45)
    p[7] = q(-0.68, -1.38)
    p[8] = q(touch.0 + gap * 0.28, touch.1 - gap * 0.1)
    for (i, base, length) in [(9, -0.12, 1.0), (13, 0.18, 0.9), (17, 0.45, 0.7)] {
      let x0 = base
      let y0 = i == 17 ? -1.0 : -1.19
      p[i] = q(x0, y0)
      for k in 1...3 { p[i + k] = q(x0 + base * 0.1 * Double(k), y0 - length * fingers * Double(k) / 3) }
    }
    return p
  }
  static func play(
    _ seconds: Double, rate: Double = 30, dial: inout Dial, from t0: Double,
    _ make: (Double) -> [Joints]
  ) -> (travel: Double, least: Double, most: Double) {
    var total = 0.0
    var low = 0.0
    var high = 0.0
    for i in 0..<Int(seconds * rate) {
      let s = Double(i) / rate
      total += dial.read(make(s), time: t0 + s, allowed: true)
      low = min(low, total)
      high = max(high, total)
    }
    return (total, low, high)
  }
  static func f(_ x: Double) -> String { String(format: "%.3f", x) }

  static func main() throws {
    say("Zoom dial check")
    var seed = 7.0
    func noise() -> Double {
      seed = (seed * 9301 + 49297).truncatingRemainder(dividingBy: 233280)
      return seed / 233280 - 0.5
    }
    var d = Dial()
    var r = play(0.3, dial: &d, from: 1) { _ in [hand(y: 800)] }
    expect("starts on the sign", d.active, "travel " + f(r.travel))
    r = play(1, dial: &d, from: 1.3) { s in [hand(y: 800 - 200 * s)] }
    expect("raising zooms in", d.active && r.travel > 0.75 && r.travel < 1.3, f(r.travel))
    r = play(1, dial: &d, from: 2.3) { s in [hand(y: 600 + 200 * s)] }
    expect("lowering zooms out", d.active && r.travel < -0.75 && r.travel > -1.3, f(r.travel))
    r = play(2, dial: &d, from: 3.3) { _ in [hand(y: 800 + noise() * 8)] }
    expect("a trembling still hand stays put", r.most - r.least < 0.06, f(r.most - r.least))
    r = play(1, dial: &d, from: 5.3) { s in [hand(y: 800 - 60 * s)] }
    expect("slow movement follows", r.travel > 0.2, f(r.travel))
    r = play(0.3, dial: &d, from: 6.3) { s in [hand(y: 740 - 600 * s)] }
    expect("fast movement goes further", r.travel > 0.95, f(r.travel))
    r = play(0.5, dial: &d, from: 6.6) { s in
      var h = hand(y: 560 - 200 * s)
      for j in [3, 4, 7, 8, 11, 12, 16, 20] { h[j] = nil }
      return [h]
    }
    expect("lost fingertips do not stop it", d.active && r.travel > 0.3, f(r.travel))
    r = play(0.4, dial: &d, from: 7.1) { s in [hand(y: 460 - 80 * s, gap: min(2, 0.2 + 8 * s))] }
    expect("opening stops it", !d.active && abs(r.travel) < 0.05, f(r.travel))
    expect("others wait after stopping", d.holding(7.35), "")

    d = Dial()
    _ = play(0.12, dial: &d, from: 1) { _ in [hand(y: 800)] }
    expect("a brief sign is ignored", !d.active, "")
    d = Dial()
    _ = play(1, dial: &d, from: 1) { _ in [hand(y: 800, gap: 1.4)] }
    expect("an open hand is ignored", !d.active, "")
    d = Dial()
    _ = play(1, dial: &d, from: 1) { _ in [hand(y: 800, fingers: 0.1)] }
    expect("a pinch with folded fingers is ignored", !d.active, "")
    d = Dial()
    _ = play(1, dial: &d, from: 1) { _ in [hand(y: 800), hand(y: 800, x: 1500)] }
    expect("two raised hands are ignored", !d.active, "")
    d = Dial()
    _ = play(0.3, dial: &d, from: 1) { _ in [hand(y: 800)] }
    _ = play(0.3, dial: &d, from: 1.3) { _ in [] }
    expect("a hand that leaves stops it", !d.active, "")
    let spot = DialHUD.place(
      CGPoint(x: 500, y: 500), size: CGSize(width: 58, height: 58),
      avoid: CGPoint(x: 540, y: 450), screens: [CGRect(x: 0, y: 0, width: 1600, height: 1000)])
    expect(
      "the ring keeps off the zoom point",
      !CGRect(origin: spot, size: CGSize(width: 58, height: 58)).contains(CGPoint(x: 540, y: 450)), "")

    say("\nSaved recordings (the dial should never start)")
    let root = URL.moviesDirectory.appending(path: "AirGrip")
    let found = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
    var frames = 0
    var starts = 0
    var armed = 0
    for case let file as URL in found! where file.pathExtension == "jsonl" && !file.path.contains("/Live/") {
      let rows = try Data(contentsOf: file).split(separator: 10).compactMap {
        try? JSONDecoder().decode(Row.self, from: Data($0))
      }
      say("reading \(file.lastPathComponent), \(rows.count) rows")
      var dial = Dial()
      var filter = Steady()
      for row in rows {
        guard let all = row.all else { continue }
        let raw: [Joints] = all.map { h in
          h.map { q in
            q.count >= 2 && q[0] >= 0 && (q.count < 3 || q[2] >= 0.32)
              ? CGPoint(x: q[0], y: q[1]) : nil
          }
        }
        let was = dial.active
        let waiting = dial.arming
        _ = dial.read(filter.read(raw, time: row.t), time: row.t, allowed: true)
        frames += 1
        if dial.active && !was {
          starts += 1
          say("started in \(file.lastPathComponent) \(row.cue ?? "") at \(row.t)")
        }
        if dial.arming && !waiting { armed += 1 }
      }
    }
    expect("no false starts", starts == 0 && frames > 1000, "\(starts) in \(frames) frames, \(armed) brief look-alikes")
    say(failed == 0 ? "ALL PASSED" : "\(failed) FAILED")
    try report.write(to: root.appending(path: "dial-result.txt"), atomically: true, encoding: .utf8)
  }
}
