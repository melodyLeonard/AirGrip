import Foundation

// Stress-test dropout lengths measured on the LG. The live path contains
// window positions only. Secondary-camera observations below are synthetic.
@main struct LiveGapBench {
  static func main() throws {
    let times = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(
      separator: "\n"
    ).compactMap { Double($0.split(separator: " ")[0]) }
    let gaps = zip(times, times.dropFirst()).map { (($1 - $0) * 1000).rounded() / 1000 }.filter {
      $0 >= 0.05 && $0 < 0.23
    }
    func hand(_ x: Double) -> Joints {
      var p = [CGPoint?](repeating: nil, count: 21)
      for k in 0...20 { p[k] = CGPoint(x: x + Double(k), y: -120) }
      p[0] = CGPoint(x: x, y: 0)
      for k in [5, 9, 13, 17] { p[k] = CGPoint(x: x + Double(k - 9) * 6, y: -88) }
      return p
    }
    let frames = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8).split(
      separator: "\n"
    ).compactMap { line -> Double? in
      guard let s = line.split(separator: " ").first(where: { $0.hasPrefix("fps=") }),
        let fps = Double(s.dropFirst(4)), fps > 0
      else { return nil }
      return fps
    }
    var trials = 0
    var drops = 0
    var backwards = 0
    var assisted = 0
    for gap in gaps {
      for fps in frames {
        for sign in [-1.0, 1.0] {
          trials += 1
          var model = Express()
          var last = 0.0
          for j in 0...12 {
            let dx = sign * Double(j) * 24
            let hidden = j >= 4 && Double(j - 3) / fps <= gap
            let a = model.read(
              hidden ? [] : [hand(300 + dx)], time: 1 + Double(j) / fps,
              backup: [hand(830 + dx * 0.9)])
            if model.backupMoved { assisted += 1 }
            if j >= 3 && model.active != .fist {
              drops += 1
              break
            }
            if case .move(let p) = a.last {
              if (p.x - last) * sign < 0 { backwards += 1 }
              last = p.x
            }
          }
        }
      }
    }
    print(
      "LG updates", times.count, "gaps", gaps, "rate samples", frames.count, "simulated trials",
      trials, "drops", drops, "wrong direction", backwards, "assisted moves", assisted)
    precondition(trials > 0 && drops == 0 && backwards == 0 && assisted > 0)
  }
}
