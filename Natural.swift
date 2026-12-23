import Foundation

// Whole-hand vocabulary. All distances are relative to knuckle span.
// No timecodes or prompt labels enter this recognizer.
struct Natural {
  let canvas: Bool
  init(canvas: Bool = false) { self.canvas = canvas }
  private(set) var active: Pose?
  private var stamp = 0.0, spreadAt = -100.0, gatherAt = -100.0
  private var wide = 0
  private var candidate: Pose?
  private var origin = CGPoint.zero, output = CGPoint.zero
  private var scale = 0.0, start = 0.0, lastSeen = 0.0
  private var samples = [CGPoint]()
  private var moving = false
  private var recent = [(Double, CGPoint)]()
  mutating func reset() -> [Action] {
    let end = active != nil
    self = Natural(canvas: canvas)
    return end ? [.end] : []
  }
  mutating func read(_ p: [CGPoint?], time t: Double, gain: Double = 1) -> [Action] {
    if stamp > 0 && (t <= stamp || t - stamp > 0.20) { return reset() }
    let dt = t - stamp
    stamp = t
    guard p.count == 21 else { return reset() }
    guard let w = p[0], let m = p[9] else { return reset() }
    func length(_ a: Int, _ b: Int) -> Double? {
      guard let x = p[a], let y = p[b] else { return nil }
      return (x - y).length
    }
    let span = max((m - w).length * 0.84, length(5, 17) ?? 0)
    guard span >= 32 else { return reset() }
    func ratio(_ a: Int, _ b: Int) -> Double { (length(a, b) ?? 99 * span) / span }
    let gap = ratio(4, 8)
    let reach = ratio(0, 8)
    let middle = ratio(0, 12)
    let width = ratio(8, 20)
    var center = (m + w) * 0.5
    let fan =
      ((gap > 1.28 && gap < 3) || (p[4] == nil && width > 1.25)) && width > 0.88 && width < 2.8
      && reach > 1.7 && reach < 3.2
    let gather =
      gap < 0.38 && width < 0.76 && reach > 1.04 && reach < 1.86 && middle > 0.90 && middle < 1.85
    let grip = reach < 1.16 && middle < 1.05 && gap > 0.24 && gap < 1.5
    let flat =
      reach > 1.76 && reach < 2.55 && middle > 1.8 && middle < 2.65 && width < 0.83 && gap < 1.25
      && gap > 0.32 && ratio(8, 5) < 1.4
    let kind: Pose? = grip ? .fist : flat ? .two : nil
    if kind == .two, let a = p[8], let b = p[12] {
      center.y = (a.y + b.y) * 0.35 + center.y * 0.30
    }
    let prior = lastSeen
    lastSeen = t
    if let active {
      if fan || gather || kind != active {
        return reset()
      }
    }
    if active == nil {
      if fan {
        wide += 1
        if wide >= 2 { spreadAt = t }
      } else {
        wide = 0
      }
      if gather { gatherAt = t }
      guard let kind else {
        candidate = nil
        return []
      }
      if kind == .two && t - gatherAt < 0.18 {
        candidate = nil
        return []
      }
      if candidate != kind || t - prior > 0.09 {
        candidate = kind
        start = t
        recent = [(t, center)]
        origin = center
        scale = span
        samples = [center]
        return []
      }
      guard t - start >= (kind == .two ? 0.09 : 0.025) else { return [] }
      if kind == .fist && start - spreadAt > 0.65 {
        candidate = nil
        return []
      }
    }
    guard let kind else { return reset() }
    return translate(kind, center, span, t, dt, gain)
  }
  private mutating func translate(
    _ kind: Pose, _ center: CGPoint, _ span: Double, _ t: Double, _ dt: Double, _ gain: Double
  ) -> [Action] {
    if kind == .fist && active == nil && start - spreadAt > 0.65 { return reset() }
    // Hand approaching the lens can move the measured center without a pan.
    if canvas && kind == .fist && active == nil && !(0.89...1.11).contains(span / scale) {
      return reset()
    }
    guard (0.65...1.5).contains(span / scale),
      (center - (samples.last ?? origin)).length < scale * 0.92
    else { return reset() }
    samples.append(center)
    if samples.count > 3 { samples.removeFirst() }
    let point =
      samples.count == 3 && (center - (samples.first ?? center)).length < scale * 0.23
      ? CGPoint(x: samples.map { $0.x }.sorted()[1], y: samples.map { $0.y }.sorted()[1]) : center
    var shift = (point - origin) * (gain * 460 / scale)
    if kind == .two {
      // Reject diagonal retraction while the fingers are flattening.
      if active == nil && abs(shift.x) > abs(shift.y) * 0.72 { return [] }
      shift.x = 0
    }
    recent.append((t, point))
    recent.removeAll { t - $0.0 > 0.17 }
    let speed = (point - (recent.first?.1 ?? point)).length / scale
    if !moving && speed < 0.095 {
      // Follow drift internally while keeping output fixed.
      if speed < 0.052 && recent.count >= 3 {
        origin = origin + (shift - output) * (min(1, dt * 6) * scale / (460 * gain))
      }
      return []
    }
    if moving && speed < 0.048 && (shift - output).length < gain * 36 {
      moving = false
      return []
    }
    var actions = [Action]()
    if active == nil {
      guard shift.length > (kind == .two ? 55 : 45) * gain else { return [] }

      active = kind
      actions.append(.begin(kind))
    }
    let delta = shift - output
    if delta.length > (moving ? 10 : 25) * gain {
      let alpha = 1 - exp(-dt / (delta.length > 55 ? 0.029 : 0.080))
      output = output + delta * alpha
      actions.append(.move(output))
      moving = true
    } else {
      moving = false
    }
    return actions
  }
}
