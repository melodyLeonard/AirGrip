import CoreGraphics
import Foundation

extension CGPoint {
  static func + (a: Self, b: Self) -> Self { .init(x: a.x + b.x, y: a.y + b.y) }
  static func - (a: Self, b: Self) -> Self { .init(x: a.x - b.x, y: a.y - b.y) }
  static func * (a: Self, b: Double) -> Self { .init(x: a.x * b, y: a.y * b) }
  var length: Double { hypot(x, y) }
}

enum Profile: String, CaseIterable {
  case windows = "Windows"
  case design = "Figma"
  case blender = "3D · Blender"
  case alt = "3D · Option"
  var grab: String {
    switch self {
    case .windows: return "Move window"
    case .design: return "Pan canvas"
    default: return "Orbit"
    }
  }
  var two: String { self == .blender || self == .alt ? "Pan view" : "Scroll" }
}
enum Pose: String {
  case open = "Open palm"
  case fist = "Fist"
  case pinch = "Pinch"
  case two = "Two fingers"
  case unclear = "Relax hand"
}
struct Hand {
  let palm: CGPoint
  let size: Double
  let pose: Pose
  let gap: Double?
  // Wrist, then four joints per finger from thumb to little finger. Coordinates
  // are mirrored camera pixels, so angles and ratios preserve the aspect ratio.
  init?(_ points: [CGPoint?]) {
    guard points.count == 21, let w = points[0], let l = points[17],
      let m = points[9]
    else { return nil }
    // The thumb can obscure the index knuckle in a closed fist. Estimate only
    // that joint from the outer knuckles, with a folded index tip.
    var points = points
    if points[5] == nil {
      guard let tip = points[8] else { return nil }
      let r = points[13] ?? (m + l) * 0.5
      let axis = m - w
      let spacing = (m - r).length
      let touching = points[4].map { ($0 - tip).length < axis.length * 0.30 } ?? false
      guard axis.length >= 38, (0.12...0.46).contains(spacing / axis.length),
        (0.6...1.7).contains((r - l).length / spacing),
        (m - l).length > 1.65 * spacing, touching || (tip - w).length < axis.length * 1.15
      else { return nil }
      points[5] = m + (m - r) * 0.95 - axis * 0.095
    }
    guard let i = points[5] else { return nil }
    size = max((i - l).length, (w - m).length * 0.84)
    guard size >= 32 else { return nil }
    palm = (w + m) * 0.5
    gap = points[4].flatMap { a in points[8].map { (a - $0).length } }.map {
      $0 / max((i - l).length, (w - m).length * 0.84)
    }
    var extended = [Bool?]()
    for k in [5, 9, 13, 17] {
      guard let base = points[k], let joint = points[k + 1], let tip = points[k + 3] else {
        extended.append(nil)
        continue
      }
      let segment = joint - base
      let end = tip - joint
      let cosine = (segment.x * end.x + segment.y * end.y) / max(1, segment.length * end.length)
      let reach = ((tip - w).length - (joint - w).length) / size
      if reach > 0.115 && cosine > 0.08 {
        extended.append(true)
      } else if reach < 0.045 || cosine < -0.24 {
        extended.append(false)
      } else {
        extended.append(nil)
      }
    }
    let up = extended.filter { $0 == true }.count
    let down = extended.filter { $0 == false }.count
    let tucked = extended.dropFirst().filter { $0 == false }.count
    let compactPinch = (gap ?? 2) < 0.34 && ((points[8] ?? w) - w).length > size * 1.24
    if up >= 3 && extended[0] != false {
      pose = .open
    } else if compactPinch && tucked >= 2 {
      pose = .pinch
    } else if extended[0] == true && extended[1] == true && extended[2] == false
      && extended[3] == false
    {
      pose = .two
    } else if tucked >= 2 && extended[1] == false && gap != nil
      && extended[0] == true
    {
      pose = .pinch
    } else if down >= 3 && up == 0 && extended[0] == false {
      pose = .fist
    } else {
      pose = .unclear
    }
  }
  init(palm: CGPoint, size: Double, pose: Pose, gap: Double? = nil) {
    self.palm = palm
    self.size = size
    self.pose = pose
    self.gap = gap
  }
}
enum Action: Equatable {
  case begin(Pose)
  case move(CGPoint)
  case zoom(Int)
  case end
}

struct GestureEngine {
  private(set) var ready = false
  private(set) var active: Pose?
  private var possible: Pose?
  private var since = 0.0
  private var frames = 0
  private var armedAt = 0.0
  private var last = 0.0
  private var invalidSince: Double?
  private var anchor = CGPoint.zero, filtered = CGPoint.zero, emitted = CGPoint.zero
  private var span = 0.0, baseGap = 0.0, lastZoom = 0.0
  private var trail = [(Double, CGPoint)]()
  private var following = false
  private var lastFull: (Double, Hand, [CGPoint?])?
  private var pendingStep = 0
  private var stepSince = 0.0

  // Only bridge brief blur in a moving grab. Require agreement between the
  // measured wrist and several visible joints. Never extrapolate a missing hand.
  mutating func resolve(_ points: [CGPoint?], time t: Double) -> Hand? {
    if let h = Hand(points) {
      lastFull = h.pose == .fist ? (t, h, points) : nil
      return h
    }
    guard active == .fist, following, let (stamp, h, old) = lastFull,
      t > stamp, t - stamp <= 0.115, points.count == 21,
      let w = points[0], let prior = old[0]
    else { return nil }
    // A partially occluded but visibly opened hand must not keep a fist alive.
    if let tip = points[8], (tip - w).length > 1.45 * h.size { return nil }
    if let middle = points[12], (middle - w).length > 1.45 * h.size { return nil }
    let delta = w - prior
    guard delta.length < h.size * 1.05 else { return nil }
    let shifts = zip(points, old).compactMap { a, b -> CGPoint? in
      guard let a, let b, (a - b - delta).length < h.size * 0.20 else { return nil }
      return a - b
    }
    guard shifts.count >= 5 else { return nil }
    let motion = shifts.reduce(.zero, +) * (1 / Double(shifts.count))
    return Hand(palm: h.palm + motion, size: h.size, pose: .fist)
  }
  private var samples = [CGPoint]()
  mutating func reset() -> [Action] {
    let moving = active != nil
    self = GestureEngine()
    return moving ? [.end] : []
  }
  mutating func read(_ hand: Hand?, time t: Double, gain: Double = 1) -> [Action] {
    let dt = t - last
    if last > 0 && (dt > 0.22 || dt <= 0) { return reset() }
    last = t
    guard let h = hand else { return reset() }
    if let active {
      if h.pose == .open { return reset() }
      guard (0.68...1.48).contains(h.size / span), (h.palm - filtered).length < 1.65 * span else {
        return reset()
      }
      // Keep a pinch through a curled index tip, but only momentarily if
      // the silhouette turns into a completely closed fist.
      let closing = active == .pinch && (h.gap ?? 2) < 0.35 && h.pose == .unclear
      if h.pose != active && !closing {
        pendingStep = 0
        if invalidSince == nil { invalidSince = t }
        let limit = active == .pinch && (h.pose == .two || h.pose == .unclear) ? 0.36 : 0.11
        if t - invalidSince! >= limit { return reset() }
        return []
      }
      invalidSince = nil
      if active == .pinch {
        filtered = h.palm
        guard let g = h.gap else { return reset() }
        samples.append(CGPoint(x: g, y: 0))
        if samples.count > 3 { samples.removeFirst() }
        guard samples.count == 3 else { return [] }
        let now = samples.map { $0.x }.sorted()[1]
        if baseGap < 0 {
          baseGap = now
          return []
        }
        let delta = now - baseGap
        guard abs(delta) >= 0.145 else {
          pendingStep = 0
          return []
        }
        let step = delta > 0 ? 1 : -1
        if step != pendingStep {
          pendingStep = step
          stepSince = t
          return []
        }
        guard t - stepSince >= 0.074, t - lastZoom >= 0.105 else { return [] }
        pendingStep = 0
        baseGap = now
        lastZoom = t
        return [.zoom(step)]
      }
      samples.append(h.palm)
      if samples.count > 3 { samples.removeFirst() }
      let p = CGPoint(
        x: samples.map { $0.x }.sorted()[samples.count / 2],
        y: samples.map { $0.y }.sorted()[samples.count / 2])
      let speed = (p - filtered).length / span
      let alpha = 1 - exp(-dt / (speed > 0.10 ? 0.026 : 0.095))
      filtered = filtered + (p - filtered) * alpha
      let offset = (filtered - anchor) * (gain * 460 / span)
      let d = offset - emitted
      // Require coherent travel to leave rest. Once moving, follow small
      // corrections until the hand settles. Bleed off slow resting drift.
      trail.append((t, filtered))
      trail.removeAll { t - $0.0 > 0.18 }
      let recent = (filtered - (trail.first?.1 ?? filtered)).length / span
      if !following {
        if recent < 0.025 && d.length > gain * 17 && trail.count >= 3 {
          anchor = anchor + d * (min(1, dt * 6) * span / (gain * 460))
          return []
        }
        guard recent > 0.062 || d.length > 42 * gain else { return [] }
        following = true
      } else if recent < 0.023 && d.length < 17 * gain && trail.count >= 3 {
        following = false
        return []
      }
      let radius = active == .two ? 9.0 : 7.0
      guard d.length > radius else { return [] }
      let follow = min(1.0, 1 - exp(-dt / (speed > 0.10 ? 0.012 : 0.047)))
      emitted = emitted + d * ((1 - radius / d.length) * follow)
      return [.move(emitted)]
    }
    if ready && t - armedAt > 3 { return reset() }
    if h.pose != possible {
      possible = h.pose
      since = t
      frames = 0
    }
    frames += 1
    guard frames >= 3, t - since >= (h.pose == .two ? 0.22 : 0.115) else { return [] }
    if h.pose == .open {
      ready = true
      armedAt = t
      return []
    }
    guard ready, h.pose != .unclear else { return [] }
    if h.pose == .pinch && h.gap == nil { return [] }
    active = h.pose
    ready = false
    span = h.size
    anchor = h.palm
    filtered = h.palm
    emitted = .zero
    baseGap = -1
    samples = []
    return [.begin(h.pose)]
  }
}

// Input is the recognizer's cumulative displacement from the start of a grab.
// Transform differences, never the total position, so changing speed can't undo travel.
struct CanvasPan {
  private var anchor = CGPoint.zero
  private var last: Double?
  private var remainder = CGPoint.zero
  private var previousPan = CGPoint.zero
  private var lastStep = CGPoint.zero
  private var response = 0.0
  var boost: Double = 4.6
  mutating func delta(_ offset: CGPoint, time: Double) -> CGPoint {
    let d = offset - anchor
    let distance = d.length
    defer { last = time }
    guard distance >= 9 else { return .zero }
    // The recognizer's first output includes the travel needed to arm the grab.
    let elapsed = last.map { min(0.18, max(1 / 60, time - $0)) } ?? 0.065
    anchor = offset
    let speed = distance / elapsed
    let v = min(1, max(0, (speed - 440) / 1270))
    let amount = min(1, max(0, (distance - 19) / 52))
    let raw = min(v, amount)
    let aligned = d.x * lastStep.x + d.y * lastStep.y > 0.84 * distance * lastStep.length
    // Avoid large gain changes from a single noisy speed sample. Never
    // carry velocity through an axis change, a stop, or a small correction.
    let smooth = aligned && elapsed < 0.085 && distance > 30
    let f = smooth ? min(amount, raw * 0.66 + response * 0.34) : raw
    lastStep = d
    response = f
    // Accelerate only confirmed follow-through. Never coast after release.
    let peak = last == nil ? min(boost, 3.0) : boost * 1.43
    let gain = 0.34 + (peak - 0.34) * f * f * (3 - 2 * f)
    var result = d * min(gain, (last == nil ? 400 : 535) / distance)
    // Suppress small perpendicular wobbles on an otherwise straight fast sweep.
    if abs(d.x) < abs(d.y) * 0.13 { result.x = 0 }
    if abs(d.y) < abs(d.x) * 0.13 { result.y = 0 }
    if abs(offset.x) > 250 && abs(offset.y) < abs(offset.x) * 0.25 && abs(d.x) > 30 {
      let ratio = abs(d.y / d.x)
      result.y *= min(1, max(0, (ratio - 0.19) / 0.30))
    }
    // Blend speed only while the user is actively moving along the
    // same path. Never replay the previous vector on a turn or stop.
    let measured = result.length
    if smooth && measured > 42 && previousPan.length > 42 {
      let ratio = min(1.45, max(0.55, previousPan.length / measured))
      result = result * (0.66 + 0.34 * ratio)
    }
    previousPan = result
    result = result + remainder
    let whole = CGPoint(x: result.x.rounded(), y: result.y.rounded())
    remainder = result - whole
    return whole
  }
}

// A browser stroke behaves like lifting a finger from a trackpad on the way back.
// Keep direction across brief tracker resets. Update the raw origin on every frame.
struct PageStroke {
  private var direction = 0.0
  private var lastMotion: Double?
  private var origin = 0.0
  static let pause = 0.60
  private var lastAmount = 0.0
  private var acceptedSteps = 0
  private var started = true
  private var acceptedAt: Double?
  mutating func begin() {
    origin = 0
    started = true
    acceptedAt = nil
    lastAmount = 0
    acceptedSteps = 0
  }
  mutating func delta(_ offset: Double, time: Double, scale: Double = 1) -> Double {
    let dy = offset - origin
    guard abs(dy) >= 6 else { return 0 }
    if let lastMotion,
      time <= lastMotion || time - lastMotion >= (started || acceptedSteps >= 4 ? 1.10 : Self.pause)
    {
      if time > lastMotion && dy * direction < 0 && abs(dy) < 25 { return 0 }
      direction = 0
    }
    origin = offset
    started = false
    lastMotion = time
    let sign = dy > 0 ? 1.0 : -1.0
    if direction == 0 { direction = sign }
    guard direction == sign else {
      lastAmount = 0
      return 0
    }
    let dt = acceptedAt.map { min(0.18, max(0.02, time - $0)) } ?? 0.08
    acceptedAt = time
    acceptedSteps += 1
    // Keep slow finger strokes precise and accelerate confident swipes.
    let distance = abs(dy)
    let speed = distance / dt
    let ramp = min(1, max(0, (speed - 180) / 750))
    let gain = (dy > 0 ? 3.25 : 3.0) + 1.65 * ramp
    let target = min(280, (min(distance, 52) * gain + max(0, distance - 52) * 0.95) * scale)
    let aligned = lastAmount * sign > 0 && dt < 0.10
    let filtered = aligned ? target * 0.60 + min(target * 1.35, abs(lastAmount)) * 0.40 : target
    lastAmount = sign * filtered.rounded()
    return lastAmount
  }
}

// Render a camera displacement across two display updates. A new sample
// supersedes the pending update, and ending a gesture drops it entirely.
struct DisplayStep {
  private(set) var remaining = CGPoint.zero
  static let interval = 0.015
  mutating func start(_ delta: CGPoint, page: Bool = false) -> CGPoint {
    let total = delta + remaining
    let part = total.length < 12 ? total : total * (page ? 0.50 : 0.52)
    let first = CGPoint(x: part.x.rounded(), y: part.y.rounded())
    remaining = total - first
    return first
  }
  mutating func finish() -> CGPoint {
    defer { remaining = .zero }
    return remaining
  }
}

// Estimate throw velocity from recent consistent travel, excluding the first
// displacement because it contains the entire recognition threshold.
struct ThrowMotion {
  private var steps: [(Double, CGPoint)] = []
  private var previous: Double?
  private var began: Double?
  private var recentThrow: (Double, CGPoint)?
  mutating func add(_ d: CGPoint, at t: Double) {
    if let (_, v) = recentThrow, d.x * v.x + d.y * v.y <= 0 { recentThrow = nil }
    if began == nil { began = t }
    defer { previous = t }
    guard let last = previous, t > last, t - last < 0.085 else {
      steps = []
      return
    }
    if let p = steps.last?.1, p.x * d.x + p.y * d.y <= 0 { steps = [] }
    steps.append((last, d))
    steps.removeAll { t - $0.0 > 0.125 }
    // A finger opening often slows the final two samples of a hard throw.
    // Require sustained, consistent travel and a later visible release.
    if steps.count >= 3, let first = steps.first, t - first.0 >= 0.068 {
      let travel = steps.reduce(CGPoint.zero) { $0 + $1.1 }
      let path = steps.reduce(0.0) { $0 + $1.1.length }
      if travel.length > 155, travel.length > 0.92 * path, travel.length / (t - first.0) > 1650,
        d.length > 38
      {
        recentThrow = (t, travel * (1 / (t - first.0)))
      }
    }
  }
  func windowVelocity(at t: Double, releaseTravel: CGPoint?) -> CGPoint? {
    if let v = velocity(at: t, scroll: false, releaseTravel: releaseTravel, window: true) {
      return v
    }
    guard let (stamp, v) = recentThrow, let began, t - began >= 0.128, t >= stamp, t - stamp < 0.18,
      let last = previous, t >= last
    else { return nil }
    // A visible opening can arrive three camera frames after the last
    // fast sample. Require sustained speed when no slowdown was seen.
    if last == stamp || t - last >= 0.095 {
      guard t - last <= 0.135, v.length > 1900, (steps.last?.1.length ?? 0) > 38 else { return nil }
      if let d = releaseTravel, d.x * v.x + d.y * v.y <= 0 { return nil }
    }
    return v
  }
  func velocity(at t: Double, scroll: Bool, releaseTravel: CGPoint? = nil, window: Bool = false)
    -> CGPoint?
  {
    if !scroll, let d = releaseTravel, let last = previous, let began, t - began >= 0.128,
      t - last > 0.04, t - last < (window ? 0.30 : 0.25), steps.count >= 2, let first = steps.first
    {
      let prior = steps.reduce(CGPoint.zero) { $0 + $1.1 }
      let combined = prior + d
      let dt = t - first.0
      // Beyond a quarter second require a pronounced follow-through,
      // corroborated by both wrist and knuckles at the release frame.
      if t - last >= 0.25
        && (prior.length < 220 || d.length < 450
          || prior.x * d.x + prior.y * d.y < 0.90 * prior.length * d.length)
      {
        return nil
      }
      if prior.length > 100, prior.x * d.x + prior.y * d.y > prior.length * d.length * 0.75,
        combined.length / dt > 1550, d.length / (t - last) > 1150
      {
        return combined * (1 / dt)
      }
    }
    guard let began, scroll || t - began >= 0.128, let last = previous, t >= last, t - last < 0.078,
      steps.count >= 2,
      let first = steps.first, last - first.0 >= 0.038
    else { return nil }
    let sum = steps.reduce(CGPoint.zero) { $0 + $1.1 }
    let travel = steps.reduce(0.0) { $0 + $1.1.length }
    let speed = sum.length / (last - first.0)
    guard sum.length > (scroll ? 53 : 115), sum.length > 0.91 * travel,
      speed > (scroll ? 780 : 1550), (steps.last?.1.length ?? 0) > (scroll ? 12 : 32)
    else { return nil }
    return sum * (1 / (last - first.0))
  }
  static func edge(_ origin: CGPoint, size: CGSize, bounds: CGRect, velocity v: CGPoint) -> CGPoint
  {
    let right = max(bounds.minX, bounds.maxX - size.width)
    let bottom = max(bounds.minY, bounds.maxY - size.height)
    var q = CGPoint(
      x: min(right, max(bounds.minX, origin.x)), y: min(bottom, max(bounds.minY, origin.y)))
    if abs(v.x) >= abs(v.y) * 0.55 { q.x = v.x > 0 ? right : bounds.minX }
    if abs(v.y) >= abs(v.x) * 0.55 { q.y = v.y > 0 ? bottom : bounds.minY }
    return q
  }
  static func coast(_ v: CGPoint, scroll: Bool, factor: Double) -> CGPoint {
    let distance = scroll ? min(1750, (v.length - 650) * 0.57) : min(2400, (v.length - 1250) * 0.9)
    return v * (max(0, distance) * factor / max(1, v.length))
  }
}
