import Foundation

typealias Joints = [CGPoint?]

// Dimensionless distances are fractions of palm span. Times are in seconds.
struct MotionProfile: Codable, Equatable {
  var pinch = 0.40
  var stride = 0.29
  var knuckle = 0.20
  var speed = 0.095
  var lateral = 0.25
  var cooldown = 0.33
  var extensionMin = 1.55
  var middleMax = 1.28
  var bend = 0.15
  var wrist = 0.14
  var stroke = 0.22
  var fingerGap = 0.28
  var separation = 1.55
  var reversal = 1.06
  var zoomStep = 0.66
  // The bundled values passed the clean replay and perturbation checks.
  static let tuned = MotionProfile(
    lateral: 0.2483, cooldown: 0.3353, extensionMin: 1.5511, middleMax: 1.2594, bend: 0.1424,
    wrist: 0.1339, stroke: 0.2229, fingerGap: 0.2897, separation: 1.5427, reversal: 1.0613,
    zoomStep: 0.6537)
}
// One stationary pose must precede a deliberate change of finger spacing.
// No zoom is emitted by the hold itself, or on release from an active drag.
private struct HoldZoom {
  private var from = 0
  private var repeatUntil = -1.0
  var direction: Int { from }
  var holdingContact: Bool { from == 1 }
  var repeating: Bool { last < repeatUntil || (ready && repeatUntil > 0) }
  private var origin = CGPoint.zero
  private var unit = 0.0
  private var since = 0.0
  private var last = 0.0
  private var lastClear = -1.0
  private var obscured = 0.0
  private var endpointLast: Double?
  private var partial = 0.0
  private(set) var pixels = 0.0
  // Count brief detector gaps against the visibility budget. Keep the
  // last real timestamp so a succession of empty frames cannot extend it.
  mutating func missing(at t: Double) {
    // Suspend the hold after four losses. Keep its evidence for up to
    // eight missing samples at 30 Hz. Never emit while suspended.
    if from == 0 || t - last > 0.275 {
      self = HoldZoom()
      return
    }
    if t - last > 0.140 && ready {
      suspended = true
      ready = false
    }
    if !ready { obscured += min(1.0 / 30.0, max(0, t - last)) }
    if ready && leftPose != nil {
      if endpoint != nil { verifiedEndpoint = true }
      interruptedEndpoint = true
    }
    endpoint = nil
    endpointLast = nil
  }
  private var suspended = false
  private var matchedReturn = false
  private var recoveredSeries = false
  private var leftPose: Double?
  private var endpoint: Double?
  private var interruptedEndpoint = false
  private var verifiedEndpoint = false
  private var recoveredEndpoint = false
  private(set) var ready = false
  mutating func read(
    wrist: CGPoint, span: Double, shape: Int, time t: Double, gap: Double?, visible: Bool,
    fingerOnly: Bool, canvasRepeat: Bool = false
  ) -> Int? {
    pixels = 0
    // Four missing frames can interrupt a deliberate stationary hold.
    // Keep a stationary hold on a visible match in the same pose. Never
    // infer an opening or closing during the gap.
    let samePose =
      visible && shape != 0 && shape == from && leftPose == nil
      && (wrist - origin).length < 0.20 * unit
      && (0.84...1.19).contains(span / max(1, unit))
    // Keep a visible transition through a short interruption only after
    // it has started. A first change seen across the gap stays ambiguous.
    let inProgress =
      ready && visible && shape == -from && interruptedEndpoint
      && (leftPose.map { t - $0 < 0.65 } ?? false)
      && (wrist - origin).length < 0.21 * unit && (0.82...1.22).contains(span / max(1, unit))
    // Both ends of the transition must have been observed before loss.
    // Recheck the endpoint on fresh frames before sending any zoom.
    let resumeEndpoint =
      suspended && verifiedEndpoint && interruptedEndpoint && visible
      && shape == -from && t - last <= 0.31 && (leftPose.map { t - $0 < 0.54 } ?? false)
      && (wrist - origin).length < 0.22 * unit && (0.84...1.19).contains(span / max(1, unit))
    // If an armed transition started before the loss, let it finish on
    // fresh samples. A first reversal entirely inside the gap stays invalid.
    let resumedProgress =
      suspended && visible && shape == -from && interruptedEndpoint
      && t - last <= 0.310 && (leftPose.map { t - $0 < 0.48 } ?? false)
      && (wrist - origin).length < 0.20 * unit && (0.84...1.19).contains(span / max(1, unit))
    // A visible intermediate pose near the original wrist can reconnect
    // a suspended pinch. Never send its gap-wide change as a zoom pulse.
    let returnedMidway =
      suspended && shape == 0 && visible && t - last <= 0.310
      && (wrist - origin).length < 0.16 * unit && (0.87...1.15).contains(span / max(1, unit))
    let resumed = returnedMidway || resumedProgress || resumeEndpoint
    if resumed { ready = true }
    if returnedMidway { interruptedEndpoint = true }
    if resumeEndpoint { recoveredEndpoint = true }
    if t - last > 0.145 && inProgress {
      recoveredEndpoint = verifiedEndpoint
    }
    // Longer gaps require a stationary match and a clear pose immediately
    // before the loss. Never infer a transition across the missing frames.
    let sameShape = visible && shape == from && from != 0 && leftPose == nil
    // During a recovered sequence the raised, spread hand can drift
    // farther as it prepares to close. Keep the gathered grip strict.
    let repeatMatch =
      sameShape && recoveredSeries && from < 0 && repeating
      && (wrist - origin).length < 0.30 * unit
      && (0.80...1.24).contains(span / max(1, unit))
    // Only a second long dropout in an established repeat can use
    // this extra wrist tolerance. Require a visible gathered pose.
    let gatheredReturn =
      sameShape && recoveredSeries && from > 0 && repeating && !suspended
      && t - last >= 0.285 && (wrist - origin).length < 0.26 * unit
      && (0.85...1.18).contains(span / max(1, unit))
    let stationary =
      (samePose || repeatMatch || gatheredReturn) && t - last > 0.175 && t - last <= 0.310
      && last - lastClear < 0.040
    if stationary {
      recoveredSeries = true
      if t < repeatUntil { matchedReturn = true }
      if suspended { ready = true }
    }
    suspended = false
    // A recovered repeat can drift slightly as the fingers reverse.
    // Keep the normal drag rejection radius while still arming.
    let repeatRadius = recoveredSeries && repeating ? 0.59 : 0.51
    let armedRadius = from < 0 && !repeating ? 0.33 : repeatRadius
    if (!stationary && !resumed && t - last > (samePose || inProgress ? 0.175 : 0.145))
      || (wrist - origin).length > unit
        * (ready ? armedRadius : (repeating ? 0.38 : 0.21))
      || !(ready ? (0.67...1.49) : (0.75...1.33)).contains(span / max(1, unit))
    {
      self = HoldZoom()
    }
    let elapsed = t - last
    last = t
    if !ready {
      // Do not count uncertain fingertips as evidence for the hold.
      if shape == 0 {
        let partialHold = !visible && !repeating && from != 0
          && (wrist - origin).length < 0.16 * unit && (0.86...1.15).contains(span / max(unit, 1))
        if t - lastClear > (partialHold ? 0.24 : 0.14) {
          self = HoldZoom()
        } else if visible {
          since += elapsed
        } else {
          obscured += elapsed
        }
        return nil
      }
      lastClear = t
      if from != shape {
        matchedReturn = false
        from = shape
        origin = wrist
        unit = span
        since = t
        obscured = 0
      }
      // Only bridge brief missing joints between matching, stationary
      // poses. Never arm on a missing sample or before the deliberate hold.
      // After a completed zoom, allow a matching repeat to bridge one
      // longer dropout. The first deliberate hold still needs 65% visibility.
      let visibilityBudget = matchedReturn && t < repeatUntil ? 0.60 : 0.35
      let tolerance = obscured > 0 && from == 1 ? 1e-9 : 0.0
      ready =
        t - since + tolerance >= (t < repeatUntil ? (canvasRepeat ? 0.32 : 0.45) : 0.70)
        && obscured <= visibilityBudget * (t - since)
      return nil
    }
    if !visible {
      if let stamp = endpointLast, t - stamp > 0.085 { endpoint = nil }
      if t - lastClear > 0.14 { self = HoldZoom() }
      return nil
    }
    lastClear = t
    if shape == from {
      interruptedEndpoint = false
      verifiedEndpoint = false
      recoveredEndpoint = false
      leftPose = nil
      endpoint = nil
      return nil
    }
    if leftPose == nil { leftPose = t }
    if t - (leftPose ?? t) > 0.78 {
      self = HoldZoom()
      return nil
    }
    guard shape == -from else {
      // After arming, follow a gradual opening or closing in small increments.
      // Never undo a pulse for recoil, or use a missing joint as an endpoint.
      if !returnedMidway, let gap, shape == 0, t - (leftPose ?? t) >= 0.034 {
        let progress = min(0.86, max(0, (from > 0 ? gap - 0.38 : 1.04 - gap) / 0.72))
        if (from > 0 || (repeating && t - (leftPose ?? t) >= 0.065 && progress > 0.52))
          && progress >= 0.36 && progress - partial >= 0.12
        {
          pixels = Double(from) * (progress - partial) * 48
          partial = progress
          return from
        }
      }
      endpoint = nil
      return nil
    }
    if let stamp = endpointLast, t - stamp > 0.085 { endpoint = nil }
    endpointLast = t
    if endpoint == nil { endpoint = t }
    // With curled fingers, a quick opening often crosses the intermediate
    // band in one frame. Split it across fresh, measured samples only.
    if !resumed, fingerOnly, let gap, from > 0, gap > 1.34, partial < 0.65 {
      let advance = min(0.34, (gap - 0.48) / 1.55 - partial)
      if advance > 0.10 {
        partial += advance
        pixels = advance * 48
        return from
      }
    }
    // Require a settled close, so beginning a sweep after a raised palm
    // can cancel the hold without zooming the document.
    // Require three fresh intervals after an interrupted close. Two
    // suffice if the closed endpoint was visible before a four-frame gap
    // and the returning hand passed the stricter position checks.
    let closingTime = recoveredEndpoint ? 0.064 : (interruptedEndpoint ? 0.098 : 0.105)
    guard t - (endpoint ?? t) >= (from == 1 ? 0.035 : closingTime) else { return nil }
    let step = from
    // After a dropout, include the verified settling frames in the
    // next hold. The invisible interval itself never earns credit.
    let settledAt = interruptedEndpoint || (recoveredSeries && from < 0) ? (endpoint ?? t) : t
    let remaining = 1 - partial
    let preserve = recoveredSeries
    self = HoldZoom()
    recoveredSeries = preserve
    // A completed pinch can reverse after a settled endpoint. A lateral
    // move, a dropped hand or a long pause still requires the full hold.
    origin = wrist
    unit = span
    since = settledAt
    last = t
    lastClear = t
    from = -step
    repeatUntil = t + 0.65
    pixels = Double(step) * remaining * 48
    return step
  }
}
// Gap is thumb to index distance in palm widths. Each stroke can only
// advance its own high-water mark. Three samples confirm onset, then two confirm each advance.
struct FanTravel {
  private var origin: Double?
  private var previous = 0.0, peak = 0.0, sent = 0.0
  private var last = -1.0
  private var reverse = false
  private var far = 0.0
  private var recent = 0.0, advanced = -1.0, priorMove = 0.0
  mutating func measure(_ gap: Double, direction: Int, time: Double, rearmed: Bool) -> Double {
    guard direction != 0, gap.isFinite, (0...2.85).contains(gap) else {
      priorMove = 0
      previous = 0
      return 0
    }
    let value = gap * Double(direction)
    if origin == nil || rearmed || time <= last {
      self = FanTravel()
      origin = value
      far = value
    }
    if time - last > 0.10 { priorMove = 0; previous = 0 }
    last = time
    if peak == 0 {
      origin = min(origin!, value)
    }
    let moved = value - origin!
    if peak > 0 && far - value > 0.32 && far - recent > 0.20 { reverse = true }
    recent = value
    far = max(far, value)
    if peak > 0 && time - advanced > 0.22 { reverse = true }
    let travel = peak == 0 ? min(moved, previous, priorMove) : min(moved, previous)
    priorMove = previous
    previous = moved
    if !reverse && travel > max(0.36, peak + 0.075) {
      advanced = time
      peak = travel
    }
    let target = (max(0, peak - 0.16) * 36).rounded()
    let delta = min(15, ((target - sent) * 0.48).rounded(.up))
    sent += delta
    return delta * Double(direction)
  }
}

// A full-hand fan is a series of strokes in one direction. The return
// prepares the next stroke. Moving away releases the direction lock.
private struct FanSeries {
  var direction = 0
  var started = false
  var travel = FanTravel()
  var preparing: Bool { armed }
  private var candidate = 0
  private var since = 0.0, last = -2.0, lastPose = -2.0, lastStroke = -2.0
  private var origin = CGPoint.zero
  private var unit = 0.0
  private var armed = false
  private var hits = 0
  private var endpoint = 0
  mutating func sample(_ shape: Int, wrist: CGPoint, span: Double, time t: Double) -> Int? {
    let distance = (wrist - origin).length
    if (!started && direction != 0 && distance > 0.48 * unit)
      || t - last > 0.36 || t <= last || distance > unit * (direction == 0 ? 0.26 : 1.25)
      || !(0.67...1.5).contains(span / max(1, unit)) || (direction != 0 && t - lastStroke > 3.0) {
      self = FanSeries()
    }
    if t - last > 0.09 { endpoint = 0 }
    last = t
    if direction == 0 {
      if shape == 0 {
        if t - lastPose > 0.18 { candidate = 0 }
        return nil
      }
      if shape != candidate {
        candidate = shape
        since = t
        origin = wrist
        unit = span
        hits = 0
      }
      lastPose = t
      hits += 1
      guard hits >= 4, t - since >= (shape > 0 ? 0.13 : 0.40) else { return nil }
      direction = shape
      lastStroke = t
      armed = true
    }
    guard shape != 0 else { endpoint = 0; return 0 }
    let target = armed ? -direction : direction
    guard shape == target else { endpoint = 0; return 0 }
    endpoint += 1
    guard endpoint >= 2 else { return 0 }
    endpoint = 0
    origin = wrist
    unit = span
    armed.toggle()
    if armed { return 0 }
    started = true
    lastStroke = t
    return direction
  }
}
struct Express {
  private var fans = FanSeries()
  // FitSpacing.py measures typical log travel in the two directional clips.
  // Equal changes in ratio should feel alike regardless of camera distance.
  static func spacingPixels(from: Double, to: Double) -> Double {
    guard min(from, to) > 0 else { return 0 }
    let change = log(to / from)
    return change * (change > 0 ? 288 : 333)
  }
  // Preserve measured spacing through the per-event limit. Emit the balance
  // only with fresh confirmation, never through a release or tracking gap.
  private var zoomBalance = 0.0
  private mutating func consumeZoom(_ measured: Double) -> Double {
    if measured * zoomBalance < 0 { zoomBalance = 0 }
    zoomBalance += measured
    let step = max(-64, min(64, zoomBalance))
    zoomBalance -= step
    return step
  }
  private var holdZoom = HoldZoom()
  var holdDirection: Int { holdZoom.direction }
  // nil for other gestures, zero for a still-unsettled proportional sample.
  private(set) var singleZoomStep: Int?
  var zoomReady: Bool { holdZoom.ready }
  var fanReady: Bool { fans.direction != 0 }

  private let profile: MotionProfile
  let canvas: Bool
  var continuousFan = false
  var appFan = false
  init(profile: MotionProfile = .tuned, canvas: Bool = false) {
    self.profile = profile
    self.canvas = canvas
    self.base = Natural(canvas: canvas)
  }
  private var base = Natural()
  private var pending: [Action] = []
  private var pendingAt = 0.0

  // Do not send a button-down for an isolated weak classification. A strong
  // sweep or a clean index stroke still starts on the first qualifying frame.
  private mutating func standard(_ p: Joints, _ t: Double, _ gain: Double) -> [Action] {
    let events = base.read(p, time: t, gain: gain)
    if base.active != nil { holdZoom = HoldZoom() }
    if !pending.isEmpty {
      if base.active == nil {
        pending = []
        return []
      }
      if base.active == .fist && t - pendingAt < 0.092 {
        if case .move(let offset) = events.last {
          pending = [pending[0], .move(offset)]
          if offset.length < 85 * gain { return [] }
        } else {
          return []
        }
      }
      if events.isEmpty && t - pendingAt < 0.044 { return [] }
      let begin = pending
      pending = []
      return events.isEmpty ? begin : [begin[0]] + events
    }
    if case .begin(let pose) = events.first, case .move(let offset) = events.last,
      pose == .two || offset.length < 85 * gain
    {
      pending = events
      pendingAt = t
      return []
    }
    return events
  }
  private var prior = 0.0
  private var pair: (CGPoint, CGPoint, Double)?
  private(set) var zoomPixels = 0.0
  private var stationaryPair: (CGPoint, CGPoint, Double)?
  private var switchUntil = -1.0
  private var reverseAnchor: (CGPoint, CGPoint, Double)?
  private var zoomDirection = 0.0
  private var pairSeen = -1.0
  private var zoomLoss = -10.0
  private var lastFanSign = 0
  private var lastFanTime = -10.0
  private var confirmedPair = -10.0
  private var pairMotionAt = -10.0
  private var idlePartner: (point: CGPoint, start: Double, last: Double)?
  private(set) var zoomEvidence = ""
  private var pairGuard = -1.0
  private var exitPoint: (CGPoint, CGPoint, Double, Double)?
  private var pairTime = -1.0
  private var lastStep = -1.0
  private var lastPalm: CGPoint?
  private(set) var selected: Joints = []
  private(set) var label = ""
  private var motion: Pose?
  private var trail: [(CGPoint, Double, Double, CGPoint)] = []
  private var pos = CGPoint.zero, sent = CGPoint.zero
  private var unit = 0.0
  private var recentWrist: CGPoint?
  private var lateralUntil = -1.0
  private var pointWrist = CGPoint.zero
  private var priorGap: Double?
  private var pointing = 0
  private var fingerAt = 0.0
  private var lastClosed = -1.0
  private var closedFrames = 0
  private var heldSince = 0.0
  private var neutralUntil = -1.0
  private(set) var didRelease = false
  private(set) var canFling = false
  // An explicit release ends the desktop action before any return travel.
  // A fresh pinch or deliberate point can re-arm without leaving the frame.
  private mutating func finish(_ t: Double, _ hand: Joints) -> [Action] {
    let events = reset()
    didRelease = true
    selected = hand
    label = "Released"
    neutralUntil = t + 0.20
    return events
  }
  private func contact(_ p: Joints) -> Double? {
    guard let w = p[0], let m = p[9], let thumb = p[4], let tip = p[8] else { return nil }
    var span = (m - w).length * 0.84
    if let i = p[5], let l = p[17] { span = max(span, (i - l).length) }
    guard span >= 32 else { return nil }
    return (thumb - tip).length / span
  }
  private var lastX: Double?
  private var lastY: Double?
  private var releasedAt = -1.0
  private var previousWrist = CGPoint.zero
  private var possiblePairUntil = -1.0
  var active: Pose? { flatActive ? .fist : motion ?? (pending.isEmpty ? base.active : nil) }
  mutating func reset() -> [Action] {
    let result: [Action] = active == nil ? [] : [.end]
    let stopTime = motion == .fist ? prior : releasedAt
    let possibleUntil = possiblePairUntil
    let guardUntil = pairGuard
    let direction = zoomDirection
    let loss = zoomLoss, priorSign = lastFanSign, priorTime = lastFanTime
    let seen = pairSeen, confirmed = confirmedPair, movedAt = pairMotionAt
    let palmDir = flatDirection
    let palmLast = flatLast
    let palmQuiet = flatQuiet
    let quiet = neutralUntil
    let apps = appFan
    let continuous = continuousFan
    self = Express(profile: profile, canvas: canvas)
    appFan = apps
    continuousFan = continuous
    possiblePairUntil = possibleUntil
    pairGuard = guardUntil
    zoomDirection = direction
    zoomLoss = loss
    lastFanTime = priorTime
    lastFanSign = priorSign
    pairSeen = seen
    confirmedPair = confirmed
    pairMotionAt = movedAt
    neutralUntil = quiet
    flatDirection = palmDir
    flatLast = palmLast
    flatQuiet = palmQuiet
    releasedAt = stopTime
    return result
  }

  // A hand resting on the desk often remains visible throughout a gesture.
  // Use raised knuckles and relative height instead of Vision result order.
  private func raised(_ p: Joints) -> Bool {
    guard p.count == 21, let m = p[9], let w = p[0] else { return false }
    if let tip = p[8], tip.y > w.y { return false }
    return m.y < w.y - max(20, (m - w).length * 0.46)
  }
  private var dragReference: Joints = []
  private var dragOrigin = CGPoint.zero
  private var dragSpan = 0.0
  private var dragOutput = CGPoint.zero
  private var confirmedAt = 0.0
  private var uncertain = false
  private var lostPalm = false
  private var blindFrames = 0
  private var spreadSeen = -1.0
  private var backupMatch = -1.0
  private(set) var assisted = false
  private func palmSpan(_ p: Joints) -> Double {
    guard let w = p[0], let m = p[9] else { return 0 }
    var span = (m - w).length * 0.84
    if let a = p[5], let b = p[17] { span = max(span, (a - b).length) }
    return span
  }
  private func grip(_ p: Joints, pinch: Bool, strict: Bool) -> Bool? {
    let s = palmSpan(p)
    guard s >= 32, let w = p[0] else { return nil }
    if pinch {
      guard let gap = contact(p) else {
        if let tip = p[8], let mid = p[12], min((tip - w).length, (mid - w).length) > 1.8 * s {
          return false
        }
        return nil
      }
      if gap >= 0.70 { return false }
      return gap < (strict ? 0.40 : 0.59) ? true : nil
    }
    let lengths = [8, 12, 16, 20].compactMap { i in p[i].map { ($0 - w).length / s } }
    if lengths.filter({ $0 > 1.42 }).count >= 2 { return false }
    if let tip = p[8], (tip - w).length > 1.58 * s { return false }
    guard lengths.count >= 2 else { return nil }
    return lengths.filter({ $0 < (strict ? 1.05 : 1.22) }).count >= 2 ? true : nil
  }
  // Use the same wrist and knuckles in both frames. An occluded joint must
  // never shift the center just because it disappeared from the average.
  private func translation(_ p: Joints, from ref: Joints) -> CGPoint? {
    let shifts = [5, 9, 13, 17].compactMap { i -> CGPoint? in
      guard let a = p[i], let b = ref[i] else { return nil }
      return a - b
    }
    guard shifts.count >= 2, let w = p[0], let v = ref[0] else { return nil }
    func median(_ values: [CGFloat]) -> CGFloat {
      let a = values.sorted()
      return (a[a.count / 2] + a[(a.count - 1) / 2]) * 0.5
    }
    let knuckles = CGPoint(x: median(shifts.map { $0.x }), y: median(shifts.map { $0.y }))
    let wrist = w - v
    return wrist * 0.70 + knuckles * 0.30
  }
  // Batch recovery uses measured knuckle displacement, never extrapolation.
  private var recentPalm: Joints = []
  private var palmTime = -1.0
  private var lastDirection = CGPoint.zero
  private var matchedDirectionAt = -1.0
  private var auxiliaryMoves = false
  private var assistedSteps = 0
  private var previousAssist = 0.0
  private var firstAssistedStep = CGPoint.zero
  private var secondAssistedStep = CGPoint.zero
  private var assistedTravel = CGPoint.zero
  private var lastAssisted = -1.0
  private var slowMatchAt = -1.0
  private var slowMatchDirection = CGPoint.zero
  private var partialTravel = 0.0
  private(set) var wristMoved = false
  // A camera can see a resting hand or a few isolated joints during
  // motion blur. Drive only from a recently matched, still-closed grip.
  private mutating func backupDrag(
    _ delta: CGPoint?, time t: Double, gain: Double, pinch: Bool, handoff: Bool = false
  )
    -> [Action]?
  {
    // Once two backup increments agree, the first primary frame spans
    // the full gap. Its displacement must not replace the last increment.
    let returning =
      handoff && !canvas && assistedSteps >= 2 && t - lastAssisted < 0.050
      && t - palmTime < (assistedSteps >= 3 ? 0.145 : 0.115)
      && (t - matchedDirectionAt < 0.17
        || (t - lastAssisted < 0.045
          && delta.map {
            $0.x * lastDirection.x + $0.y * lastDirection.y > 0.93 * $0.length
              * lastDirection.length
          } == true))
    let precise =
      !canvas && t - palmTime < 0.078 && t - matchedDirectionAt < 0.079
      && t - backupMatch < 0.078 && lastDirection.length > 0.09 * dragSpan
      && (delta.map { d in
        d.x * lastDirection.x + d.y * lastDirection.y > 0.96 * d.length * lastDirection.length
          && d.length > 0.40 * lastDirection.length
      } ?? false)
    let slow =
      precise || returning
      || !canvas && t - slowMatchAt < 0.10 && t - palmTime < 0.10
        && lastDirection.x * slowMatchDirection.x + lastDirection.y * slowMatchDirection.y
          > 0.92 * lastDirection.length * slowMatchDirection.length
    guard let delta, slow || t - matchedDirectionAt < 0.145,
      t - palmTime < 0.125 || returning,
      lastDirection.length > (slow ? 0.047 : 0.09) * dragSpan, !reversing, partialTravel == 0
    else { return nil }
    let axis = lastDirection * (1 / lastDirection.length)
    let along = axis.x * delta.x + axis.y * delta.y
    guard along > 0.82 * delta.length,
      along > (returning ? 0.040 : (slow ? 0.045 : 0.075)) * dragSpan,
      delta.length < dragSpan
    else {
      return nil
    }
    // Taper an abrupt increase only on the handoff frame. Never coast
    // through a slowdown or add movement after a release.
    var step = min(along, min(0.42 * dragSpan, lastDirection.length)) * 0.76
    if handoff, t - lastAssisted < 0.05, previousAssist > 0 {
      let rise = step - previousAssist
      if rise > 0.035 * dragSpan { step -= 0.45 * (rise - 0.035 * dragSpan) }
    }
    previousAssist = step
    dragOutput = dragOutput + axis * (step * gain * (pinch ? 330 : 460) / dragSpan)
    uncertain = true
    lostPalm = true
    auxiliaryMoves = true
    assistedSteps = t - lastAssisted < 0.055 ? assistedSteps + 1 : 1
    if assistedSteps == 1 { firstAssistedStep = delta }
    if assistedSteps == 2 { secondAssistedStep = delta }
    assistedTravel = assistedSteps == 1 ? delta : assistedTravel + delta
    lastAssisted = t
    backupMoved = true
    assisted = true
    label = "Assisted drag"
    return [.move(dragOutput)]
  }
  private(set) var backupMoved = false
  private var backupWrist: CGPoint?
  private var backupAt = -1.0
  private var returningUntil = -1.0
  private var returnAxis = CGPoint.zero
  private(set) var bridged = false
  private(set) var releaseTravel: CGPoint?
  private var lastOutputAt = -1.0
  private var outputPalm: Joints = []
  private var sweepAxis = 0.0
  private var turningAt: Double?
  private var reversing = false
  private var tightUntil = -1.0
  private func knuckleDelta(_ p: Joints, _ ref: Joints) -> CGPoint? {
    guard ref.count == 21 else { return nil }
    let shifts = [5, 9, 13, 17].compactMap { i -> CGPoint? in
      guard let a = p[i], let b = ref[i] else { return nil }
      return a - b
    }
    guard shifts.count >= 2 else { return nil }
    func median(_ a: [CGFloat]) -> CGFloat {
      let v = a.sorted()
      return (v[v.count / 2] + v[(v.count - 1) / 2]) * 0.5
    }
    let d = CGPoint(x: median(shifts.map { $0.x }), y: median(shifts.map { $0.y }))
    guard shifts.filter({ ($0 - d).length < 0.38 * dragSpan }).count >= 2 else { return nil }
    return d
  }
  private func auxiliary(_ hands: [Joints], pinch: Bool) -> Joints? {
    let candidates = hands.filter {
      $0.count == 21 && grip($0, pinch: pinch, strict: true) == true
        && (hands.count == 1 || raised($0))
    }
    return candidates.count == 1 ? candidates[0] : nil
  }
  private(set) var pauseReason = ""
  private(set) var blockedEnd = ""
  private mutating func pauseGrip(_ reason: String) -> [Action] {
    pauseReason = reason
    uncertain = true
    label = "Grip paused"
    return []
  }
  private mutating func follow(
    _ hands: [Joints], _ backup: [Joints], _ t: Double, _ gain: Double, _ backupAge: Double
  )
    -> [Action]
  {
    didRelease = false
    guard t > prior, t - prior <= 0.20 else { return reset() }
    prior = t
    // After three completely missing samples, a wrist alone can belong
    // to the return stroke. Wait for grip evidence before moving again.
    let returningBlind = blindFrames >= 3
    let extendedReturn = blindFrames >= 9
    let longReturn = blindFrames >= 6
    blindFrames = hands.isEmpty && backup.isEmpty ? blindFrames + 1 : 0
    let pinch = motion == .fist
    let up = hands.filter(raised)
    let aux = auxiliary(backup, pinch: pinch)
    let aligned =
      aux.flatMap { hand in backupWrist.map { (hand[0]! - $0).length < palmSpan(hand) * 2.1 } }
      ?? false
    let secondaryStep = aux.flatMap { hand in
      backupWrist.map { (hand[0]! - $0) * (dragSpan / palmSpan(hand)) }
    }
    let supporting = aligned && t - backupAt < 0.12 && t - backupMatch < 0.34
    let fast = dragOutput.length > 150 && t - lastOutputAt < 0.255
    if !canvas, pinch, !supporting, t - confirmedAt > 0.18,
      let c = verticalGrip, t - c.rollingAt < 0.080, t - c.last < 0.26,
      hands.isEmpty || (hands.count == 1 && hands[0].count == 21 && hands[0][0] == nil)
    {
      lostPalm = true
      return pauseGrip("roll")
    }
    // Reacquire a closed grip near the previous wrist after a brief loss.
    // On longer sweeps, an open hand on return must never extend the drag.
    let recoveredGrip =
      !canvas && pinch && lostPalm && t - confirmedAt <= 0.24
      && hands.count == 1 && hands[0].count == 21
      && (contact(hands[0]) ?? 1) < 0.34
      && (hands[0][0].map { ($0 - previousWrist).length < 1.4 * dragSpan } ?? false)
    // A complete blackout supplies no movement. Keep the existing window
    // stationary for a short grace period and require a nearby closed hand
    // before re-anchoring. Never extrapolate the hidden trajectory.
    // A visible match may arrive one frame later than the idle timeout.
    // Never extend an empty frame or rely on a conflicting camera.
    let age = max(t - confirmedAt, t - palmTime)
    let blackout =
      !canvas && pinch && returningBlind && lostPalm
      && (age <= 0.34 || (age <= 0.375 && hands.count == 1 && backup.isEmpty))
    let closedReturn =
      blackout && hands.count == 1 && hands[0].count == 21
      && (contact(hands[0]) ?? 1) < 0.40
      && (0.72...1.38).contains(palmSpan(hands[0]) / dragSpan)
      && (hands[0][0].map { ($0 - previousWrist).length < 1.8 * dragSpan } ?? false)
    // For nine or ten missing samples at 30 Hz, require closed endpoints and
    // the wrist and knuckles agree on a short translation.
    let confirmedReturn: Bool = {
      guard closedReturn else { return false }
      if age <= 0.32 { return true }
      guard let wrist = hands[0][0], let shift = knuckleDelta(hands[0], recentPalm),
        let old = contact(recentPalm), old < 0.32, (contact(hands[0]) ?? 1) < 0.32,
        abs(palmTime - confirmedAt) < 0.01
      else { return false }
      let delta = wrist - previousWrist
      return delta.length < 1.40 * dragSpan && (shift - delta).length < 0.20 * dragSpan
    }()
    guard
      confirmedReturn || t - confirmedAt <= 0.18 || recoveredGrip || supporting
        // A long horizontal sweep can reverse during hand recovery.
        || (!canvas && pinch && lostPalm && t - confirmedAt <= 0.24 && abs(dragOutput.x) < 100)
        || (fast && t - confirmedAt < 0.41 && t - palmTime < 0.25
          && (!hands.isEmpty || t - palmTime < 0.18))
    else {
      if blackout && hands.isEmpty && backup.isEmpty { return pauseGrip("blackout") }
      return reset()
    }
    if up.count == 2 && up.allSatisfy({ (contact($0) ?? 1) < profile.pinch }) {
      return finish(t, up[0])
    }
    if supporting {
      backupWrist = aux?[0]
      backupAt = t
    }
    let maxTravel = dragSpan * min(fast ? 4.8 : 2.65, 0.65 + 30 * (t - palmTime))
    let candidates = hands.filter { $0.count == 21 }.compactMap { p -> (Joints, CGPoint, Bool)? in
      if let w = p[0], (w - previousWrist).length <= maxTravel { return (p, w, false) }
      guard p[0] == nil, t - palmTime < 0.095, let k = knuckleDelta(p, recentPalm),
        k.length <= maxTravel
      else { return nil }
      return (p, previousWrist + k, true)
    }.sorted { ($0.1 - previousWrist).length < ($1.1 - previousWrist).length }
    guard let (p, w, estimated) = candidates.first,
      candidates.count == 1 || (candidates[1].1 - w).length > dragSpan
    else {
      lostPalm = true
      assisted = supporting
      if supporting { auxiliaryMoves = true }
      let noPrimaryGrip = hands.allSatisfy { p in
        guard p.count == 21 else { return true }
        if let m = p[9], let ref = recentPalm[9], m.y - ref.y > 2.8 * dragSpan,
          p[0].map({ $0.y - previousWrist.y > 2.4 * dragSpan }) ?? true
        {
          return true
        }
        return p[0] == nil && p[4] == nil && p[8] == nil
      }
      if candidates.isEmpty, noPrimaryGrip, supporting,
        let events = backupDrag(secondaryStep, time: t, gain: gain, pinch: pinch)
      {
        return events
      }
      return pauseGrip(candidates.isEmpty ? "palm" : "ambiguous")
    }
    selected = p
    let s = palmSpan(p)
    let rawGap = contact(p)
    var state = grip(p, pinch: pinch, strict: false)
    if pinch, s >= 32, !estimated, let tip = p[8], let mid = p[12], let gap = rawGap,
      gap > 0.52 && min((tip - w).length, (mid - w).length) > 2.05 * s
    {
      state = false
    }
    let stepPalm = w - previousWrist
    let k = knuckleDelta(p, recentPalm)
    let continuing =
      lastDirection.length > dragSpan * 0.07 && stepPalm.length > dragSpan * 0.045
      && stepPalm.x * lastDirection.x + stepPalm.y * lastDirection.y > 0.58 * stepPalm.length
        * lastDirection.length
    let consistent = k.map { ($0 - stepPalm).length < dragSpan * 0.55 } ?? false
    // A grip often relaxes before Vision sees the thumb separate fully.
    // Hold the endpoint briefly on a reversal and let a firm grip reverse.
    if pinch, reversing, state != false, let gap = rawGap,
      gap > (canvas || gap - (contact(recentPalm) ?? gap) > 0.16 ? 0.28 : 0.42),
      abs(dragOutput.x) > 150 && stepPalm.x * dragOutput.x < 0
    {
      let direction = dragOutput.x > 0 ? 1.0 : -1.0
      let end = finish(t, p)
      flatDirection = direction
      flatLast = t
      return end
    }
    if pinch, sweepAxis != 0, state != false {
      if stepPalm.x * sweepAxis < -0.045 * dragSpan && abs(stepPalm.x) > 0.85 * abs(stepPalm.y) {
        if turningAt == nil { turningAt = t }
      } else if stepPalm.x * sweepAxis > 0.04 * dragSpan {
        turningAt = nil
      }
      if let start = turningAt {
        if let gap = rawGap, gap > 0.39 && t - tightUntil > 0.02 {
          let direction = sweepAxis
          let toss =
            !canvas && !auxiliaryMoves && !estimated && up.count < 2 && fast && gap > 0.47
            && t - start < 0.08
          let end = finish(t, p)
          canFling = toss
          flatDirection = direction
          flatLast = t
          return end
        }
        // A gap-wide displacement can look like a reversal. Refresh the
        // confirmed grip without moving or discarding the reversal guard.
        if confirmedReturn, longReturn, age > 0.22, t - start < 0.10, state == true,
          (rawGap ?? 1) < 0.26,
          let k, (k - stepPalm).length < 0.16 * dragSpan,
          stepPalm.length > 0.62 * dragSpan
            || (stepPalm.length > (extendedReturn ? 0.26 : 0.32) * dragSpan && (k - stepPalm).length < 0.09 * dragSpan
              && (rawGap ?? 1) < 0.19)
        {
          confirmedAt = t
          palmTime = t
          previousWrist = w
          recentPalm = p
          return pauseGrip("turn")
        }
        if t - start < 0.10 || ((rawGap ?? 1) > 0.26 && t - start < 0.16) { return [] }
        turningAt = nil
        sweepAxis = 0
        reversing = true
        // Rebase after recognizing a real reversal instead of jumping
        // across the part of the stroke that was held for confirmation.
        uncertain = true
        lostPalm = true
      }
    }
    if let gap = rawGap, gap < 0.28 { tightUntil = t }
    let occluded = pinch && rawGap == nil && (p[4] == nil || p[8] == nil || estimated)
    // Permit brief blur during a measured window drag, even for a fist
    // without fingertips. A visible opening always wins over this path.
    let partialWindow =
      !canvas && state == nil && fast && t - confirmedAt < 0.105 && up.count <= 1
      && (rawGap == nil || (rawGap ?? 1) < 0.59) && stepPalm.length < dragSpan
    let coherent =
      !canvas && state == nil && rawGap == nil && !estimated && up.count <= 1
      && t - confirmedAt < 0.14 && t - palmTime < 0.105 && !reversing
      && stepPalm.length < 0.80 * dragSpan && continuing && !auxiliaryMoves && partialTravel == 0
      && (k.map {
        ($0 - stepPalm).length < 0.18 * dragSpan
          && $0.x * stepPalm.x + $0.y * stepPalm.y > 0.93 * stepPalm.length * $0.length
      } ?? false)
    // During a slow closed sweep the thumb can disappear behind two
    // gathered fingertips. Keep measuring from the palm, without inferring
    // a release or changing the stationary deadband.
    let gathered =
      !canvas && pinch && !estimated && !uncertain && !auxiliaryMoves
      && state == nil && up.count == 1 && p[4] == nil
      && t - confirmedAt < 0.108 && t - palmTime < 0.060
      && t - tightUntil < 0.075
      && s > 0.78 * dragSpan && s < 1.28 * dragSpan
      && stepPalm.length < 0.19 * dragSpan
      && (k.map { ($0 - stepPalm).length < 0.15 * dragSpan } ?? false)
      && p[8].flatMap { tip in
        p[12].map { mid in
          (mid - tip).length < 0.18 * s && max((mid - w).length, (tip - w).length) < 1.30 * s
        }
      } == true
    let bridge =
      gathered || coherent
      || (occluded || partialWindow) && !reversing && consistent && continuing
        && t - confirmedAt < 0.18
        && t - palmTime < 0.078
    if !canvas, state == nil, !bridge, up.count <= 1, rawGap == nil, !reversing,
      p[4] == nil || p[8] == nil
    {
      if supporting, let events = backupDrag(secondaryStep, time: t, gain: gain, pinch: pinch) {
        return events
      }
      // Use the observed wrist only for a short, consistent continuation.
      // Subtract previously consumed distance to avoid counting it twice.
      if !returningBlind, !estimated, !auxiliaryMoves, t - confirmedAt < 0.145,
        t - palmTime < 0.145,
        lastDirection.length > 0.105 * dragSpan, continuing, stepPalm.length < 2.6 * dragSpan
      {
        let axis = lastDirection * (1 / lastDirection.length)
        let along = axis.x * stepPalm.x + axis.y * stepPalm.y
        let agreement = t - palmTime < 0.055 && stepPalm.length < 0.65 * dragSpan ? 0.80 : 0.88
        if along > agreement * stepPalm.length, along - partialTravel > 0.11 * dragSpan {
          let step = min(along - partialTravel, min(0.35 * dragSpan, lastDirection.length)) * 0.68
          partialTravel = along
          dragOutput = dragOutput + axis * (step * gain * (pinch ? 330 : 460) / dragSpan)
          uncertain = true
          lostPalm = true
          wristMoved = true
          label = "Wrist drag"
          return [.move(dragOutput)]
        }
      }
    }
    if state == false && occluded && p[4] == nil && fast && !bridge { return pauseGrip("thumb") }
    if state == false && !(occluded && (bridge || supporting) && p[4] == nil) {
      // When a hand lowers to the desk the thumb can separate while
      // the index stays folded. End the drag without launching a window.
      let foldedDrop =
        !canvas && s >= 32 && dragOutput.y > abs(dragOutput.x)
        && (p[9].map { $0.y < w.y } ?? false) && (p[8].map { ($0 - w).length < 1.10 * s } ?? false)
      let clear =
        !foldedDrop && !auxiliaryMoves && up.count < 2 && !estimated && p[8] != nil && p[4] != nil
      // A visible release farther along the same fast stroke is evidence
      // of travel during blur. Never emit that displacement as a drag step.
      var travel: CGPoint?
      if clear, fast, let origin = outputPalm[0], let knuckles = knuckleDelta(p, outputPalm) {
        let delta = w - origin
        let parallel =
          delta.x * knuckles.x + delta.y * knuckles.y > 0.97 * delta.length * knuckles.length
        let agreement =
          (knuckles - delta).length < 0.85 * dragSpan
          || (parallel && (knuckles - delta).length < 0.5 * delta.length)
        if delta.length > 0.45 * dragSpan && agreement {
          travel = delta * (gain * (pinch ? 330 : 460) / dragSpan)
        }
      }
      let axis = dragOutput
      let result = finish(t, p)
      canFling = clear
      releaseTravel = travel
      if axis.length > 230 {
        returnAxis = axis
        returningUntil = t + 0.60
      }
      return result
    }
    // Require two measured, matching directions for slower handoffs.
    if !canvas, state == true, !estimated, supporting, let delta = secondaryStep, consistent,
      stepPalm.length > 0.047 * dragSpan, delta.length > 0.047 * dragSpan,
      t - palmTime < 0.075, max(delta.length, stepPalm.length) < 0.50 * dragSpan,
      delta.x * stepPalm.x + delta.y * stepPalm.y > 0.92 * delta.length * stepPalm.length,
      (delta - stepPalm).length < 0.55 * stepPalm.length
    {
      if stepPalm.x * slowMatchDirection.x + stepPalm.y * slowMatchDirection.y
        > 0.92 * stepPalm.length * slowMatchDirection.length
      {
        slowMatchAt = t
      } else {
        slowMatchAt = -1
      }
      slowMatchDirection = stepPalm
    } else if state == true {
      slowMatchDirection = .zero
      slowMatchAt = -1
    }
    // At modest speeds allow a short handoff only after wrist, knuckles
    // and secondary displacement agree on an already moving grip.
    if !canvas, state == true, !estimated, supporting, let delta = secondaryStep, let k,
      t - lastOutputAt < 0.085, t - palmTime < 0.055, up.count <= 1,
      stepPalm.length > 0.06 * dragSpan, stepPalm.length < 0.24 * dragSpan,
      (k - stepPalm).length < 0.06 * dragSpan,
      delta.length > 0.06 * dragSpan, delta.length < 2.1 * stepPalm.length,
      delta.x * stepPalm.x + delta.y * stepPalm.y > 0.96 * delta.length * stepPalm.length
    {
      slowMatchAt = t
      slowMatchDirection = stepPalm
    }
    if state == true, supporting, let delta = secondaryStep, consistent,
      stepPalm.length > 0.09 * dragSpan,
      delta.length > 0.07 * dragSpan,
      delta.x * stepPalm.x + delta.y * stepPalm.y > 0.86 * delta.length * stepPalm.length
    {
      matchedDirectionAt = t
    }
    if state == true && aux != nil && up.count <= 1 {
      backupMatch = t
      backupWrist = aux?[0]
      backupAt = t
    }
    assisted = state != true && supporting && up.count <= 1
    guard state == true || bridge || assisted else {
      if rawGap != nil && pinch { return pauseGrip("gap") }
      if estimated { return pauseGrip("wrist") }
      return pauseGrip("grip")
    }
    // A rotation after both cameras lose a closed hand can hide the
    // release. Require separation at both the thumb and the outer
    // fingers, and extension of the index and middle fingers.
    if age > 0.25, returningBlind, lostPalm, pinch, !canvas, !estimated, state == true,
      let before = contact(recentPalm), let gap = rawGap,
      before < 0.32, gap > 0.34, gap - before > 0.08, let k,
      (k - stepPalm).length > 0.15 * dragSpan,
      let i = p[8], let m = p[12], let little = p[20],
      let oldIndex = recentPalm[8], let oldLittle = recentPalm[20],
      (i - w).length > 1.85 * s, (m - w).length > 1.94 * s,
      (i - little).length / s > (oldIndex - oldLittle).length / dragSpan + 0.10
    {
      return finish(t, p)
    }
    if state == true { confirmedAt = t }
    let resumed =
      !canvas && lostPalm && partialTravel == 0 && !auxiliaryMoves && state == true && !estimated
      && t - palmTime < 0.105 && stepPalm.length < 0.52 * dragSpan && up.count < 2
    if uncertain && (!lostPalm || resumed) && continuing && consistent && (fast || resumed)
      && t - palmTime < (resumed ? 0.105 : 0.088) && stepPalm.length < 1.45 * dragSpan
    {
      uncertain = false
      lostPalm = false
    }
    if s != 0 && !(0.52...1.78).contains(s / dragSpan) && !bridge {
      // A tilted palm can shrink progressively during a vertical drag.
      // Compare consecutive measurements, keeping the original gain and
      // deadband. Never use this exception to reconnect a lost track.
      let prior = palmSpan(recentPalm)
      guard !canvas, !uncertain, !lostPalm, !estimated, state == true,
        up.count <= 1, t - palmTime < 0.065, prior >= 32,
        (0.40...2.0).contains(s / dragSpan), (0.83...1.19).contains(s / prior),
        stepPalm.length < 0.45 * prior, let delta = k,
        (delta - stepPalm).length < 0.19 * prior
      else { return pauseGrip("scale") }
    }
    var adjusted = p
    adjusted[0] = w
    var measured = translation(adjusted, from: dragReference)
    if measured == nil, !canvas, state == true, !estimated, !uncertain,
      t - palmTime < 0.075, continuing, up.count <= 1, stepPalm.length < 0.55 * dragSpan,
      let ref = dragReference[0]
    {
      // When only one knuckle survives, require independent wrist agreement.
      for i in [5, 9, 13, 17] {
        guard let joint = p[i], let old = recentPalm[i], let anchor = dragReference[i],
          (joint - old - stepPalm).length < 0.10 * dragSpan,
          (joint - anchor - (w - ref)).length < 0.21 * dragSpan
        else { continue }
        measured = (w - ref) * 0.70 + (joint - anchor) * 0.30
        break
      }
    }
    guard let displacement = measured else {
      if !canvas, supporting, !estimated, state == true, continuing, up.count <= 1,
        let delta = secondaryStep,
        delta.x * stepPalm.x + delta.y * stepPalm.y > 0.92 * delta.length * stepPalm.length,
        let events = backupDrag(delta, time: t, gain: gain, pinch: pinch)
      {
        return events
      }
      return pauseGrip("knuckles")
    }
    // On the first frame back, use only the newest measured backup
    // increment. The primary's gap-wide displacement would double count.
    // The first primary step spans several camera intervals. Permit a
    // larger total distance only when the returning wrist and knuckles
    // agree, and both views show the same ongoing sweep.
    let fastReturn =
      assistedSteps >= 2 && t - palmTime < 0.145
      && lastDirection.length > 0.18 * dragSpan && stepPalm.length < 1.8 * dragSpan
      && (k.map { ($0 - stepPalm).length < 0.23 * dragSpan } ?? false)
      && stepPalm.x * lastDirection.x + stepPalm.y * lastDirection.y
        > 0.94 * stepPalm.length * lastDirection.length
    let interval = max(0.016, (t - palmTime) / Double(assistedSteps + 1))
    // When the second view lags one sample, its latest increment covers
    // the first half of a one-frame gap. Verify the remaining motion
    // independently against both the wrist and the knuckles.
    let lagAligned =
      secondaryStep.map { delta in
        guard assistedSteps == 1, t - palmTime < 0.080, t - lastAssisted < 0.05,
          backupAge > 0.65 * interval, backupAge < 2.50 * interval, let k,
          delta.length > 0.05 * dragSpan, (k - stepPalm).length < 0.14 * dragSpan
        else { return false }
        if backupAge >= 1.50 * interval {
          // Both backup increments precede the gap. Require the returning
          // wrist and knuckles to show two consistent steps of travel.
          let mean = stepPalm * 0.5
          return mean.length > 0.07 * dragSpan
            && (k - stepPalm).length < 0.38 * stepPalm.length
            && (mean - lastDirection).length < 0.50 * mean.length
            && (mean - delta).length < 0.55 * mean.length
            && assistedTravel.x * delta.x + assistedTravel.y * delta.y > 0.86
              * assistedTravel.length * delta.length
        }
        let residual = stepPalm - delta
        return residual.length > 0.05 * dragSpan
          && residual.length < 2.4 * delta.length
          && residual.x * delta.x + residual.y * delta.y > 0.78 * residual.length * delta.length
          && delta.x * assistedTravel.x + delta.y * assistedTravel.y > 0.87 * delta.length
            * assistedTravel.length
          && (k.x - delta.x) * delta.x + (k.y - delta.y) * delta.y > 0
      } ?? false
    // Compare motion over the same interval in both views. A curved
    // sweep can end at a different angle from its total displacement.
    // Only the final measured increment is applied to the window.
    let samePath =
      lagAligned
      || (secondaryStep.map { delta in
        let travel = assistedTravel + delta
        // Both views must agree on the path. A turn or acceleration
        // can change the angle and length of the final increment.
        let curved =
          (travel - stepPalm).length < 0.16 * stepPalm.length
          && delta.length < 0.70 * stepPalm.length
          && delta.x * assistedTravel.x + delta.y * assistedTravel.y
            > 0.68 * delta.length * assistedTravel.length
        let sustained =
          lastDirection.length > 0.06 * dragSpan
          && (delta - lastDirection).length < 0.36 * lastDirection.length
          && (assistedTravel - lastDirection).length < 0.36 * lastDirection.length
          && delta.length < 0.60 * stepPalm.length
          && (travel - stepPalm).length < 0.26 * stepPalm.length
          && (k.map { ($0 - stepPalm).length < 0.12 * dragSpan } ?? false)
        // A rotated backup view can preserve distance but skew the
        // displacement vector. Only trust it on synchronized, closed
        // returns with independently corroborated forward movement.
        let matchedDistance =
          backupAge < 0.65 * interval
          && abs(travel.x * stepPalm.y - travel.y * stepPalm.x) > 0.08 * travel.length
            * stepPalm.length
          && abs(travel.length - stepPalm.length) < 0.18 * stepPalm.length
          && delta.length > 0.06 * dragSpan && delta.length < 0.66 * stepPalm.length
          && delta.x * assistedTravel.x + delta.y * assistedTravel.y
            > 0.86 * delta.length * assistedTravel.length
          && (k.map { ($0 - stepPalm).length < 0.12 * dragSpan } ?? false)
        let single =
          assistedSteps == 1 && t - palmTime < 0.080 && (curved || sustained || matchedDistance)
        return (assistedSteps >= 2 || single) && t - lastAssisted < 0.05
          && travel.x * stepPalm.x + travel.y * stepPalm.y > (matchedDistance ? 0.94 : 0.97)
            * travel.length * stepPalm.length
          && (travel - stepPalm).length < 0.32 * stepPalm.length
          && delta.x * stepPalm.x + delta.y * stepPalm.y > 0.78 * delta.length * stepPalm.length
          && (k.map { ($0 - stepPalm).length < 0.20 * dragSpan } ?? false)
      } ?? false)
    // Remove increments from before the occlusion when checking for
    // remaining forward travel. Stale backup motion should not outlast a stop.
    let staleTail =
      secondaryStep.map { delta in
        guard assistedSteps > 0, delta.length > 0 else { return false }
        guard backupAge > 0.65 * interval else { return false }
        let twoLate = assistedSteps >= 2 && backupAge > 1.5 * interval
        let before = firstAssistedStep + (twoLate ? secondAssistedStep : .zero)
        let remaining = stepPalm - (assistedTravel - before + delta)
        let forward = (remaining.x * delta.x + remaining.y * delta.y) / delta.length
        if twoLate && remaining.length < 0.055 * dragSpan && delta.length < 0.12 * dragSpan {
          return true
        }
        return forward < (twoLate ? 0.028 : 0.010) * dragSpan
          && delta.length < (twoLate ? 0.12 : 0.065) * dragSpan
      } ?? false
    var handoff = false
    if !canvas, !staleTail, uncertain, assistedSteps >= 2 || samePath, t - lastAssisted < 0.055,
      supporting, state == true, !estimated, !reversing, consistent,
      continuing
        || (stepPalm.length > 0.075 * dragSpan
          && stepPalm.x * lastDirection.x + stepPalm.y * lastDirection.y
            > 0.93 * stepPalm.length * lastDirection.length),
      up.count <= 1, let delta = secondaryStep, stepPalm.length < 0.96 * dragSpan || fastReturn,
      samePath
        || delta.x * stepPalm.x + delta.y * stepPalm.y > 0.94 * delta.length * stepPalm.length,
      delta.length < 0.72 * stepPalm.length,
      backupDrag(delta, time: t, gain: gain, pinch: pinch, handoff: true) != nil
    {
      handoff = true
    }
    assistedSteps = 0
    assistedTravel = .zero
    bridged = bridge || estimated
    partialTravel = 0
    previousWrist = w
    recentPalm = adjusted
    palmTime = t
    label = pinch ? "Pinch sweep" : "Grab"
    if uncertain {
      dragReference = adjusted
      dragOrigin = dragOutput
      if s >= 32 { dragSpan = s }
      lastDirection = .zero
      uncertain = false
      lostPalm = false
      matchedDirectionAt = -1
      if handoff {
        lastOutputAt = t
        return [.move(dragOutput)]
      }
      return []
    }
    if stepPalm.length > 0.04 * dragSpan { lastDirection = stepPalm }
    let target = dragOrigin + displacement * (gain * (pinch ? 330 : 460) / dragSpan)
    var step = target - dragOutput
    if reversing && step.x * dragOutput.x < 0 && abs(step.x) < abs(step.y)
      && abs(step.x) < gain * 38
    {
      step.x = 0
    }
    if sweepAxis * step.x < 0 && abs(step.x) < gain * 52 { step.x = 0 }
    // Permit sub-threshold progress only while wrist and knuckles
    // independently confirm a moving, closed hand. Keep the rest deadband.
    let moving = !canvas && continuing && consistent && t - lastOutputAt < 0.09
    let fineMotion =
      moving && state == true && !estimated && !bridge
      && (k.map {
        $0.x * stepPalm.x + $0.y * stepPalm.y > 0.90 * $0.length * stepPalm.length
          && ($0 - stepPalm).length < 0.06 * dragSpan
      } ?? false)
    guard step.length > gain * (fineMotion ? 7 : (moving ? 11 : 15)) else { return [] }
    if bridge && step.length > gain * 245 { step = step * (gain * 245 / step.length) }
    lastOutputAt = t
    outputPalm = adjusted
    auxiliaryMoves = false
    // Smooth the old abrupt change of gain at 60 points.
    let u = min(1, max(0, (step.length / max(0.01, gain) - 19) / 87))
    let response = canvas ? 0.45 + 0.41 * u * u * (3 - 2 * u) : 0.48 + 0.29 * u * u * (3 - 2 * u)
    dragOutput = dragOutput + step * response
    if reversing && stepPalm.x * dragOutput.x > 0 { reversing = false }
    if !reversing && pinch && abs(dragOutput.x) > 350 && abs(dragOutput.x) > 2.0 * abs(dragOutput.y)
    {
      sweepAxis = dragOutput.x > 0 ? 1 : -1
      flatLast = t
      flatDirection = sweepAxis
    }
    return [.move(dragOutput)]
  }
  // An upright flat hand translates a canvas, but never an OS window.
  // The wrist and middle knuckle must agree, leaving finger flexion to scroll.
  private var flatTrail: [(Double, CGPoint, CGPoint)] = []
  private var flatActive = false
  private var flatGap = false
  private var enteringPalm = false
  private var widestPalm = 0.0
  private var flatDirection = 0.0, flatLast = -1.0, flatAnchor = 0.0, flatUnit = 0.0, flatSent = 0.0
  private var flatQuiet = -1.0
  private mutating func horizontalPalm(_ hands: [Joints], at t: Double, gain: Double) -> [Action]? {
    let up = hands.filter(raised)
    guard up.count == 1, t > pairGuard, t > neutralUntil, let p = up.first, let w = p[0],
      let m = p[9],
      let i = p[8], let mid = p[12], let l = p[20], let gap = contact(p),
      gap > (flatActive ? 0.62 : 0.84), gap < 1.40,
      (i - l).length < 0.90 * palmSpan(p),
      min((i - w).length, (mid - w).length) > 1.68 * palmSpan(p)
    else {
      flatTrail = []
      enteringPalm = false
      widestPalm = 0
      // Do not end and restart a palm pan on a dropped frame. A visible
      // change of pose still ends the action on that same observation.
      if flatActive && hands.allSatisfy({ $0.allSatisfy { $0 == nil } }) && t - flatLast <= 0.09 {
        flatGap = true
        label = "Grip paused"
        return []
      }
      if flatActive {
        flatActive = false
        didRelease = true
        label = "Released"
        flatQuiet = t + 0.28
        return [.end]
      }
      return nil
    }
    let span = palmSpan(p)
    let x = (w.x + m.x) * 0.5
    flatTrail.removeAll { t - $0.0 > 0.16 }
    // A palm first seen partway through a fast return has no direction
    // history. Wait for it to settle before locking the next pan axis.
    if flatTrail.isEmpty { widestPalm = gap }
    widestPalm = max(widestPalm, gap)
    if canvas && !flatActive && flatDirection == 0, let sample = flatTrail.last {
      let dt = max(1.0 / 60, t - sample.0)
      let dx = x - (sample.1.x + sample.2.x) * 0.5
      let speed = abs(dx) / (span * dt)
      if flatTrail.count == 1 && speed > 4.5 && (m.x - w.x) * ((dx > 0 ? 1 : -1) as CGFloat) > 0.38 * span { enteringPalm = true }
      if speed > 2.5 && widestPalm - gap > 0.085 && abs(m.x - w.x) < 0.18 * span {
        enteringPalm = true
      }
      if enteringPalm {
        flatTrail = [(t, w, m)]
        if speed < 2.8 { enteringPalm = false }
        return []
      }
    }
    defer { flatTrail.append((t, w, m)) }
    if flatActive {
      let step = (x - flatAnchor) * flatDirection
      if t - flatLast > 0.19 || step < -0.12 * flatUnit || step > 1.4 * flatUnit {
        flatActive = false
        didRelease = true
        flatQuiet = t + 0.28
        label = "Released"
        return [.end]
      }
      selected = p
      label = "Palm pan"
      if flatGap {
        flatGap = false
        flatAnchor = x
        flatLast = t
        return []
      }
      guard step > 0.055 * flatUnit else { return [] }
      flatAnchor = x
      flatLast = t
      flatSent += step * flatDirection * gain * 185 / flatUnit
      return [.move(CGPoint(x: flatSent, y: 0))]
    }
    guard let (time, old, knuckle) = flatTrail.first, t - time >= 0.057 else { return nil }
    let a = w - old
    let b = m - knuckle
    guard abs(a.x) > 0.30 * span, abs(b.x) > 0.26 * span, a.x * b.x > 0,
      abs(a.x) > 1.8 * abs(a.y), abs(b.x) > 1.8 * abs(b.y),
      abs(a.x - b.x) < 0.42 * span, abs(a.x) < 1.85 * span
    else { return nil }
    let sign = a.x > 0 ? 1.0 : -1.0
    if t - flatLast < 1.35 && sign * flatDirection < 0 {
      flatQuiet = t + 0.25
      return []
    }
    flatLast = t
    flatDirection = sign
    flatQuiet = t + 0.28
    guard canvas else { return [] }
    flatActive = true
    flatGap = false
    flatAnchor = x
    flatUnit = span
    flatSent = (a.x + b.x) * 0.5 * gain * 185 / span
    selected = p
    label = "Palm pan"
    holdZoom = HoldZoom()
    pending = []
    _ = base.reset()
    trail = []
    pointing = 0
    closedFrames = 0
    return [.begin(.fist), .move(CGPoint(x: flatSent, y: 0))]
  }
  // Remember a stationary, measured grip when the next few frames of a
  // lateral throw are blurred. No inferred cursor deltas during the gap.
  private struct Catch {
    var wrist: CGPoint, middle: CGPoint, span: Double, since: Double, last: Double
    var samples = 1
    var departure = 0.0
    var peakAt = -1.0
    var curled = false
  }
  private var caught: Catch?
  private struct SecondaryThrow {
    var sideCatch: Catch?
    var sideVertical: VerticalGrip?
    var sideTime = -1.0
    var sharedGripAt = -1.0
    var sharedOrigin: (wrist: CGPoint, middle: CGPoint, span: Double)?

    var sideRelease: (speed: CGPoint, time: Double)?
    var absentSince: Double?
    var lastMissing = -1.0
    var rolledTipAt = -1.0
    var gapEndedAt = -1.0
  }
  // A resting hand stays in view between gestures. Learn its position
  // independently of whether a primary grip has already been recognized.
  private var sideRest: (point: CGPoint, start: Double, last: Double)?
  private var secondaryThrow = SecondaryThrow()
  // During a primary blackout, require a complete, independently observed
  // throw in the other view. Never join positions across different cameras.
  private mutating func checkSide(
    _ hands: [Joints], _ backup: [Joints], time t: Double, age: Double, eligible: Bool
  ) -> CGPoint? {
    let stamp = t - age
    var view = backup.filter { $0.count == 21 }
    if view.count == 2, let top = view.min(by: { ($0[9]?.y ?? 0) < ($1[9]?.y ?? 0) }),
      let mid = top[9], raised(top),
      let low = view.compactMap({ $0[9] }).max(by: { $0.y < $1.y }),
      low.y - mid.y > 3 * palmSpan(top)
    {
      if let r = sideRest, stamp - r.last < 0.35,
        (low - r.point).length < 0.35 * palmSpan(top)
      {
        sideRest = (r.point, r.start, stamp)
      } else {
        sideRest = (low, stamp, stamp)
      }
    }
    if let r = sideRest, stamp - r.last < 0.55, r.last - r.start > 0.32 {
      view.removeAll { h in
        h[9].map { ($0 - r.point).length < 0.55 * max(32, palmSpan(h)) } ?? false
      }
    }
    guard eligible, hands.count < 2, age >= 0, age < 0.085, hands.allSatisfy({ $0.count == 21 }),
      stamp - secondaryThrow.sideTime < 0.13 || secondaryThrow.sideTime < 0
    else {
      secondaryThrow = SecondaryThrow()
      return nil
    }
    guard !backup.isEmpty || secondaryThrow.sideTime >= 0 else { return nil }
    if hands.isEmpty {
      secondaryThrow.lastMissing = t
      if secondaryThrow.absentSince == nil { secondaryThrow.absentSince = t }
    } else {
      if let began = secondaryThrow.absentSince, t - began >= 0.095 {
        secondaryThrow.gapEndedAt = t
      }
      secondaryThrow.absentSince = nil
      // A visible closed pinch overrides any release in the other view.
      if let gap = contact(hands[0]), gap < 0.49 {
        secondaryThrow.sideRelease = nil
        secondaryThrow.rolledTipAt = -1
        secondaryThrow.lastMissing = -1
      }
    }
    // A rapid downward roll may leave only the fingertip visible.
    // This is corroboration, never a source of speed or an opening.
    if hands.count == 1, let origin = secondaryThrow.sharedOrigin,
      t - secondaryThrow.sharedGripAt < 0.20, origin.span >= 32,
      hands[0][0] == nil, hands[0][4] == nil, let tip = hands[0][8],
      tip.y - origin.wrist.y > origin.span, abs(tip.x - origin.wrist.x) < 0.7 * origin.span
    {
      secondaryThrow.rolledTipAt = t
    }
    if stamp > secondaryThrow.sideTime + 0.005 && !backup.isEmpty {
      secondaryThrow.sideTime = stamp
      guard !view.isEmpty else { return nil }
      guard view.count == 1 else {
        secondaryThrow.sideCatch = nil
        secondaryThrow.sideVertical = nil
        secondaryThrow.sideRelease = nil
        return nil
      }
      if hands.count == 1, raised(hands[0]), raised(view[0]), (contact(hands[0]) ?? 1) < 0.34,
        (contact(view[0]) ?? 1) < 0.34
      {
        secondaryThrow.sharedGripAt = t
        if let wrist = hands[0][0], let middle = hands[0][9] {
          secondaryThrow.sharedOrigin = (wrist, middle, palmSpan(hands[0]))
        }
      }
      // Keep the primary tip for five 30 Hz intervals plus capture jitter.
      // The backup opening still expires after 75 ms.
      // Require a second distinct open observation from the same camera
      // after its full throw detection and a downward flick in the primary.
      if hands.isEmpty, let start = secondaryThrow.absentSince, t - start >= 0.06,
        let release = secondaryThrow.sideRelease,
        release.speed.y > 2600, release.speed.x == 0,
        t - release.time < 0.075, t - secondaryThrow.rolledTipAt < 0.175,
        let grip = verticalGrip, grip.samples >= 8, grip.last - grip.since > 0.20,
        let wrist = view[0][0], let m = view[0][9], let i = view[0][8], let j = view[0][12],
        (contact(view[0]) ?? 0) > 0.60, m.y > wrist.y,
        min(i.y, j.y) - wrist.y > 1.35 * palmSpan(view[0])
      {
        return release.speed
      }
      var horizontal = secondaryThrow.sideCatch
      var vertical = secondaryThrow.sideVertical
      let x = observeThrow(view, at: stamp, grip: &horizontal)
      let y = verticalThrow(view, stamp, backup: [], grip: &vertical, moving: false)
      secondaryThrow.sideCatch = horizontal
      secondaryThrow.sideVertical = vertical
      // A gap before acceleration can break the primary velocity estimate.
      // Use the independently measured backup velocity only when both
      // cameras see an opening and the primary confirms vertical travel.
      if let velocity = y, abs(velocity.y) > 1900,
        t - secondaryThrow.gapEndedAt < 0.28,
        t - secondaryThrow.sharedGripAt < 0.43,
        let start = secondaryThrow.sharedOrigin, start.span >= 32,
        hands.count == 1, let w = hands[0][0], let m = hands[0][9],
        let i = hands[0][8], let j = hands[0][12],
        (contact(hands[0]) ?? 0) > 0.52, (contact(view[0]) ?? 0) > 0.49,
        abs(w.x - start.wrist.x) < 0.85 * start.span,
        abs(m.x - start.middle.x) < 0.95 * start.span
      {
        let dy = (w.y - start.wrist.y) / start.span
        let ky = (m.y - start.middle.y) / start.span
        if velocity.y > 0, dy > 0.75, ky > 2.1, m.y > w.y,
          min(i.y, j.y) > w.y + start.span
        {
          return velocity
        }
        if velocity.y < 0, dy < -1.75, ky < -1.5, m.y < w.y,
          max(i.y, j.y) < w.y - start.span
        {
          return velocity
        }
      }
      // Check the time of capture, not just the arrival time. The primary
      // may already be back when the delayed view sees the hand open.
      let overlapsGap =
        t - secondaryThrow.lastMissing < 0.10
        && stamp <= secondaryThrow.lastMissing + 0.065
        && hands.count == 1 && (contact(hands[0]) ?? 0) > 0.55
      if hands.isEmpty || overlapsGap, let speed = y ?? x, t - secondaryThrow.sharedGripAt < 0.40,
        (contact(view[0]) ?? 0) > 0.46, speed.length > 1900
      {
        secondaryThrow.sideRelease = (speed, t)
      }
    }
    guard let release = secondaryThrow.sideRelease else { return nil }
    // Downward rotation hides the fingertips before the wrist returns.
    // Validate the backup opening against the returning wrist and knuckle
    // in the primary frame, using the original grip as the reference.
    if release.speed.y > 1900, release.speed.x == 0, t - release.time < 0.15,
      t - secondaryThrow.sharedGripAt < 0.36, let start = secondaryThrow.sharedOrigin,
      start.span >= 32, hands.count == 1, let wrist = hands[0][0], let mid = hands[0][9],
      let index = hands[0][8], let middle = hands[0][12],
      (contact(hands[0]) ?? 0) > 0.49,
      wrist.y - start.wrist.y > 0.85 * start.span, mid.y - start.middle.y > 2.10 * start.span,
      mid.y > wrist.y, abs(wrist.x - start.wrist.x) < 0.75 * start.span,
      abs(mid.x - start.middle.x) < 0.85 * start.span,
      min(index.y, middle.y) > wrist.y + 0.95 * start.span
    {
      return release.speed
    }
    guard t - release.time < 0.10 else { return nil }
    // A downward roll can hide the hand just before the window starts
    // moving. The primary must already show a fast descent after a hold.
    // The other view must independently observe the entire throw.
    if hands.isEmpty, let start = secondaryThrow.absentSince, t - start >= 0.06,
      release.speed.y > 2100, release.speed.x == 0, let grip = verticalGrip,
      grip.samples >= 8, grip.last - grip.since > 0.20, grip.departure > 0.55,
      grip.peakTime > grip.last, t - grip.peakTime < 0.18,
      grip.departure / (grip.peakTime - grip.last) > 5.5
    {
      return release.speed
    }
    // A fast lift can finish before any window move is emitted. Both
    // views must independently measure the same fast upward departure,
    // and the secondary must see the release during the primary gap.
    if hands.isEmpty, let start = secondaryThrow.absentSince, t - start >= 0.06,
      release.speed.y < -1900, release.speed.x == 0, let grip = verticalGrip,
      grip.samples >= 8, grip.last - grip.since > 0.20, grip.departure < -2.1,
      grip.peakTime > grip.last, t - grip.peakTime < 0.18,
      -grip.departure / (grip.peakTime - grip.last) > 7
    {
      return release.speed
    }
    if let start = secondaryThrow.absentSince, t - start > 0.064, active == .fist {
      let v = release.speed
      if abs(v.x) > abs(v.y), abs(dragOutput.x) > 175, dragOutput.x * v.x > 0,
        abs(dragOutput.x) > 1.8 * abs(dragOutput.y), t - lastOutputAt < 0.17
      {
        return v
      }
      let prior = abs(v.x) > abs(v.y) ? caught?.departure : verticalGrip?.departure
      if let prior, abs(prior) > 0.35, prior * (abs(v.x) > abs(v.y) ? v.x : v.y) > 0 { return v }
    }
    if hands.count == 1, (contact(hands[0]) ?? 0) > 0.55, let wrist = hands[0][0] {
      let v = release.speed
      // A lost primary grip can discard the per-axis tracker. Require
      // an open hand and a large matching displacement of both anchors.
      if let start = secondaryThrow.sharedOrigin, t - secondaryThrow.sharedGripAt < 0.40,
        start.span >= 32, let m = hands[0][9], (contact(hands[0]) ?? 0) > 0.62
      {
        let delta = (wrist - start.wrist) * (1 / start.span)
        let knuckle = (m - start.middle) * (1 / start.span)
        let axis = v * (1 / v.length)
        if delta.x * axis.x + delta.y * axis.y > 1.45,
          knuckle.x * axis.x + knuckle.y * axis.y > 1.55,
          abs(delta.x * axis.y - delta.y * axis.x) < 0.85,
          abs(knuckle.x * axis.y - knuckle.y * axis.x) < 1.0
        {
          return v
        }
      }
      if abs(v.x) > abs(v.y), let c = caught, t - c.last < 0.38,
        (wrist.x - c.wrist.x) * ((v.x > 0 ? 1 : -1) as CGFloat) > 1.35 * c.span
      {
        return v
      }
      if abs(v.y) > abs(v.x), let c = verticalGrip, t - c.last < 0.38,
        (wrist.y - c.w.y) * ((v.y > 0 ? 1 : -1) as CGFloat) > 0.80 * c.span
      {
        return v
      }
    }
    return nil
  }
  private var deskHand: (point: CGPoint, start: Double, last: Double)?
  private(set) var measuredThrow: CGPoint?

  // The wrist supplies direction. Finger opening and palm rotation
  // distinguish a release from carrying a closed grip to a new location.
  private struct VerticalGrip {
    var w: CGPoint, mid: CGPoint, span: Double, since: Double, last: Double
    var samples = 1
    var departure = 0.0
    var previousGrip: CGPoint?
    var backupOrigin: (wrist: CGPoint, span: Double, time: Double)?
    var backupOpened = -1.0
    var liftedAt = -1.0
    var rollingAt = -1.0
    var peakTime = -1.0
    var missingAt = -1.0
    var blackoutAt = -1.0
    var rollSample: (time: Double, middle: CGPoint)?
    var initialGap: Double
  }
  private var verticalGrip: VerticalGrip?
  private var movingGrip: VerticalGrip?
  // Snapshot before processing a release. A drag can finish with little
  // net displacement even after a clear vertical departure.
  var verticalStage: String {
    guard
      let track = [verticalGrip, movingGrip].compactMap({ $0 }).max(by: {
        abs($0.departure) < abs($1.departure)
      })
    else { return "noAnchor" }
    if track.departure != 0 {
      let direction = track.departure < 0 ? "lift" : "drop"
      return track.missingAt > track.peakTime ? direction + "Gap" : direction
    }
    return track.samples >= 5 && track.last - track.since >= 0.13 ? "steady" : "forming"
  }
  private func verticalThrow(
    _ hands: [Joints], _ t: Double, backup: [Joints], grip verticalGrip: inout VerticalGrip?,
    moving: Bool
  ) -> CGPoint? {
    if let c = verticalGrip {
      // A gap before acceleration can age out a steady anchor just before release.
      // Only carry a newly measured, recent vertical stroke through the extra frames.
      let recentStroke =
        c.samples >= 8 && c.last - c.since > 0.20 && c.missingAt > c.last
        && abs(c.departure) > 1.5 && c.peakTime > c.last && t - c.peakTime < 0.12
      // A visible descending knuckle can briefly outlast the wrist.
      // Require the same fresh sample used by the release check below.
      let recentRoll = c.rollSample.map { $0.time > c.last && t - $0.time < 0.075 } ?? false
      if t <= c.last || t - c.last > (recentStroke || recentRoll ? 0.46 : 0.39) {
        verticalGrip = nil
      }
    }
    // Compare only within-camera distances. The backup can corroborate
    // an opening during a wrist roll, but it cannot initiate a throw.
    if var c = verticalGrip, c.samples >= 5 {
      let visible = backup.filter { $0.count == 21 && $0[0] != nil && $0[9] != nil }
      if visible.count == 1, let b = visible.first, let wrist = b[0], let gap = contact(b) {
        if t - c.last < 0.075 && gap < 0.30 && raised(b) {
          c.backupOrigin = (wrist, palmSpan(b), t)
        } else if let anchor = c.backupOrigin, t - anchor.time < 0.34,
          t - c.rollingAt < 0.19, gap > 0.65, let i = b[8], let j = b[12],
          min(i.y, j.y) > wrist.y + 1.35 * anchor.span,
          wrist.y - anchor.wrist.y > anchor.span,
          abs(wrist.x - anchor.wrist.x) < 0.60 * anchor.span
        {
          c.backupOpened = t
        } else if let anchor = c.backupOrigin, c.samples >= 8,
          t - anchor.time < 0.37, t - c.liftedAt < 0.14,
          c.departure < -2.2, c.peakTime > c.last,
          -c.departure / (c.peakTime - c.last) > 7,
          hands.isEmpty
            || (hands.count == 1 && hands[0].count == 21
              && hands[0][4] == nil
              && (hands[0][8] != nil
                || hands[0][0].map {
                  $0.y < c.w.y - 1.4 * c.span && abs($0.x - c.w.x) < c.span
                } == true)),
          gap > 0.85, let i = b[8], let j = b[12],
          max(i.y, j.y) < wrist.y - 1.10 * anchor.span,
          wrist.y - anchor.wrist.y < -1.85 * anchor.span,
          abs(wrist.x - anchor.wrist.x) < 1.20 * anchor.span
        {
          // The primary supplied a measured lift. Only the other view
          // can see the opening. Never derive speed from a camera switch.
          verticalGrip = nil
          return CGPoint(x: 0, y: 330 * c.departure / (c.peakTime - c.last))
        }
        verticalGrip = c
      }
    }
    let choices = hands.filter { $0.count == 21 && $0[0] != nil && $0[9] != nil }
    guard choices.count == 1, let p = choices.first, let w = p[0], let m = p[9] else {
      if choices.isEmpty { verticalGrip?.missingAt = t }
      if hands.isEmpty { verticalGrip?.blackoutAt = t }
      // A downward roll can hide just the wrist. Save the visible
      // middle knuckle in this camera only. It cannot trigger a toss.
      if var c = verticalGrip, hands.count == 1, hands[0].count == 21,
        hands[0][0] == nil, let mid = hands[0][9], c.samples >= 8,
        c.last - c.since > 0.20, c.departure >= 0, t - c.last < 0.39,
        mid.y - c.mid.y > 1.2 * c.span, abs(mid.x - c.mid.x) < 0.8 * c.span
      {
        c.rollSample = (t, mid)
        verticalGrip = c
      }
      // A downward wrist roll can obscure the wrist before the opening.
      // A moving knuckle only keeps the grip alive. It never emits motion.
      if var c = verticalGrip, hands.count == 1, hands[0].count == 21,
        c.samples >= 8, c.last - c.since > 0.2, t - c.last < 0.22,
        hands[0][0] == nil, let m = hands[0][9],
        (m.y - c.mid.y) > 0.70 * c.span, (m.y - c.mid.y) < 2.8 * c.span,
        abs(m.x - c.mid.x) < 0.65 * c.span, c.departure >= 0
      {
        c.rollingAt = t
        verticalGrip = c
      }
      if choices.count > 1 { verticalGrip = nil }
      return nil
    }
    let s = palmSpan(p)
    let gap = contact(p)
    let tight = s >= 32 && raised(p) && (gap ?? 1) < 0.30
    if var c = verticalGrip {
      let d = (w - c.w) * (1 / c.span)
      let k = (m - c.mid) * (1 / c.span)
      let dt = t - c.last
      // Follow a closed hand that is already dragging before it accelerates.
      // A slow, coherent translation is not the launch point of a toss.
      if moving, let old = c.previousGrip, c.departure == 0, tight, dt > 0.012, dt < 0.065,
        (w - old).length < 4.1 * c.span * dt, (k - d).length < 0.22,
        d.length < 0.62, (0.80...1.22).contains(s / c.span)
      {
        c.samples += 1
        c.last = t
        c.w = c.w * 0.68 + w * 0.32
        c.mid = c.mid * 0.68 + m * 0.32
        c.previousGrip = w
        c.initialGap = c.initialGap * 0.8 + (gap ?? c.initialGap) * 0.2
        verticalGrip = c
        return nil
      }
      // Retain a settled vertical grip through a five- or six-frame
      // dropout only if position and finger contact still match. A gap
      // supplies neither velocity nor a release.
      let stableReturn =
        dt < 0.24 && c.samples >= 5 && c.last - c.since >= 0.13
        && d.length < 0.24 && (gap ?? 1) < 0.25
      if abs(d.x) > 1.45 || abs(d.y) > 4.8 || (abs(d.y) > 0.25 && c.departure * d.y < 0) {
        verticalGrip = nil
      } else if c.departure == 0 && tight && d.length < 0.30
        && (dt < 0.095
          || ((dt < 0.175 || stableReturn) && c.missingAt > c.last && (k - d).length < 0.22
            && abs(s - c.span) < 0.20 * c.span))
      {
        c.samples += 1
        c.last = t
        c.previousGrip = w
        c.w = c.w * 0.85 + w * 0.15
        c.mid = c.mid * 0.85 + m * 0.15
        c.initialGap = 0.8 * c.initialGap + 0.2 * (gap ?? c.initialGap)
        verticalGrip = c
        return nil
      } else if c.samples >= 5 && c.last - c.since >= 0.13 {
        // A missing peak can leave only a partially reopened pinch.
        // Check the earlier motion before overwriting its timestamp.
        if c.samples >= 8, c.last - c.since > 0.20, c.departure < -0.65,
          c.peakTime > c.last, t - c.peakTime > 0.10, dt < 0.36,
          c.missingAt > c.peakTime, t - c.missingAt < 0.075,
          d.y < -2.05, k.y < -1.75, -d.y / dt > 6.3,
          -d.y > 1.85 * abs(d.x), (k - d).length < 0.52,
          let gap, gap > 0.43, gap - c.initialGap > 0.34, let tip = p[8],
          tip.y < w.y - 1.25 * c.span, m.y < w.y - 0.65 * c.span
        {
          verticalGrip = nil
          return CGPoint(x: 0, y: 330 * d.y / dt)
        }
        if abs(d.y) > 0.25, abs(d.y) > 1.55 * abs(d.x), d.y * k.y > 0,
          abs(k.y) > 0.14, (gap ?? 0) < 0.47, abs(d.y) > abs(c.departure)
        {
          c.departure = d.y
          c.peakTime = t
          verticalGrip = c
        }
        if let gap, gap < 0.13 {
          c.liftedAt = -1
          verticalGrip = c
        } else if let gap, gap > 0.16, d.y < -2.2, k.y < -1.70,
          abs(d.x) < 1.25, m.y < w.y, let i = p[8], let j = p[12],
          max(i.y, j.y) < w.y - 0.90 * c.span
        {
          c.liftedAt = t
          verticalGrip = c
        }
        // If the first open frame is lost, the index can still be extended
        // while the fingers start closing. Require a measured fast departure.
        // A short gap can hide the opening at the top of a lift. Use the
        // measured outbound speed only with a visible opening on return.
        if let gap, gap > 0.43, gap - c.initialGap > 0.30, c.samples >= 8,
          c.departure < -2.1, c.peakTime > c.last, t - c.peakTime < 0.15,
          -c.departure / (c.peakTime - c.last) > 7, dt < 0.36,
          d.y > c.departure + 0.30, d.y < -1.60, k.y < -1.35,
          abs(d.x) < 0.90, abs(k.x) < 1.0, m.y < w.y,
          let i = p[8], let j = p[12], max(i.y, j.y) < w.y - 1.18 * c.span
        {
          verticalGrip = nil
          return CGPoint(x: 0, y: 330 * c.departure / (c.peakTime - c.last))
        }
        if let gap, gap > 0.33, gap - c.initialGap > 0.22, c.samples >= 8,
          t - c.backupOpened < 0.09, t - c.rollingAt < 0.20,
          c.departure > 1.6, c.peakTime > c.last, dt < 0.36,
          d.y > 1.35, d.y < c.departure, k.y > 2.6,
          abs(d.x) < 0.55, abs(k.x) < 0.70, m.y > w.y,
          let i = p[8], let j = p[12], min(i.y, j.y) > w.y + 1.45 * c.span,
          c.departure / (c.peakTime - c.last) > 6
        {
          verticalGrip = nil
          return CGPoint(x: 0, y: 330 * c.departure / (c.peakTime - c.last))
        }
        let lateLift =
          c.departure < -2 && d.y < -2 && d.y > c.departure + 0.10 && dt < 0.36
          && abs(d.x) < 1.1 && k.y < -1.8 && c.samples >= 7
          && (p[8].map { ($0 - w).length > 1.80 * s } ?? false)
        guard let gap, gap > (lateLift ? 0.43 : 0.49), gap - c.initialGap > 0.28 else { return nil }
        // Measure only the last visible interval, never the blackout.
        // Confirm the opening and both extended fingertips on return.
        if let prior = c.rollSample, (0.018...0.075).contains(t - prior.time),
          (0.21...0.44).contains(dt)
            || (dt >= 0.095 && dt < 0.21 && t - c.blackoutAt < 0.23
              && c.blackoutAt < c.last && gap > 0.65),
          gap > 0.57, gap - c.initialGap > 0.38,
          d.y > 0.75, k.y > 2.1, abs(d.x) < 0.75, abs(k.x) < 0.85, m.y > w.y,
          let i = p[8], let j = p[12], min(i.y, j.y) > w.y + 1.15 * c.span,
          abs(m.x - prior.middle.x) < 0.28 * c.span
        {
          let speed = (m.y - prior.middle.y) / (c.span * (t - prior.time))
          if speed > 7 && speed < 28 {
            verticalGrip = nil
            return CGPoint(x: 0, y: 330 * min(speed, 11))
          }
        }
        // The wrist can already be rolling back when both extended
        // fingertips reappear. Require a long hold and near-vertical travel.
        if c.samples >= 8, (0.10...0.30).contains(dt), gap > 0.60,
          gap - c.initialGap > 0.40, d.y > 0.82, k.y > 2.30,
          abs(d.x) < 0.40, abs(k.x) < 0.55, m.y > w.y + 0.14 * c.span,
          let i = p[8], let j = p[12], min(i.y, j.y) > w.y + 1.10 * c.span,
          max(i.y, j.y) > w.y + 1.62 * c.span
        {
          let speed = (0.70 * d.y + 0.30 * k.y) / dt
          let wide = gap > 0.85 && min(i.y, j.y) > w.y + 1.85 * c.span
          if speed > (wide ? 5.5 : 6.3) && (wide || d.y > 1.20) {
            verticalGrip = nil
            return CGPoint(x: 0, y: 330 * speed)
          }
        }
        if d.y > 0, let i = p[8], let j = p[12], m.y > w.y + 0.30 * c.span,
          min(i.y, j.y) > w.y + 1.18 * c.span
            || (c.departure > 0.40 && gap > 0.60 && i.y > w.y + 1.75 * c.span
              && j.y > w.y + 0.65 * c.span && d.y > 1.15 && dt < 0.30),
          k.y > 2.3, abs(k.x) < 1.3,
          d.y > 0.80, abs(d.x) < 0.75
        {
          // A rapid roll can hide the intermediate grip. Require the
          // downward extension of both fingers and a measured wrist drop.
          let distance = 0.70 * d.y + 0.30 * k.y
          if dt > 0.045 && distance / dt > 6.0 && (c.departure > 0 || c.samples >= 7) {
            verticalGrip = nil
            return CGPoint(x: 0, y: 330 * distance / dt)
          }
        }
        if d.y < -1.65, abs(d.y) > 1.8 * abs(d.x), k.y < -1.50,
          c.departure < -0.25, m.y < w.y, -d.y / dt > 5.7,
          abs(k.x) < 1.85, let tip = p[8], tip.y < w.y - 0.95 * c.span
        {
          verticalGrip = nil
          return CGPoint(x: 0, y: 330 * d.y / dt)
        }
        if abs(d.y) < 0.40 || gap > 0.92 { verticalGrip = nil }
        return nil
      }
    }
    verticalGrip =
      tight ? VerticalGrip(w: w, mid: m, span: s, since: t, last: t, initialGap: gap ?? 0) : nil
    return nil
  }
  private func observeThrow(_ hands: [Joints], at t: Double, grip caught: inout Catch?) -> CGPoint?
  {
    if let c = caught,
      t <= c.last || t - c.last > 0.52 || (t - c.last > 0.38 && t - c.peakAt > 0.14)
    {
      caught = nil
    }
    let up = hands.filter(raised)
    if up.count > 1 {
      caught = nil
      return nil
    }
    // A sideways release may rotate the fingers below the wrist.
    let rolled = hands.filter { h in
      guard let c = caught, c.samples >= 4, h.count == 21, let w = h[0], let m = h[9],
        abs(w.y - c.wrist.y) < 1.15 * c.span, abs(w.x - c.wrist.x) > 1.65 * c.span,
        abs(m.y - w.y) < 0.75 * c.span
      else { return false }
      return true
    }
    guard let p = up.first ?? (rolled.count == 1 ? rolled.first : nil), let w = p[0], let m = p[9]
    else {
      let partial = hands.filter { $0.count == 21 && $0[0] != nil && $0[9] == nil }
      if var c = caught, partial.count == 1, let w = partial[0][0], t - c.last < 0.22 {
        let d = w - c.wrist
        if abs(d.x) > 1.8 * abs(d.y), abs(d.x) > 0.40 * c.span, abs(d.x) < 4.6 * c.span,
          d.x * c.departure >= 0
        {
          c.departure = d.x / c.span
          caught = c
        }
      }
      return nil
    }
    let s = palmSpan(p)
    guard s >= 32 else { return nil }
    let gap = contact(p)
    let tight = (gap ?? 1) < 0.34 || (grip(p, pinch: false, strict: true) == true && gap != nil)
    if var c = caught {
      let d = w - c.wrist
      let k = m - c.middle
      let dx = d.x / c.span
      if abs(dx) < 0.50 && abs(d.y) < 0.55 * c.span && tight && t - c.last < 0.10 {
        c.curled = grip(p, pinch: false, strict: true) == true
        c.last = t
        c.samples += 1
        c.wrist = c.wrist * 0.80 + w * 0.20
        c.middle = c.middle * 0.80 + m * 0.20
        c.span = c.span * 0.80 + s * 0.20
        caught = c
        return nil
      }
      if c.samples >= 4, c.last - c.since >= 0.09, abs(dx) >= 0.30,
        abs(d.x) > 1.6 * abs(d.y), k.x * d.x > 0, (0.55...1.55).contains(s / c.span)
      {
        if c.departure * dx < 0 {
          caught = nil
          return nil
        }
        let extended = [8, 12, 16, 20].filter { i in
          p[i].map { ($0 - w).length > s * (c.curled ? 1.34 : 1.77) } ?? false
        }.count
        // A foreshortened thumb may be close to the index even after all
        // four fingers extend. Require a measured fast peak and slight recoil.
        let fan =
          c.samples >= 6 && extended == 4 && !c.curled && abs(dx) > 2.5
          && abs(c.departure) > 3 && abs(dx) < abs(c.departure)
          && t - c.peakAt < 0.10 && abs(d.y) < 0.65 * c.span
          && [8, 12, 16, 20].allSatisfy { i in
            p[i].map { ($0 - w).length > 1.82 * s } ?? false
          }
        if let gap,
          (fan && gap > 0.43) || (gap > 0.72 && !c.curled)
            || (gap > 0.54 && extended >= 2 && abs(dx) > 1.4)
        {
          caught = nil
          let peakRate = c.peakAt > c.last ? abs(c.departure) / max(0.05, c.peakAt - c.last) : 0
          guard abs(dx) >= 2.35, abs(k.x) > 2.0 * c.span, (k - d).length < 1.25 * c.span,
            max(abs(dx) / (t - c.last), peakRate) > 7.8, abs(c.departure) > 0.30
          else { return nil }
          return (d * 0.75 + k * 0.25) * (330 / c.span / (t - c.last))
        }
        if abs(dx) > abs(c.departure) {
          c.departure = dx
          c.peakAt = t
        }
        caught = c
        return nil
      }
      if !tight && (gap ?? 0) < 0.70 { return nil }
    }
    caught = tight ? Catch(wrist: w, middle: m, span: s, since: t, last: t) : nil
    return nil
  }
  private var suppressReturnStroke = false
  mutating func read(
    _ hands: [Joints], time t: Double, gain: Double = 1, backup: [Joints] = [],
    windowThrows: Bool = false, backupAge: Double = 0
  ) -> [Action] {
    singleZoomStep = nil
    zoomEvidence = ""
    if hands.isEmpty && continuousFan { zoomLoss = t }
    let oldGap = priorGap
    let afterRelease = t - releasedAt < 0.55
    var suppress = suppressReturnStroke
    let result = recognize(hands, time: t, gain: gain, backup: backup,
      windowThrows: windowThrows, backupAge: backupAge)
    // A sideways hand closing into a grab can look like a scroll. Mute
    // only that stroke, preserving recognition history for the next toss.
    guard windowThrows && !canvas else { suppressReturnStroke = false; return result }
    var accepted = [Action]()
    for event in result {
      if case .begin(let pose) = event {
        suppress = false
        if pose == .two, let oldGap, let p = hands.first(where: { $0.count == 21 && raised($0) }),
          let tip = p[8], let wrist = p[0], let gap = contact(p),
          gap < 0.70, oldGap - gap > 0.03, abs(tip.x - wrist.x) > 0.94 * palmSpan(p),
          afterRelease || (p[20].map { (tip - $0).length < 0.60 * palmSpan(p) } ?? false)
        { suppress = true }
      }
      if !suppress { accepted.append(event) }
      if event == .end { suppress = false }
    }
    suppressReturnStroke = suppress
    return accepted
  }
  private mutating func recognize(
    _ hands: [Joints], time t: Double, gain: Double = 1, backup: [Joints] = [],
    windowThrows: Bool = false, backupAge: Double = 0
  ) -> [Action] {
    pauseReason = ""
    blockedEnd = ""
    var hands = hands
    if windowThrows || canvas, hands.count == 2,
      hands.allSatisfy({ $0.count == 21 && $0[9] != nil })
    {
      let upper = hands[0][9]!.y < hands[1][9]!.y ? 0 : 1
      let a = hands[upper]
      let b = hands[1 - upper]
      let unit = max(palmSpan(a), palmSpan(b))
      if unit >= 32 && raised(a) && b[9]!.y - a[9]!.y > 3.0 * unit {
        let low = b[9]!
        // Preserve a known desk hand through a ten-frame camera gap only
        // during a window drag. A raised second hand can be a new gesture.
        let recovering = !canvas && active == .fist && blindFrames >= 9 && !raised(b)
        if let rest = deskHand,
          t - rest.last < (recovering && rest.last - rest.start >= 0.32 ? 0.38 : 0.35),
          (rest.point - low).length < ((b[0] == nil) ? 0.16 : 0.42) * unit
        {
          deskHand = (rest.point, rest.start, t)
          if t - rest.start > 0.32 && pair == nil && pairTime < 0
            && (!canvas || holdZoom.ready || holdZoom.repeating)
          {
            hands = [a]
          }
        } else {
          deskHand = (low, t, t)
        }
      }
    }
    if windowThrows && !canvas || holdZoom.ready || holdZoom.repeating, let rest = deskHand,
      t - rest.last < 0.65,
      rest.last - rest.start >= 0.32, pair == nil, pairTime < 0
    {
      hands.removeAll { hand in
        guard hand.count == 21, let m = hand[9] else { return false }
        return (m - rest.point).length < 0.55 * max(42, palmSpan(hand))
      }
    }
    // A lower, open hand can satisfy raised() even while resting. Check it
    // before the pair guard cancels the upper hand's gather. Never mask a
    // pinch or change hands during an existing pair, drag or release.
    if canvas && continuousFan && active == nil && pair == nil && pairTime < 0,
      t - confirmedPair > 4.8, hands.count == 2,
      hands.allSatisfy({ $0.count == 21 && raised($0) }) {
      let top = hands[0][9]!.y < hands[1][9]!.y ? 0 : 1
      let high = hands[top], low = hands[1-top]
      let scale = max(palmSpan(high), palmSpan(low))
      let point = low[9]!
      if scale >= 32, point.y - high[9]!.y > 1.20 * scale, (contact(low) ?? 0) > 0.90 {
        if let seen = idlePartner, t > seen.last, t - seen.last < 0.12,
          (point - seen.point).length < 0.18 * scale {
          idlePartner = (seen.point, seen.start, t)
          if t - seen.start >= 0.16 {
            hands = [high]
            pairSeen = -1
            pairGuard = -1
            possiblePairUntil = -1
            zoomEvidence = "restFiltered"
          }
        } else { idlePartner = (point, t, t) }
      } else { idlePartner = nil }
    } else { idlePartner = nil }
    let observedPartner = idlePartner
    defer { idlePartner = observedPartner }
    // A long two-camera gap invalidates pre-gap launch velocity.
    if blindFrames >= 8 && t - palmTime > 0.285 && active == .fist {
      caught = nil
      verticalGrip = nil
      movingGrip = nil
      secondaryThrow = SecondaryThrow()
    }
    let eligible =
      windowThrows && !canvas && (active == nil || active == .fist)
      && t > pairGuard && t > neutralUntil
    if !eligible { caught = nil }
    // A held thumb/index pinch can still look like a pointing finger.
    // Require a stationary grip before letting it end an index scroll.
    let trackingVertical =
      windowThrows && !canvas && t > pairGuard
      && (eligible || active == .two || verticalGrip != nil)
    // A stationary grip and a moving grip have different launch origins.
    // Prefer the stable anchor and consume at most one release.
    var steady = trackingVertical ? verticalGrip : nil
    var moving = trackingVertical ? movingGrip : nil
    let stationaryThrow =
      trackingVertical ? verticalThrow(hands, t, backup: backup, grip: &steady, moving: false) : nil
    let movingThrow =
      trackingVertical ? verticalThrow(hands, t, backup: backup, grip: &moving, moving: true) : nil
    verticalGrip = steady
    movingGrip = moving
    let vertical = stationaryThrow ?? movingThrow
    if active == .two, let held = verticalGrip, held.last == t, held.samples >= 5,
      held.last - held.since >= 0.13, held.initialGap < 0.15
    {
      let savedDesk = deskHand
      _ = reset()
      deskHand = savedDesk
      verticalGrip = held
      movingGrip = moving
      neutralUntil = t + 0.20
      didRelease = true
      return [.end]
    }
    let side = checkSide(hands, backup, time: t, age: backupAge, eligible: eligible)
    var anchor = caught
    let primary = vertical ?? (eligible ? observeThrow(hands, at: t, grip: &anchor) : nil)
    let velocity = active == .two ? nil : primary ?? side
    caught = anchor
    let priorVertical = verticalGrip
    let priorCatch = caught
    let priorSide = secondaryThrow
    let priorRest = sideRest
    let priorDesk = deskHand
    let dragging = active == .fist
    let usedBackup = auxiliaryMoves
    let events = process(hands, time: t, gain: gain, backup: backup, backupAge: backupAge)
    if eligible && events.isEmpty && !didRelease && hands.isEmpty {
      secondaryThrow = priorSide
    }
    sideRest = priorRest
    deskHand = priorDesk
    measuredThrow = nil
    if events.contains(.begin(.two)) || events.contains(.begin(.pinch)) {
      caught = nil
      verticalGrip = nil
      movingGrip = nil
      return events
    }
    // The throw recognizer measures raw primary landmarks independently
    // of the drag integrator. A second visible opening can confirm a
    // release. Only a separately verified secondary trajectory can supply its own speed.
    let other = backup.count == 1 ? backup : backup.filter(raised)
    let pairedOpening =
      dragging && velocity != nil && other.count == 1
      && other[0].count == 21 && (contact(other[0]) ?? 0) > 0.49
      && t - backupMatch < 0.20 && hands.count == 1
    // Finger extension at the end of a fast sweep can produce one last
    // drag update on the same frame as the independently measured opening.
    let extendedRelease =
      velocity != nil && hands.count == 1
      && hands.allSatisfy { p in
        guard p.count == 21, let w = p[0], let i = p[8], let m = p[12] else { return false }
        return min((i - w).length, (m - w).length) > 1.90 * palmSpan(p)
      }
    // A lagging camera may still show the preceding closed grip. A
    // complete vertical trajectory is measured entirely in the primary
    // image, independently of assisted steps or the desktop velocity.
    let primaryRelease =
      vertical != nil && dragging && hands.count == 1
      && hands[0].count == 21 && (contact(hands[0]) ?? 0) > 0.49
      && other.count <= 1
    if let velocity,
      (!usedBackup && !auxiliaryMoves) || pairedOpening || primaryRelease
        || (primary == nil && side != nil),
      events.isEmpty || events == [.end]
        || (dragging && (vertical != nil || extendedRelease)
          && events.allSatisfy {
            if case .move = $0 { return true }
            return false
          })
    {
      _ = reset()
      canFling = true
      didRelease = true
      measuredThrow = velocity
      neutralUntil = t + 0.32
      return dragging ? [.end] : [.begin(.fist), .end]
    }
    // Only aggregate evidence is exposed. Keep these separate from
    // intended throws, which cannot be inferred from a stopped drag.
    if dragging && events.contains(.end) && !canFling {
      if !didRelease {
        blockedEnd = "trackEnded"
      } else if hands.count != 1 {
        blockedEnd = "handCount"
      } else if usedBackup {
        blockedEnd = "assisted"
      } else if hands[0].count != 21 || contact(hands[0]) == nil {
        blockedEnd = "hiddenContact"
      } else {
        blockedEnd = "guardedOpening"
      }
    }
    // A timed-out drag sends end immediately. Keep only a measured,
    // high-speed departure briefly while waiting for the fingers to reappear.
    if !didRelease && !usedBackup {
      if !events.contains(.end) {
        caught = priorCatch
        verticalGrip = priorVertical
        movingGrip = moving
      } else if let c = priorCatch, abs(c.departure) > 2.5, t - c.last < 0.34,
        hands.allSatisfy({ $0.count == 21 && contact($0) == nil })
      {
        caught = c
      }
    }
    return events
  }
  private mutating func process(
    _ hands: [Joints], time t: Double, gain: Double, backup: [Joints], backupAge: Double
  )
    -> [Action]
  {
    zoomPixels = 0
    assisted = false
    canFling = false
    bridged = false
    releaseTravel = nil
    backupMoved = false
    wristMoved = false
    if active == .fist && !dragReference.isEmpty {
      return follow(hands, backup, t, gain, backupAge)
    }
    didRelease = false
    if flatActive || (active == nil && pair == nil && pairTime < 0) {
      if let flat = horizontalPalm(hands, at: t, gain: gain) {
        prior = t
        return flat
      }
    } else {
      flatTrail = []
    }
    let actions = recognize(hands, time: t, gain: gain, backup: canvas && backupAge > 0.055 ? [] : backup, skew: backupAge)
    if actions.contains(.begin(.fist)), selected.count == 21, let w = selected[0] {
      recentPalm = selected
      palmTime = t
      lastOutputAt = t
      outputPalm = selected
      lastDirection = motion == .fist ? w - pos : .zero
      dragReference = selected
      dragSpan = palmSpan(selected)
      previousWrist = w
      confirmedAt = t
      uncertain = false
      blindFrames = 0
      if case .move(let offset) = actions.last { dragOutput = offset } else { dragOutput = .zero }
      dragOrigin = motion == .fist ? (w - pos) * (330 * gain / unit) : dragOutput
      if let aux = auxiliary(backup, pinch: motion == .fist) {
        backupMatch = t
        backupWrist = aux[0]
        backupAt = t
      }
    }
    return actions
  }
  private mutating func recognize(
    _ hands: [Joints], time t: Double, gain: Double = 1, backup: [Joints], skew: Double
  ) -> [Action] {
    didRelease = false
    if prior > 0 && (t <= prior || t - prior > 0.20) { return reset() }
    prior = t
    label = ""
    let valid = hands.filter { $0.count == 21 }
    // A visible hand with an incomplete palm provides no stable pose.
    // Preserve a pending hold under the same cap as a missing frame.
    let partialPalm = valid.count == 1 && holdZoom.direction != 0
      && active == nil && pending.isEmpty && pair == nil
      && (valid[0][0] == nil || valid[0][9] == nil)
    if canvas && partialPalm {
      holdZoom.missing(at: t)
      return []
    }
    guard !valid.isEmpty else {
      // Retain only a stationary one-hand hold. No motion, fling or
      // zoom can be emitted until a visible, matching hand returns.
      let series = fans
      var saved = holdZoom
      let idle = active == nil && pair == nil && pending.isEmpty
      let events = reset()
      if idle {
        fans = series
        saved.missing(at: t)
        holdZoom = saved
      }
      return events
    }
    let up = valid.filter(raised).sorted { ($0[9]?.x ?? 0) < ($1[9]?.x ?? 0) }
    if up.count == 2, let a = up[0][9], let b = up[1][9], let w = up[0][0], let v = up[1][0] {
      // A single open frame on a fast return ends contact, but cannot
      // unlock the opposite direction immediately after measured travel.
      let bothOpen = up.allSatisfy({ (contact($0) ?? 0) > 0.88 })
      let rapidReset = canvas && t - pairMotionAt < 0.24
      if bothOpen && rapidReset { zoomEvidence = "resetGuard" }
      if t - pairSeen > 0.68 || (bothOpen && !rapidReset) {
        if zoomDirection != 0 { zoomEvidence = t - pairSeen > 0.68 ? "pairGap" : "bothOpen" }
        zoomDirection = 0
      }
      fans = FanSeries()
      pairSeen = t
      let span = ((w - a).length + (v - b).length) * 0.42
      guard span >= 32, (a - b).length > profile.separation * span else { return reset() }
      holdZoom = HoldZoom()
      pairGuard = t + 0.32
      possiblePairUntil = t + 0.95
      // Zoom is held only while both hands are pinched. Relaxing either
      // hand discards the distance anchor even if both wrists remain visible.
      let limit = pair == nil ? (canvas ? 0.47 : profile.pinch) : (canvas ? 0.73 : 0.57)
      let gaps = up.map(contact)
      // A visible opposing pinch plus curled fingers can confirm the
      // gesture through brief tip occlusion. Continue only measured travel.
      let backupGaps = backup.filter(raised).compactMap(contact)
      let backupPinches = backupGaps.count == 2 && backupGaps.allSatisfy { $0 < 0.4 }
      // During an established stroke the second view may see both
      // contacts when neither thumb is visible head on. Apply the same
      // hysteresis as an ongoing pinch, bounded by recent primary evidence.
      let known = gaps.compactMap { $0 }
      func folded(_ minimum: Int) -> Bool {
        up.allSatisfy { hand in
          guard let w = hand[0] else { return false }
          let lengths = [12,16,20].compactMap { i in hand[i].map { ($0 - w).length / palmSpan(hand) } }
          return lengths.count >= minimum && lengths.allSatisfy { $0 < 2.1 }
        }
      }
      let corroborated = skew <= 0.025 && zoomDirection != 0 && gaps.contains(nil)
        && backupGaps.count == 2 && backupGaps.contains { $0 < 0.40 }
        && backupGaps.allSatisfy { $0 < 0.57 } && folded(1)
      let supported =
        canvas && pair != nil && t - pairTime < 0.11 && gaps.contains(nil)
        && (corroborated || backupPinches || (up.allSatisfy { $0[8] != nil } && known.count == 1))
        && known.allSatisfy({ $0 < 0.42 })
        && (corroborated || (backupPinches && t - lastStep < 0.10 && zoomDirection != 0
          && known.count == 1 && folded(2)) || up.allSatisfy { hand in
          guard let wrist = hand[0] else { return false }
          let reach = [8, 12, 16, 20].compactMap { i in
            hand[i].map { ($0 - wrist).length / palmSpan(hand) }
          }
          return reach.filter { $0 < 1.62 }.count >= 2 && !reach.contains { $0 > 2.1 }
        })
      if supported && (backupPinches || corroborated) { assisted = true; zoomEvidence = "backupPinch" }
      // Never invent travel while either pinch is hidden. Keep a short
      // grace period for a partial reading and track only the visible knuckles.
      if canvas, !supported, pair != nil, t - pairTime < 0.110,
        gaps.contains(nil), gaps.compactMap({ $0 }).allSatisfy({ $0 < 0.57 })
      {
        pair = (a, b, span)
        reverseAnchor = nil
        stationaryPair = nil
        zoomBalance = 0
        zoomEvidence = gaps.allSatisfy({ $0 == nil }) ? "bothUnknown"
          : backupPinches ? "uncertainShape" : "unconfirmedPinch"
        switchUntil = -1
        label = "Zoom paused"
        return []
      }
      guard let left = gaps[0] ?? (supported ? 0.46 : nil),
        let right = gaps[1] ?? (supported ? 0.46 : nil), left < limit, right < limit,
        !canvas || supported || min(left, right) < 0.43
      else {
        if pair != nil || active != nil { return finish(t, up[0]) }
        return reset()
      }
      exitPoint = nil
      if !supported { pairTime = t; confirmedPair = t }
      selected = up[0]
      label = "Two-hand zoom"
      lastPalm = nil
      var events: [Action] = active == nil ? [] : [.end]
      _ = base.reset()
      pending = []
      motion = nil
      trail = []
      pointing = 0
      guard let (l, r, s) = pair else {
        pair = (a, b, span)
        return events
      }
      let distance = (a - b).length
      if let x = up[0][8], let y = up[1][8], (x - y).length < 1.22 * span {
        pair = (a, b, span)
        zoomBalance = 0
        return events
      }
      let delta = (distance - (l - r).length) / s
      guard (0.58...1.7).contains(span / s) else { return reset() }
      let direction = delta > 0 ? 1.0 : -1.0
      if canvas || appFan {
        if supported { stationaryPair = nil; switchUntil = -1; reverseAnchor = nil }
        else if let rest = stationaryPair, (a - rest.0).length < 0.13 * s, (b - rest.1).length < 0.13 * s
        {
          if t - rest.2 >= 0.43 { switchUntil = t + 0.29 }
        } else {
          stationaryPair = (a, b, t)
        }
      }
      // Keep a fast return stroke silent. A deliberate pause followed by
      // sustained opposing motion with both pinches closed changes direction.
      if !supported && (canvas || appFan) && t < switchUntil && zoomDirection * direction < 0 && t - lastStep > 0.18
        && lastStep >= 0,
        max(left, right) < 0.40
      {
        let start = reverseAnchor ?? (l, r, t)
        reverseAnchor = start
        if t - start.2 >= 0.030 && t - start.2 < 0.32 && (start.0.x - a.x) * direction > 0.14 * s
          && (b.x - start.1.x) * direction > 0.14 * s
          && (distance - (start.0 - start.1).length) * direction > 0.48 * s
        {
          switchUntil = -1
          stationaryPair = nil
          zoomDirection = direction
          pairMotionAt = t
          zoomEvidence = "heldTurn"
          reverseAnchor = nil
          pair = (a, b, span)
          lastStep = t
          zoomBalance = 0
          if canvas {
            zoomPixels = consumeZoom(
              Self.spacingPixels(from: (start.0 - start.1).length, to: distance))
          }
          return events + [.begin(.pinch), .zoom(direction > 0 ? 1 : -1), .end]
        }
        if t - start.2 >= 0.32 { reverseAnchor = nil }
      } else if abs(delta) > 0.055 {
        reverseAnchor = nil
      }
      // A return to the starting separation re-arms the next stroke.

      if canvas && abs(zoomBalance) > 0 {
        if supported || t - lastStep > 0.16 || delta * (zoomBalance > 0 ? 1.0 : -1.0) < -0.08 {
          zoomBalance = 0
        } else if abs(delta) < 0.075 {
          zoomPixels = consumeZoom(0)
          if abs(zoomPixels) >= 1 {
            return events + [.begin(.pinch), .zoom(zoomPixels > 0 ? 1 : -1), .end]
          }
        }
      }
      if zoomDirection * direction < 0 {
        if abs(delta) > 0.23 { zoomEvidence = "returnBlocked" }
        pair = (a, b, span)
        return events
      }
      // A new stroke needs two moving hands. Once confirmed, small changes
      // can follow the fingertips, without emitting on a resting pinch.
      if supported && (zoomDirection == 0 || t - lastStep > (corroborated ? 0.10 : 0.14)) {
        pair = (a, b, span)
        return events
      }
      let tracking = canvas && t - lastStep < 0.15 && direction == zoomDirection
      let threshold = canvas ? (tracking ? 0.075 : 0.23) : profile.zoomStep * 0.56
      let each = canvas ? (tracking ? 0.006 : 0.048) : 0.08
      if abs(delta) > threshold && (l.x - a.x) * direction > each * s
        && (b.x - r.x) * direction > each * s && t - lastStep >= (canvas ? 0.024 : 0.085)
      {
        if canvas {
          let measured = Self.spacingPixels(from: (l - r).length, to: distance)
          zoomPixels = consumeZoom(measured)
        }
        events += [.begin(.pinch), .zoom(delta > 0 ? 1 : -1), .end]
        pair = (a, b, span)
        stationaryPair = nil
        switchUntil = -1
        zoomDirection = direction
        pairMotionAt = t
        lastStep = t
      }
      return events
    }
    if pair != nil || pairTime >= 0 {
      if let hand = up.first, let gap = contact(hand), gap > 0.52, let w = hand[0], let m = hand[9],
        let tip = hand[12], (tip - w).length > 1.42 * (m - w).length
      {
        return finish(t, hand)
      }
      // Reacquisition must never apply motion measured across a missing hand.
      pair = nil
      zoomBalance = 0
      reverseAnchor = nil
      // A positive pointing stroke can leave zoom early. One missing wrist alone cannot.
      if up.count == 1, let p = up.first, let w = p[0], let m = p[9], let tip = p[8],
        let thumb = p[4], let mid = p[12], let i = p[5], let l = p[17]
      {
        let span = max((w - m).length * 0.84, (i - l).length)
        let reach = (tip - w).length
        if span >= 32, reach > profile.extensionMin * span, reach < 2.7 * span,
          (mid - w).length < profile.middleMax * span, (tip - mid).length > 0.65 * span,
          (thumb - tip).length < 3 * span
        {
          if let (first, origin, s, stamp) = exitPoint, t - stamp < 0.135,
            (w - origin).length < 0.7 * s
          {
            let d = tip - first
            if t - stamp >= 0.023, (thumb - tip).length > profile.fingerGap * span,
              abs(d.y) > profile.stroke * s, abs(d.y) > 1.12 * abs(d.x),
              abs(w.x - origin.x) < 0.14 * s, abs(d.y) < 1.7 * s
            {
              _ = reset()
              pairGuard = -1  // An observed index stroke has ended two-hand mode.
              prior = t
              selected = p
              lastPalm = m
              pos = first
              unit = s
              fingerAt = t
              return begin(.two, tip, t, gain)
            }
          } else {
            exitPoint = (tip, w, span, t)
          }
        } else {
          exitPoint = nil
        }
      } else {
        exitPoint = nil
      }
      // An ambiguous hand still waits through a short tracking gap.
      if t - pairTime < 0.30 {
        label = "Two-hand zoom"
        return []
      }
      return finish(t, up.first ?? valid[0])
    }
    // Only extend the sweep lock when Vision still sees a second, incomplete hand.
    if t < possiblePairUntil && valid.count > 1 {
      pairGuard = max(pairGuard, t + 0.12)
      if up.isEmpty { return reset() }
    }
    let p: Joints
    if valid.count == 1 {
      p = valid[0]
    } else if let x = up.first {
      p = x
    } else if motion == .fist,
      let x = valid.first(where: { j in
        (j[0] ?? j[9]).map { ($0 - previousWrist).length < unit * 2.05 } ?? false
      })
    {
      p = x
    } else if let lastPalm,
      let x = valid.first(where: { j in (j[9] ?? j[0]).map { ($0 - lastPalm).length < 195 } ?? false
      })
    {
      p = x
    } else {
      return reset()
    }
    if motion != .fist, let m = p[9], let lastPalm, (m - lastPalm).length > 240 { return reset() }
    selected = p
    lastPalm = p[9] ?? lastPalm
    return single(p, valid, time: t, gain: gain, backup: backup)
  }
  private mutating func single(_ p: Joints, _ valid: [Joints], time t: Double, gain: Double, backup: [Joints])
    -> [Action]
  {
    var releasedScroll: [Action] = []
    if let pose = base.active {
      holdZoom = HoldZoom()
      let e = standard(p, t, gain)
      if pose == .fist && e == [.end] { return e + finish(t, p) }
      guard pose == .two && e == [.end] else { return e }
      releasedScroll = e
    }
    func distance(_ i: Int, _ j: Int) -> Double? {
      guard let a = p[i], let b = p[j] else { return nil }
      return (a - b).length
    }
    let span = max((distance(0, 9) ?? 0) * 0.84, distance(5, 17) ?? 0)
    func ratio(_ i: Int, _ j: Int) -> Double { (distance(i, j) ?? 9999) / max(1, span) }
    if let wrist = p[0], let old = recentWrist, span >= 32,
      abs(wrist.x - old.x) > profile.lateral * span,
      abs(wrist.x - old.x) > abs(wrist.y - old.y)
    {
      lateralUntil = t + profile.cooldown
    }
    recentWrist = p[0]
    let gap = ratio(4, 8)
    let reach = ratio(0, 8)
    let middle = ratio(0, 12)
    // Only a confirmed pinch pair requires the full lock when both views
    // now agree on one raised hand. Keep the short switch guard regardless.
    if continuousFan, t > pairGuard, pairSeen >= 0, t - pairSeen <= 4.8,
      t - confirmedPair > 4.8, valid.count == 1, raised(p),
      backup.filter(raised).count == 1 {
      pairSeen = -1
      zoomEvidence = "singleConfirmed"
    }
    if canvas || appFan, motion == nil, pair == nil, t > pairGuard, t >= neutralUntil,
      !(continuousFan || appFan) || t - releasedAt > 0.62,
      (pairSeen < 0 || t - pairSeen > 4.8), raised(p), let wrist = p[0], span >= 32 {
      let width = ratio(8, 20)
      let long = (1.46...2.5).contains(middle) && (1.45...2.5).contains(reach)
      // A gathered thumb is often occluded. Require tightly clustered
      // extended fingers and a visible thumb joint to qualify that hold.
      let clustered = p[4] == nil && ratio(3, 8) < 0.57 && width < 0.43
        && ratio(8, 12) < 0.31 && ratio(8, 16) < 0.39
      // Both thumb landmarks may disappear in a face-on gather. Require
      // independent finger convergence, never substitute camera coordinates.
      let missing = continuousFan && p[4] == nil && p[3] == nil && long
        && ratio(8,12) < 0.26 && ratio(8,16) < 0.32 && width < 0.41
      let witnesses = missing ? backup.filter(raised) : []
      let witness = witnesses.count == 1 ? contact(witnesses[0]) : nil
      // Require slight flexion before a thumb-less onset. A flat swipe
      // can also project four extended fingertips into a tight cluster.
      let closedTips = missing && (fanReady || (middle < 1.90 && reach < 1.90))
        && witnesses.count <= 1 && (witness.map { $0 < 0.32 } ?? true)
      if closedTips {
        if witness != nil { assisted = true }
        zoomEvidence = witness == nil ? "tipCluster" : "backupGather"
      }
      let gathered = closedTips || (long && width < 0.56 && (gap < 0.34 || clustered) && ratio(8, 12) < 0.39)
      let wide = long && (0.90...2.0).contains(width) && (1.02...2.8).contains(gap) && middle > 1.78
      if middle < 1.35 && middle > 0.2 { fans = FanSeries() }
      // Suppress rearming from a reset after a dropout, never suppress
      // ordinary non-zoom actions or change an established direction.
      let returning = continuousFan && !fanReady && t - zoomLoss < 0.55 && t - lastFanTime < 1
        && ((lastFanSign == 1 && wide) || (lastFanSign == -1 && gathered))
      let wasPreparing = fans.preparing
      let result = fans.sample(returning ? 0 : gathered ? 1 : wide ? -1 : 0, wrist: wrist, span: span, time: t)
      var amount = 0.0
      if continuousFan, result != nil {
        amount = fans.travel.measure(clustered || closedTips ? ratio(8, 12) : long ? gap : .nan, direction: fans.direction, time: t,
          rearmed: fans.started && !wasPreparing && fans.preparing)
      }
      if let step = result, fans.started || amount != 0 {
        holdZoom = HoldZoom()
        trail = []
        closedFrames = 0
        pointing = 0
        lastX = nil
        lastY = nil
        let pixels = continuousFan ? amount : Double(step) * 48
        guard pixels != 0 else { label = "Zoom ready"; return [] }
        lastFanSign = pixels > 0 ? 1 : -1
        lastFanTime = t
        singleZoomStep = step
        zoomPixels = pixels
        label = pixels > 0 ? "Zoom in" : "Zoom out"
        return [.begin(.pinch), .zoom(pixels > 0 ? 1 : -1), .end]
      }
      if long, width < 0.64, let y = lastY, y - wrist.y > 0.155 * span,
        abs(wrist.x - (lastX ?? wrist.x)) < 0.85 * (y - wrist.y) {
        trail = []
        lastY = wrist.y
        lastX = wrist.x
        return []
      }
    } else { fans = FanSeries() }
    let closingPinch = (priorGap ?? gap) - gap > 0.42 && gap < 0.75 && reach < 1.85
    priorGap = gap < 3 ? gap : nil
    // A curled middle finger also occurs during thumb/index zoom.
    // Only reserve it after visible contact or a deliberate hold.
    let precisionPinch =
      gap < 0.30 && ratio(8, 20) < (holdZoom.holdingContact ? 1.16 : 1.10) && reach > 1.2
      && reach < 2.1 && middle > 0.48
    let isPoint =
      !closingPinch && span >= 32 && reach > profile.extensionMin && reach < 2.7
      && middle < profile.middleMax
      && ratio(8, 12) > 0.65
    let closed =
      raised(p) && span >= 32 && gap < profile.pinch && reach > 1.06 && reach < 2.05
      && middle > 0.58
      && middle < 2.1
    // Reuse a visible closing pinch when the previous stroke ends on this frame.
    if !releasedScroll.isEmpty || (motion == .two && !isPoint && closed) {
      let events = releasedScroll.isEmpty ? reset() : releasedScroll
      didRelease = true
      canFling = !closed && p[4] != nil && p[8] != nil && valid.filter(raised).count < 2
      neutralUntil = t + 0.20
      if closed, let w = p[0], let m = p[9] {
        prior = t
        selected = p
        lastPalm = m
        lastY = w.y
        lastX = w.x
        lastClosed = t
        heldSince = t
        closedFrames = 1
        trail = [(w, span, t, m)]
      }
      return events
    }
    if motion == .two {
      guard isPoint, let tip = p[8], raised(p) else {
        if t - fingerAt < 0.065 && p[12] == nil && p[8] != nil { return [] }
        let result = finish(t, p)
        canFling = p[4] != nil && p[8] != nil && p[12] != nil && valid.filter(raised).count < 2
        return result
      }
      fingerAt = t
      return move(tip, t, gain)
    }
    if t < neutralUntil && !closed && !isPoint {
      pointing = 0
      trail = []
      closedFrames = 0
      lastX = nil
      lastY = nil
      return []
    }
    let widePinch =
      gap > 1.55 && gap < 2.65 && reach > 1.5 && middle < 1.30
      && ratio(4, 9) > 0.92 && ratio(8, 20) < 1.33
    if t >= neutralUntil, t > pairGuard, raised(p), let w = p[0], span >= 32,
      widePinch || !isPoint || precisionPinch || holdZoom.ready || holdZoom.repeating
        || (holdZoom.direction != 0 && p[4] == nil)
    {
      let width = p[20] != nil ? ratio(8, 20) : ratio(8, 16) * 1.25
      let visible = p[4] != nil && p[8] != nil && p[12] != nil && (p[20] != nil || p[16] != nil)
      let gathered =
        visible
        && (precisionPinch
          || (gap < 0.43 && width < 1.02 && middle > 0.75 && reach > 0.93 && reach < 2.1))
      let spread =
        visible && gap > (holdZoom.ready ? 0.91 : 1.04) && gap < 3
        && (widePinch || (width > 0.90 && reach > 1.48 && middle > 1.48)
          || ((holdZoom.ready || holdZoom.repeating) && gap > 1.34 && reach > 1.42))
      if spread && gap > 1.20 && width > 1.0 && reach > 1.72 && middle > 1.72 { spreadSeen = t }
      if let step = holdZoom.read(
        wrist: w, span: span, shape: gathered ? 1 : (spread ? -1 : 0), time: t,
        gap: canvas && visible && gap < 2.6 && (!isPoint || gap > 1.32 || holdZoom.repeating)
          ? gap : nil, visible: visible, fingerOnly: middle < 1.40, canvasRepeat: canvas)
      {
        let amount = holdZoom.pixels
        if !holdZoom.ready {
          let completed = holdZoom
          _ = reset()
          holdZoom = completed
          neutralUntil = t
        }
        singleZoomStep = holdZoom.ready ? 0 : step
        if canvas { zoomPixels = amount }
        selected = p
        label = step > 0 ? "Zoom in" : "Zoom out"
        return [.begin(.pinch), .zoom(step), .end]
      }
      if holdZoom.ready {
        label = "Zoom ready"
        if !closed || isPoint {
          pointing = 0
          return []
        }
      }
      if holdZoom.direction != 0 && isPoint && p[4] == nil { return [] }
      if holdZoom.repeating && isPoint { return [] }
    } else {
      holdZoom = HoldZoom()
    }
    if isPoint && t - releasedAt < 0.245 {
      pointing = 0
      return []
    }
    if isPoint, let tip = p[8], let wrist = p[0] {
      fingerAt = t
      if pointing == 0 || t < lateralUntil {
        pointWrist = wrist
        pos = tip
        unit = span
      }
      pointing += 1
      let travel = tip - pos
      if abs(wrist.x - pointWrist.x) > 0.32 * unit
        && abs(wrist.x - pointWrist.x) > abs(travel.y) * 0.50
      {
        pointing = 0
        return []
      }
      // A returning arm can look like a pointing finger. Require independent finger motion.
      let bend = travel.y - (wrist.y - pointWrist.y)
      let vertical =
        abs(wrist.x - pointWrist.x) < 0.09 * unit && abs(travel.x) < 0.10 * unit
        && abs(wrist.y - pointWrist.y) < 0.35 * unit
      let finger =
        bend * travel.y > 0 && abs(bend) > profile.bend * unit
        && abs(wrist.x - pointWrist.x) < profile.wrist * unit
      if pointing >= 2 && t > lateralUntil && gap > profile.fingerGap && gap < 3
        && (finger || vertical)
        && abs(travel.y) > profile.stroke * unit && abs(travel.y) > abs(travel.x) * 1.12
      {
        return begin(.two, tip, t, gain)
      }
      return []
    }
    pointing = 0
    if let measured = contact(p), measured >= 0.52 {
      trail = []
      closedFrames = 0
      lastClosed = -1
    }
    if closed {
      if t - lastClosed >= 0.09 { heldSince = t }
      closedFrames = (t - lastClosed < 0.09) ? closedFrames + 1 : 1
      lastClosed = t
    }
    trail.removeAll { t - $0.2 > 0.18 }
    if let w = p[0] {
      let speed = w.x - (lastX ?? w.x)
      let vy = w.y - (lastY ?? w.y)
      lastY = w.y
      lastX = w.x
      if let (a, s, startTime, knuckle) = trail.first, let m = p[9] ?? midpoint(p) {
        let d = w - a
        // Discard setup travel as a hand approaches or recedes from the
        // camera. Keep the newest pose for an immediate start on settling.
        if closed, abs(d.y) > 0.55 * abs(d.x), !(0.89...1.13).contains(span / s),
          t - startTime > 0.075
        {
          trail = [(w, span, t, m)]
          return []
        }
        let horizontal =
          (m.x - knuckle.x) * d.x > 0 && abs(m.x - knuckle.x) > profile.knuckle * s
          && speed * d.x > 0 && abs(speed) > s * profile.speed && abs(d.x) > s * profile.stride
          && abs(d.x) > abs(d.y) * 0.68
        let vertical =
          closed && (t - heldSince >= 0.28 || (gap < 0.24 && reach < 1.7 && abs(d.y) < s * 0.86))
          && (0.82...1.22).contains(span / s) && abs(d.y) > s * 0.32
          && abs(d.y) >= abs(d.x)
          && (m.y - knuckle.y) * d.y > 0 && abs(m.y - knuckle.y) > 0.24 * s && vy * d.y > 0
          && abs(vy) > s * profile.speed
        // A slow correction requires both wrist and knuckle to drift together
        // over several measured, closed frames. Don't amplify an isolated twitch.
        let fine =
          t > possiblePairUntil && closed && t - heldSince >= 0.48 && gap < 0.22
          && t - startTime >= 0.12 && (0.93...1.07).contains(span / s) && d.length > 0.135 * s
          && d.length < 0.29 * s && ((m - knuckle) - d).length < 0.055 * s
          && (m - knuckle).length > 0.12 * s && trail.count >= 4
          && trail.dropFirst().allSatisfy { sample in
            let progress = sample.0 - a
            return progress.x * d.x + progress.y * d.y >= 0 && progress.length <= d.length * 1.15
          }
        let secondRising =
          valid.count > 1
          && valid.contains { other in
            guard let ow = other[0], let om = other[9] else { return false }
            return (ow - w).length > s && om.y < ow.y && (contact(other) ?? 1) < 0.40
              && ow.y < w.y + 0.85 * s
          }
        let retreat =
          t < returningUntil && d.x * returnAxis.x + d.y * returnAxis.y < 0 && t - heldSince < 0.26
        let gathering =
          t - spreadSeen < 0.8 && ratio(8, 20) < 0.48 && abs(speed) < s * 0.17 && abs(vy) < s * 0.17
        let returningFlat = t - flatLast < 1.35 && d.x * flatDirection < 0 && t - heldSince < 0.25
        if !returningFlat && !gathering && !retreat && !secondRising
          && (horizontal || vertical || fine) && (contact(p) ?? 1) < 0.52
          && closedFrames >= 2
          && t > pairGuard
          && (t > possiblePairUntil || closed)
          && (t - releasedAt > 0.26 || abs(speed) > s * 0.18 || (vertical && abs(vy) > s * 0.18))
          && t - lastClosed < 0.155
          && d.length < s * 1.65
        {
          pos = a
          unit = s
          return begin(.fist, w, t, gain)
        }
      }
      if closed, let m = p[9],
        t - releasedAt > 0.235 || abs(speed) > span * 0.18 || (abs(vy) > span * 0.18)
      {
        trail.append((w, span, t, m))
      }
    }
    if t < flatQuiet || t < lateralUntil { return [] }
    return standard(p, t, gain)
  }
  private func midpoint(_ p: Joints) -> CGPoint? {
    guard let i = p[5], let r = p[13] else { return nil }
    return (i + r) * 0.5
  }
  private mutating func begin(_ kind: Pose, _ at: CGPoint, _ t: Double, _ gain: Double) -> [Action]
  {
    holdZoom = HoldZoom()
    previousWrist = at
    motion = kind
    sent = .zero
    trail = []
    _ = base.reset()
    let first = move(at, t, gain)
    // Reject an implausible jump before the desktop can start a drag.
    if motion == nil { return [] }
    return [.begin(kind)] + first
  }
  private mutating func move(_ at: CGPoint, _ t: Double, _ gain: Double) -> [Action] {
    label = motion == .two ? "Finger scroll" : "Pinch sweep"
    var d = (at - pos) * (gain * (motion == .two ? 100 : 330) / unit)
    if motion == .two { d.x = 0 }
    let step = d - sent
    if step.length > gain * 460 { return reset() }
    if step.length < gain * (motion == .two && sent != .zero ? 10 : 15) { return [] }
    let u = min(1, max(0, (step.length / max(0.01, gain) - 20) / 65))
    let response =
      motion == .two
      ? 0.55 + 0.30 * u * u * (3 - 2 * u)
      : (canvas ? (step.length > 60 ? 0.87 : 0.52) : (0.48 + 0.18 * u * u * (3 - 2 * u)))
    sent = sent + step * response
    return [.move(sent)]
  }
}

// A fast swipe often crosses the entire palm between two Vision samples.
// Use the bend relative to the wrist, so raising a whole arm cannot fire it.
struct SwipeRouter {
  private struct Finger {
    let t: Double, wrist: CGPoint, tip: CGPoint, span: Double
  }
  private var trail: [Finger] = []
  private var fired = -2.0, lastMotion = -2.0
  private var direction = 0.0
  private var raw = 0.0, delivered = 0.0
  private var scrolling = false, started = false
  private(set) var swipe = 0.0
  private mutating func flick(_ hands: [Joints], _ t: Double) -> Double {
    trail.removeAll { t - $0.t > 0.14 || t <= $0.t }
    let up = hands.filter { p in
      guard p.count == 21, let w = p[0], let m = p[9], p[8] != nil else { return false }
      return m.y < w.y + 30
    }
    guard up.count == 1, let p = up.first, let w = p[0], let tip = p[8], let m = p[9] else {
      if up.count > 1 { trail = [] }
      return 0
    }
    var span = (w - m).length * 0.84
    if let a = p[5], let b = p[17] { span = max(span, (a - b).length) }
    guard span >= 42 else { return 0 }
    defer { trail.append(Finger(t: t, wrist: w, tip: tip, span: span)) }
    guard t - fired > 0.32 else { return 0 }
    for sample in trail {
      let s = max(span, sample.span)
      let start = sample.wrist.y - sample.tip.y
      let end = w.y - tip.y
      let bend = start - end
      // A quick opposite flex is usually the finger returning for another stroke.
      if bend * direction < 0 && t - fired < 0.54 { continue }
      let dy = tip.y - sample.tip.y
      // A descending fingertip that closes on the thumb is often a grab.
      // A large, nearly vertical downward bend can span one more frame.
      // Smaller returns must still meet the original short time window.
      if t - sample.t > 0.117 && (bend < 1.24 * s || dy < 1.07 * s) { continue }
      if bend > 0, let thumb = p[4], (thumb - tip).length < 0.41 * s, abs(bend) < 1.8 * s {
        continue
      }
      guard abs(bend) > (p[4] == nil ? 1.38 : 1.11) * s, bend * dy > 0, abs(dy) > 0.85 * s,
        abs(w.x - sample.wrist.x) < 0.42 * s, abs(w.y - sample.wrist.y) < 0.65 * s,
        abs(tip.x - sample.tip.x) < 1.2 * s, max(start, end) > 1.14 * s, min(start, end) < 0.9 * s
      else { continue }
      let rate = abs(bend) / s / max(0.033, t - sample.t)
      return (bend > 0 ? 1 : -1) * min(1260, 290 + rate * 31)
    }
    return 0
  }
  mutating func route(_ events: [Action], hands: [Joints], time t: Double, dragging: Bool)
    -> [Action]
  {
    swipe = 0
    if dragging || events.contains(.begin(.pinch)) || events.contains(.begin(.fist)) {
      self = SwipeRouter()
      return events
    }
    swipe = flick(hands, t)
    if swipe != 0 {
      fired = t
      lastMotion = t
      direction = swipe > 0 ? 1 : -1
      started = false
    }
    var result = [Action]()
    for event in events {
      switch event {
      case .begin(.two):
        raw = 0
        delivered = 0
        scrolling = true
        started = false
      case .move(let p) where scrolling:
        let dy = p.y - raw
        raw = p.y
        guard t - fired > 0.50 else { continue }
        if t - lastMotion > 1.90 { direction = 0 }
        if abs(dy) > 6 { lastMotion = t }
        guard dy * direction >= 0 else { continue }
        if direction == 0 && !started && abs(p.y) < (p.y > 0 ? 34 : 26) {
          raw = 0
          continue
        }
        if !started {
          started = true
          result.append(.begin(.two))
        }
        lastMotion = t
        delivered += dy
        result.append(.move(CGPoint(x: 0, y: delivered)))
      case .end where scrolling:
        if started { result.append(.end) }
        scrolling = false
        started = false
      default: result.append(event)
      }
    }
    return result
  }
}
