import AppKit

// Real AppKit window, recorded coordinates only. Never uses AX or posts input.
@main struct WindowReplay {
  struct Row: Decodable {
    let t: Double
    let hands: [[[Double]]]
  }
  static func main() throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let screen = NSScreen.screens.max { $0.frame.width < $1.frame.width }!
    let frame = screen.visibleFrame
    let size = CGSize(width: 236, height: 52)
    let panel = NSPanel(
      contentRect: CGRect(origin: frame.origin, size: size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.backgroundColor = .windowBackgroundColor
    panel.isReleasedWhenClosed = false
    let label = NSTextField(labelWithString: "AirGrip  •  Saved motion replay")
    label.frame = CGRect(x: 12, y: 14, width: 212, height: 24)
    label.alignment = .center
    panel.contentView?.addSubview(label)
    let start = CGPoint(
      x: ((frame.width - size.width) / 2).rounded(), y: ((frame.height - size.height) / 2).rounded()
    )
    func place(_ p: CGPoint) -> CGPoint {
      panel.setFrameOrigin(
        CGPoint(x: frame.minX + p.x.rounded(), y: frame.maxY - p.y.rounded() - size.height))
      return CGPoint(x: panel.frame.minX - frame.minX, y: frame.maxY - panel.frame.maxY)
    }
    print(screen.localizedName, frame)
    let input = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
    var engine = Express()
    var detector = ThrowMotion()
    var running = false
    var last = CGPoint.zero
    var points = [CGPoint]()
    var seen = Set<String>()
    for line in input.split(separator: 10) {
      let r = try JSONDecoder().decode(Row.self, from: Data(line))
      let h: [Joints] = r.hands.map { $0.map { $0[2] >= 0.32 ? CGPoint(x: $0[0], y: $0[1]) : nil } }
      for event in engine.read(h, time: r.t, windowThrows: true) {
        switch event {
        case .begin(.fist):
          detector = ThrowMotion()
          running = true
          last = .zero
          points = []
        case .move(let q) where running:
          if !engine.wristMoved && !engine.backupMoved { detector.add(q - last, at: r.t) }
          var step = DisplayStep()
          let first = step.start(q - last)
          points += [last + first, last + first + step.finish()]
          last = q
        case .end where running:
          running = false
          guard engine.canFling,
            let v = engine.measuredThrow
              ?? detector.windowVelocity(at: r.t, releaseTravel: engine.releaseTravel)
          else { continue }
          let axis = abs(v.x) > abs(v.y) ? (v.x > 0 ? "right" : "left") : (v.y > 0 ? "down" : "up")
          if CommandLine.arguments.contains("--vertical") {
            guard abs(v.y) > abs(v.x) else { continue }
          } else if !seen.insert(axis).inserted {
            continue
          }
          var actual = place(start)
          panel.orderFrontRegardless()
          for p in points {
            actual = place(start + p)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: DisplayStep.interval))
          }
          let from = actual
          let edge = ThrowMotion.edge(
            from, size: size, bounds: CGRect(origin: .zero, size: frame.size), velocity: v)
          let travel = edge - from
          let duration = min(0.55, 0.20 + travel.length / 5700)
          let t = ProcessInfo.processInfo.systemUptime
          var reverse = 0
          while true {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: DisplayStep.interval))
            let u = min(1, (ProcessInfo.processInfo.systemUptime - t) / duration)
            let next = place(from + travel * (1 - pow(1 - u, 3)))
            if (next.x - actual.x) * travel.x + (next.y - actual.y) * travel.y < 0 { reverse += 1 }
            actual = next
            if u >= 1 { break }
          }
          print(
            axis, r.t, "steps", points.count, "from", from, "target", edge, "actual", actual,
            "error", (actual - edge).length, "glide reversals", reverse)
          panel.orderOut(nil)
        default: break
        }
      }
    }
    panel.close()
  }
}
