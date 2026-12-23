import CoreGraphics
import Foundation

@main struct Checks {
  static func main() {
    // Identical opening and closing distances should produce equal travel.
    for direction in [-1,1] {
      var totals: [Double] = []
      for width in [0.08, 0.65, 1.2, 1.85] {
        var filter = FanTravel()
        var total = 0.0
        for i in 0..<70 {
          let progress = max(0, min(1, Double(i)/12, Double(45-i)/12))
          let gap = (direction > 0 ? 0.15 : 2.1) + Double(direction)*progress*width
          let delta = filter.measure(gap,direction:direction,time:Double(i)/30,rearmed:false)
          precondition(delta*Double(direction) >= 0 && abs(delta) <= 15)
          if i >= 32 { precondition(delta == 0) }
          total += abs(delta)
        }
        totals.append(total)
      }
      precondition(totals[0] == 0 && totals[1] > 0 && totals[2] > totals[1] && totals[3] > totals[2])
    }
    var spike = FanTravel()
    for (i,gap) in [0.1,0.1,2,0.1,Double.nan,1.8,0.1].enumerated() {
      precondition(spike.measure(gap,direction:1,time:Double(i)/30,rearmed:false) == 0)
    }
    print("Passed proportional fan distance, dead zone, direction, reset and single-frame spikes")
    for step in [-1, 1] {
      let keys = Desktop.canvasKeys(step)!
      precondition(keys.count == 2 && keys[0].type == .keyDown && keys[1].type == .keyUp)
      for key in keys {
        precondition(key.flags == .maskShift)
        precondition(key.getIntegerValueField(.keyboardEventKeycode) == (step > 0 ? 24 : 27))
      }
    }
    precondition(Desktop.canvasKeys(0) == nil)
    precondition(Desktop.canvasKeyRole("AXWebArea", size: nil))
    precondition(!Desktop.canvasKeyRole("AXTextField", size: CGSize(width: 300, height: 30)))
    precondition(!Desktop.canvasKeyRole("AXTextArea", size: nil))
    precondition(!Desktop.canvasKeyRole("AXComboBox", size: nil))
    print("Passed Figma shortcut direction, release and text-entry guards")
    var timing = FrameTiming()
    for i in 0...5 {
      let t = 1 + Double(i) / 5
      let frame = Reading(time: t, points: [], size: .zero, issue: nil,
                          dropped: 5, processedAt: t + 0.19)
      timing.observe(frame, received: t + 0.195, expired: true)
    }
    precondition(timing.summary == "deliveredFPS=5 dropped=25 stale=5 processingMS=190 queueMS=5")
    for i in 1...5 {
      let t = 2 + Double(i) / 5
      let frame = Reading(time: t, points: [], size: .zero, issue: nil, processedAt: t + 0.01)
      timing.observe(frame, received: t + 0.012, expired: false)
    }
    precondition(timing.summary == "deliveredFPS=5 dropped=0 stale=0 processingMS=10 queueMS=2")
    precondition(!timing.needsRateRequest)
    for i in 1...5 {
      let t = 3 + Double(i) / 5
      timing.observe(Reading(time: t, points: [], size: .zero, issue: nil, processedAt: t + 0.012),
                     received: t + 0.014, expired: false)
    }
    precondition(timing.needsRateRequest && timing.deliveredRate == 5)
    for (hz, drops, work, delay) in [(30,0,0.01,0.0), (5,1,0.01,0.0),
                                      (5,0,0.05,0.0), (5,0,0.01,0.06)] {
      var check = FrameTiming()
      for i in 0...(3 * hz) {
        let t = Double(i) / Double(hz)
        check.observe(Reading(time: t, points: [], size: .zero, issue: nil,
                              dropped: drops, processedAt: t + work),
                      received: t + work + delay, expired: false)
        precondition(!check.needsRateRequest)
      }
    }
    let recent = Reading(time:10.040, points:[], size:.zero, issue:nil)
    let previous = Reading(time:9.994, points:[], size:.zero, issue:nil)
    precondition(Controller.nearestZoomFrame(10, recent, previous)?.time == previous.time)
    precondition(Controller.nearestZoomFrame(10.035, recent, previous)?.time == recent.time)
    print("Passed nearest camera timing selection.")
    print("Passed sustained camera slowdown and overload exclusions.")
    print("Passed frame delivery, processing delay and stale frame counters.")
    var fast = Express()
    func palm(_ x: Double, _ y: Double = 0) -> Joints {
      DemoHand.points(CGPoint(x: x, y: y), .open, 1)
    }
    func compact(_ x: Double) -> Joints {
      var p = palm(x)
      for i in [4, 8, 12, 16, 20] { p[i] = CGPoint(x: x + Double(i), y: -51) }
      return p
    }
    // Losing both cameras must hold position. Returning hands cannot
    // inherit velocity from before the gap or move the window on contact.
    for length in [7, 8, 9, 10] {
      var gap = Express()
      for (i, x) in [100.0, 140, 160].enumerated() {
        _ = gap.read([compact(x)], time: 1 + Double(i) / 30, windowThrows: true)
      }
      precondition(gap.active == .fist)
      for i in 3..<(3 + length) {
        precondition(gap.read([], time: 1 + Double(i) / 30, windowThrows: true).isEmpty)
      }
      let returned = 1 + Double(3 + length) / 30
      for hands in [[palm(160)], [compact(900)], [compact(170), compact(500)]] {
        var invalid = gap
        precondition(invalid.read(hands, time: returned, windowThrows: true) == [.end])
        precondition(!invalid.canFling && invalid.active == nil)
      }
      if length == 10 {
        var conflict = gap
        let result = conflict.read([compact(185)], time: returned, backup: [palm(600)], windowThrows: true)
        precondition(result == [.end] && !conflict.canFling)
        var mismatched = gap
        var displaced = compact(185)
        displaced[0] = displaced[0]! + CGPoint(x: 55, y: 0)
        precondition(mismatched.read([displaced], time: returned, windowThrows: true) == [.end])
        precondition(!mismatched.canFling)
      }
      var expired = gap
      precondition(expired.read([], time: 1.41, windowThrows: true) == [.end])
      precondition(!expired.canFling)
      for i in 0..<4 {
        let hand = compact(185 + Double(i % 2))
        precondition(gap.read([hand], time: returned + Double(i) / 30, windowThrows: true).isEmpty)
        precondition(gap.active == .fist && !gap.canFling)
      }
      let resumed = gap.read([compact(211)], time: returned + 4.0 / 30, windowThrows: true)
      guard case .move = resumed.last else { fatalError("Grip failed to resume") }
    }
    print("Passed long palm loss, quiet return, release, ambiguity, timeout and resumption.")
    // Follow gradual foreshortening, but reject an abrupt scale change.
    do {
      func scaledGrip(_ x: Double, _ scale: Double) -> Joints {
        compact(0).map { $0.map { $0 * scale + CGPoint(x: x, y: 100) } }
      }
      var drag = Express()
      _ = drag.read([scaledGrip(0, 1)], time: 1)
      _ = drag.read([scaledGrip(40, 1)], time: 1.033)
      var jump = drag
      precondition(jump.read([scaledGrip(50, 0.48)], time: 1.066).isEmpty)
      precondition(jump.pauseReason == "scale")
      for (i, scale) in [0.9, 0.81, 0.73, 0.66, 0.60, 0.54, 0.49, 0.48].enumerated() {
        let events = drag.read(
          [scaledGrip(50 + 10 * Double(i), scale)], time: 1.066 + Double(i) / 30)
        guard case .move = events.last else { fatalError("gradual depth interrupted") }
      }
      for i in 0..<45 {
        let events = drag.read([scaledGrip(120 + Double(i % 2), 0.48)], time: 1.34 + Double(i) / 30)
        if i > 4 { precondition(events.isEmpty) }
      }
      precondition(drag.read([palm(120, 100)], time: 2.85) == [.end])
    }
    for direction in [-1.0, 1.0] {
      var trace = Express()
      for i in 0..<10 {
        precondition(
          trace.read([compact(400)], time: 1 + Double(i) / 30, windowThrows: true).isEmpty)
      }
      var partial = compact(400 + direction * 42)
      partial[4] = nil
      _ = trace.read([partial], time: 1.34, windowThrows: true)
      _ = trace.read([], time: 1.37, windowThrows: true)
      precondition(!trace.canFling && trace.measuredThrow == nil)
      var expired = trace
      let x = 400 + direction * 270
      var release = palm(x)
      release[4] = CGPoint(x: x - 100, y: 0)
      _ = expired.read([release], time: 2.0, windowThrows: true)
      precondition(expired.measuredThrow == nil)
      let result = trace.read([release], time: 1.46, windowThrows: true)
      precondition(
        result.last == .end && trace.canFling && (trace.measuredThrow?.x ?? 0) * direction > 0)
      precondition(trace.read([release], time: 1.49, windowThrows: true).isEmpty)
      precondition(trace.measuredThrow == nil)
    }
    print("Passed both directions of blurred toss, absent hand, expiry and duplicate suppression.")
    for canvas in [false, true] {
      var held = Express(canvas: canvas)
      _ = held.read([compact(20)], time: 1)
      let other = [compact(610)]
      _ = held.read([compact(55)], time: 1.033, backup: other)
      var hidden = compact(77)
      hidden[8] = nil
      let helped = held.read([hidden], time: 1.066, backup: other)
      precondition(held.assisted && !helped.isEmpty)
      precondition(held.read([], time: 1.10, backup: other).isEmpty && held.active == .fist)
      precondition(held.read([compact(135)], time: 1.135).isEmpty && held.active == .fist)
      guard case .move(let q) = held.read([compact(164)], time: 1.168).last, q.x > 0 else {
        fatalError("grip lost")
      }
      precondition(held.read([palm(166)], time: 1.20, backup: other) == [.end])
      var tilt = Express(canvas: canvas)
      _ = tilt.read([compact(50)], time: 1)
      _ = tilt.read([compact(95)], time: 1.033)
      let rotated = compact(130).map { $0.map { CGPoint(x: 130 - $0.y, y: $0.x - 130) } }
      _ = tilt.read([rotated], time: 1.066)
      precondition(tilt.active == .fist)
    }
    for sign in [-1.0, 1.0] {
      func flat(_ offset: Double) -> Joints {
        let x = 300 + sign * offset
        var p = palm(x)
        p[20] = CGPoint(x: x + 5, y: -100)
        return p
      }
      var pan = Express(canvas: true)
      for i in 0...2 { _ = pan.read([flat(Double(i) * 16)], time: 1 + Double(i) / 30) }
      precondition(pan.active == .fist)
      var timeout = pan
      precondition(timeout.read([], time: 1.18) == [.end])
      precondition(pan.read([], time: 1.10).isEmpty && pan.active == .fist)
      precondition(pan.read([flat(60)], time: 1.133).isEmpty && pan.active == .fist)
      guard case .move(let delta) = pan.read([flat(78)], time: 1.166).last, delta.x * sign > 0
      else { fatalError("Palm did not resume") }
      precondition(pan.read([palm(300 + 80 * sign)], time: 1.20) == [.end])
      var drag = Express(canvas: true)
      var peak = 0.0
      var last = 0.0
      for (i, x) in [0, 40, 80, 120, 160, 153, 146, 139, 132, 125, 118, 111, 104, 97, 90, 83, 76]
        .enumerated()
      {
        let actions = drag.read([compact(300 + sign * Double(x))], time: 1 + Double(i) / 30)
        precondition(!actions.contains(.end))
        if case .move(let q) = actions.last {
          last = q.x * sign
          peak = max(peak, last)
        }
      }
      precondition(last < peak - 80)
    }
    print("Passed palm pan gap, release, timeout and deliberate grip reversal in both directions.")
    var fastThrow = ThrowMotion()
    var slowThrow = ThrowMotion()
    for i in 0..<4 {
      fastThrow.add(CGPoint(x: -87, y: 5), at: Double(i) / 30)
      slowThrow.add(CGPoint(x: 0, y: 15), at: Double(i) / 30)
    }
    let v = fastThrow.velocity(at: 0.14, scroll: false)!
    precondition(v.x < 0 && fastThrow.velocity(at: 0.22, scroll: false) == nil)
    precondition(slowThrow.velocity(at: 0.14, scroll: true) == nil)
    precondition((fastThrow.windowVelocity(at: 0.21, releaseTravel: nil)?.x ?? 0) < 0)
    precondition(fastThrow.windowVelocity(at: 0.21, releaseTravel: CGPoint(x: 80, y: 0)) == nil)
    precondition(fastThrow.windowVelocity(at: 0.25, releaseTravel: nil) == nil)
    let follow = CGPoint(x: -700, y: 0)
    precondition(fastThrow.windowVelocity(at: 0.37, releaseTravel: follow) != nil)
    precondition(fastThrow.velocity(at: 0.37, scroll: false, releaseTravel: follow) == nil)
    precondition(fastThrow.windowVelocity(at: 0.37, releaseTravel: follow * -1) == nil)
    precondition(fastThrow.windowVelocity(at: 0.41, releaseTravel: follow) == nil)
    fastThrow.add(CGPoint(x: 45, y: 0), at: 0.135)
    precondition(fastThrow.velocity(at: 0.155, scroll: false) == nil)
    var decel = ThrowMotion()
    for (i, d) in [90, 87, 94, 82, 43, 12].enumerated() {
      decel.add(CGPoint(x: d, y: 0), at: Double(i) / 30)
    }
    precondition((decel.windowVelocity(at: 0.216, releaseTravel: nil)?.x ?? 0) > 0)
    precondition(decel.windowVelocity(at: 0.40, releaseTravel: nil) == nil)
    decel.add(CGPoint(x: -45, y: 0), at: 0.20)
    precondition(decel.windowVelocity(at: 0.23, releaseTravel: nil) == nil)
    precondition(slowThrow.windowVelocity(at: 0.14, releaseTravel: nil) == nil)
    let screen = CGRect(x: -3440, y: -260, width: 3440, height: 1440)
    let sz = CGSize(width: 800, height: 600)
    let pt = CGPoint(x: -1550, y: 35)
    precondition(
      ThrowMotion.edge(pt, size: sz, bounds: screen, velocity: v) == CGPoint(x: -3440, y: 35))
    precondition(
      ThrowMotion.edge(pt, size: sz, bounds: screen, velocity: CGPoint(x: 900, y: 1000))
        == CGPoint(x: -800, y: 580))
    precondition(
      ThrowMotion.coast(CGPoint(x: 0, y: 2200), scroll: true, factor: 1).y
        > ThrowMotion.coast(CGPoint(x: 0, y: 1000), scroll: true, factor: 1).y)
    print(
      "Passed assisted grip, reacquisition, tilt, release priority, hard and soft flings, reversal, edge and corner."
    )
    for sign in [-1.0, 1.0] {
      var stroke = PageStroke()
      precondition(stroke.delta(sign * 32, time: 1) * sign > 100)
      precondition(stroke.delta(sign * 71, time: 1.08) * sign > 100)
      precondition(stroke.delta(sign * 28, time: 1.18) == 0)
      precondition(stroke.delta(sign * 2, time: 1.26) == 0)
      precondition(stroke.delta(sign * 40, time: 1.34) * sign > 100)
      stroke.begin()
      precondition(stroke.delta(-sign * 30, time: 1.48) == 0)
      precondition(stroke.delta(-sign * 75, time: 1.56) == 0)
      precondition(stroke.delta(-sign * 30, time: 1.68) * sign > 0)
      precondition(stroke.delta(-sign * 90, time: 2.40) * sign < 0)
    }
    var finePan = CanvasPan()
    for i in 0..<120 {
      precondition(finePan.delta(CGPoint(x: Double(i % 5), y: -3), time: Double(i) / 30) == .zero)
    }
    let small = finePan.delta(CGPoint(x: 24, y: 1), time: 4.1)
    precondition(small.x == 8 && small.y == 0)
    precondition(finePan.delta(CGPoint(x: 24, y: 1), time: 4.15) == .zero)
    let quick = finePan.delta(CGPoint(x: 120, y: 1), time: 4.18)
    precondition(quick.x > 350 && quick.y == 0)
    var slow = Express(canvas: true)
    for i in 0..<18 {
      precondition(slow.read([compact(200 + Double(i % 2))], time: 1 + Double(i) / 30).isEmpty)
    }
    var fineMoves = 0
    for i in 1...6 {
      let steps = slow.read([compact(200 + Double(i) * 3)], time: 1.57 + Double(i) / 30)
      if steps.contains(.begin(.fist)) { fineMoves += 1 }
    }
    precondition(fineMoves == 1)
    print(
      "Passed page return suppression, reversal after pause, small corrections, jitter and fast sweeps."
    )
    // A moving backup may bridge a blackout only after agreement. Never
    // drive a stationary grip from secondary-camera noise or lost contact.
    for sign in [-1.0, 1.0] {
      var g = Express()
      _ = g.read([compact(100)], time: 1, backup: [compact(600)])
      _ = g.read([compact(140)], time: 1.033, backup: [compact(630)])
      _ = g.read([compact(160)], time: 1.066, backup: [compact(650)])
      var blind = g
      var restingView = g
      var lower: Joints = Array(repeating: nil, count: 21)
      lower[9] = CGPoint(x: 440, y: 420)
      lower[8] = CGPoint(x: 465, y: 440)
      let supported = restingView.read([lower], time: 1.1, backup: [compact(650 + sign * 12)])
      precondition(restingView.backupMoved == (sign > 0))
      precondition(restingView.read([palm(176)], time: 1.13, backup: [compact(690)]) == [.end])
      precondition(!restingView.canFling)
      let move = g.read([], time: 1.100, backup: [compact(650 + sign * 12)])
      precondition(supported == move)
      let missing: Joints = Array(repeating: nil, count: 21)
      precondition(blind.read([missing], time: 1.100, backup: [compact(650 + sign * 12)]) == move)
      precondition(g.backupMoved == (sign > 0) && move.isEmpty == (sign < 0))
      precondition(g.read([compact(190)], time: 1.133, backup: [compact(675)]).isEmpty)
      precondition(g.read([palm(210)], time: 1.166, backup: [compact(680)]) == [.end])
      precondition(!g.canFling)
    }
    for sign in [-1.0, 1.0] {
      var slowGrip = Express()
      for (i, x) in [0.0, 40.0, 46.0, 52.0].enumerated() {
        _ = slowGrip.read(
          [compact(200 + sign * x)], time: 1 + Double(i) / 30, backup: [compact(600 + sign * x)])
      }
      var precise = Express()
      for (i, x) in [0.0, 40.0, 44.25, 48.5].enumerated() {
        _ = precise.read(
          [compact(200 + sign * x)], time: 1 + Double(i) / 30, backup: [compact(600 + sign * x)])
      }
      var still = precise
      precondition(still.read([], time: 1.133, backup: [compact(600 + sign * 51)]).isEmpty)
      let small = precise.read([], time: 1.133, backup: [compact(600 + sign * 52.75)])
      precondition(precise.backupMoved && !small.isEmpty)
      precondition(precise.read([], time: 1.166, backup: [compact(600 + sign * 52.75)]).isEmpty)
      var steady = slowGrip
      var contrary = slowGrip
      var sparse = slowGrip
      precondition(contrary.read([], time: 1.133, backup: [compact(600 + sign * 46)]).isEmpty)
      precondition(steady.read([], time: 1.133, backup: [compact(600 + sign * 54)]).isEmpty)
      let step = slowGrip.read([], time: 1.133, backup: [compact(600 + sign * 58)])
      precondition(slowGrip.backupMoved && !step.isEmpty)
      precondition(slowGrip.read([], time: 1.166, backup: [compact(600 + sign * 58)]).isEmpty)
      precondition(
        slowGrip.read([palm(200 + sign * 64)], time: 1.2) == [.end] && !slowGrip.canFling)
      var one = compact(200 + sign * 61)
      for i in [5, 13, 17] { one[i] = nil }
      var bad = sparse
      let output = sparse.read([one], time: 1.133)
      precondition(!output.isEmpty && sparse.active == .fist)
      one[9] = one[9]! + CGPoint(x: 25, y: 0)
      precondition(bad.read([one], time: 1.133).isEmpty)
    }
    print("Passed slow handoff, repeated samples, contrary motion, noise and sparse knuckles.")
    for drop in [false, true] {
      var toss = Express()
      for i in 0..<12 {
        _ = toss.read([compact(250)], time: 1 + Double(i) / 30, windowThrows: true)
      }
      func shifted(_ y: Double) -> Joints {
        compact(250).map { $0.map { $0 + CGPoint(x: 0, y: y) } }
      }
      _ = toss.read([shifted(45)], time: 1.4, windowThrows: true)
      var end = shifted(205)
      end[9] = CGPoint(x: 250, y: 355)
      end[4] = CGPoint(x: 175, y: 388)
      end[8] = CGPoint(x: 240, y: 447)
      end[12] = CGPoint(x: 258, y: 458)
      let actions = toss.read(drop ? [] : [end], time: 1.53, windowThrows: true)
      if drop {
        precondition(toss.measuredThrow == nil && !toss.canFling)
      } else {
        precondition(actions.last == .end && (toss.measuredThrow?.y ?? 0) > 0)
        precondition(toss.measuredThrow?.x == 0)
      }
    }
    // After two lost frames the wrist can already be rolling back.
    // Keep the fingers closed in the control case with identical travel.
    for opened in [false, true] {
      var roll = Express()
      for i in 0..<12 {
        _ = roll.read([compact(250)], time: 1 + Double(i) / 30, windowThrows: true)
      }
      _ = roll.read([], time: 1.43, windowThrows: true)
      _ = roll.read([], time: 1.49, windowThrows: true)
      var hand = compact(250)
      hand[0] = CGPoint(x: 250, y: 180)
      hand[9] = CGPoint(x: 250, y: 198)
      hand[8] = CGPoint(x: 242, y: 328)
      hand[12] = CGPoint(x: 253, y: 311)
      hand[4] = CGPoint(x: opened ? 178 : 237, y: 327)
      _ = roll.read([hand], time: 1.625, windowThrows: true)
      precondition(((roll.measuredThrow?.y ?? 0) > 0) == opened)
    }
    print("Passed downward throw, missing release, resting hand and contrary backup.")
    for opened in [false, true] {
      var lift = Express()
      for i in 0..<12 {
        _ = lift.read([compact(260)], time: 1 + Double(i) / 30, windowThrows: true)
      }
      let mid = compact(260).map { $0.map { $0 + CGPoint(x: 8, y: -58) } }
      _ = lift.read([mid], time: 1.4, windowThrows: true)
      _ = lift.read([], time: 1.433, windowThrows: true)
      let final = (opened ? palm(260) : compact(260)).map {
        $0.map { $0 + CGPoint(x: 35, y: -226) }
      }
      let events = lift.read([final], time: 1.54, windowThrows: true)
      if opened {
        precondition(
          lift.measuredThrow?.x == 0 && (lift.measuredThrow?.y ?? 0) < 0 && events.last == .end)
      } else {
        precondition(!lift.canFling && lift.measuredThrow == nil)
      }
    }
    print("Passed upward throw through blur and held return suppression.")
    // The primary can lose both fingertips at the peak before the
    // first window update. A closed or absent backup cannot launch.
    for scenario in 0...3 {
      var lift = Express()
      func lifted(_ y: Double, _ open: Bool = false) -> Joints {
        (open ? palm(260) : compact(260)).map { $0.map { $0 + CGPoint(x: 0, y: y) } }
      }
      for i in 0..<12 {
        _ = lift.read(
          [compact(260)], time: 1 + Double(i) / 30, backup: [compact(260)], windowThrows: true)
      }
      let peak = lifted(-216)
      _ = lift.read(
        [scenario == 3 ? compact(260) : peak], time: 1.43, backup: [peak], windowThrows: true)
      var launches = 0
      for i in 0..<6 {
        let other = scenario == 2 ? [] : [lifted(-225, scenario != 1)]
        let actions = lift.read([], time: 1.465 + Double(i) / 30, backup: other, windowThrows: true)
        if lift.measuredThrow != nil {
          precondition(actions.last == .end && (lift.measuredThrow?.y ?? 0) < 0)
          launches += 1
        }
      }
      precondition(
        launches == (scenario == 0 ? 1 : 0), "upward release scenario \(scenario) count \(launches)"
      )
    }
    print("Passed upward dual-camera release, inactive primary and closed controls.")
    // A delayed opening may arrive on the return from a fast lift.
    // Identical travel with the thumb still closed must never launch.
    for opened in [false, true] {
      var lift = Express()
      for i in 0..<12 {
        _ = lift.read([compact(260)], time: 1 + Double(i) / 30, windowThrows: true)
      }
      let peak = compact(260).map { $0.map { $0 + CGPoint(x: 0, y: -236) } }
      _ = lift.read([peak], time: 1.45, windowThrows: true)
      _ = lift.read([], time: 1.48, windowThrows: true)
      var final = palm(260, -211)
      final[4] = final[8]! + CGPoint(x: opened ? 39 : 8, y: 0)
      _ = lift.read([final], time: 1.54, windowThrows: true)
      precondition(((lift.measuredThrow?.y ?? 0) < 0) == opened)
    }
    for direction in [-1.0, 1.0] {
      var path = Express()
      for (i, dx) in [0.0, 40.0, 50.0].enumerated() {
        _ = path.read(
          [compact(200 + direction * dx)], time: 1 + Double(i) / 30,
          backup: [compact(600 + direction * dx)])
      }
      // The same five-point increment can be new motion or a late
      // sample of travel already covered during the camera gap.
      var returning = path
      for n in 1...2 {
        _ = returning.read(
          [], time: 1 + Double(2 + n) / 30,
          backup: [compact(600 + direction * Double(50 + n * 10))])
        precondition(returning.backupMoved)
      }
      var delayed = returning
      let primary = [compact(200 + direction * 65)]
      let lastSample = [compact(600 + direction * 75)]
      let afterStop = delayed.read(primary, time: 1.166, backup: lastSample, backupAge: 0.033)
      precondition(afterStop.isEmpty && !delayed.backupMoved && !delayed.canFling)
      let inTime = returning.read(primary, time: 1.166, backup: lastSample)
      precondition(!inTime.isEmpty && returning.backupMoved)
      var oneFrame = path
      let first = oneFrame.read([], time: 1.10, backup: [compact(600 + direction * 60)])
      // When the second feed lags, equal frame counts do not mean
      // equal time intervals. Accept aligned acceleration only.
      for age in [0.033, 0.066] {
        var aligned = oneFrame
        var opposed = oneFrame
        let primary = [compact(200 + direction * 78)]
        let advanced = aligned.read(
          primary, time: 1.133,
          backup: [compact(600 + direction * 70)], backupAge: age)
        precondition(!advanced.isEmpty && aligned.backupMoved && !aligned.canFling)
        let rejected = opposed.read(
          primary, time: 1.133,
          backup: [compact(600 + direction * 50)], backupAge: age)
        precondition(rejected.isEmpty && !opposed.backupMoved)
      }
      var stale = oneFrame
      let repeated = stale.read(
        [compact(200 + direction * 70)], time: 1.133,
        backup: [compact(600 + direction * 60)])
      precondition(repeated.isEmpty && !stale.backupMoved)
      let second = oneFrame.read(
        [compact(200 + direction * 70)], time: 1.133,
        backup: [compact(600 + direction * 70)])
      guard case .move(let a) = first.last, case .move(let b) = second.last else {
        fatalError("lost one-frame handoff")
      }
      precondition(oneFrame.backupMoved && !oneFrame.canFling)
      precondition((b.x - a.x) * direction > 0 && (b - a).length < 42)
      var gap = path
      for n in 1...3 {
        let x = 600 + direction * Double(50 + 10 * n)
        let actions = gap.read([], time: 1 + Double(n + 2) / 30, backup: [compact(x)])
        precondition(gap.backupMoved && !actions.isEmpty)
      }
      var released = gap
      let stop = released.read(
        [palm(200 + direction * 90)], time: 1.2,
        backup: [compact(600 + direction * 90)])
      precondition(stop == [.end] && !released.canFling)
      let returned = gap.read(
        [compact(200 + direction * 90)], time: 1.2,
        backup: [compact(600 + direction * 90)])
      precondition(gap.backupMoved && !returned.isEmpty && !gap.canFling)
      var stopped = path
      precondition(stopped.read([], time: 1.10, backup: [compact(600 + direction * 52)]).isEmpty)
      var backwards = path
      precondition(backwards.read([], time: 1.10, backup: [compact(600 + direction * 45)]).isEmpty)
      let events = path.read([], time: 1.10, backup: [compact(600 + direction * 55)])
      precondition(!events.isEmpty && path.backupMoved && !path.canFling)
      precondition(path.read([], time: 1.133, backup: [compact(600 + direction * 55)]).isEmpty)
    }
    print("Passed late lift, held return, small aligned handoff and rejected noise.")
    var blackout = Express()
    _ = blackout.read([compact(100)], time: 2)
    _ = blackout.read([compact(143)], time: 2.033)
    var blurPose = compact(160)
    blurPose[4] = nil
    precondition(!blackout.read([blurPose], time: 2.066).isEmpty && blackout.bridged)
    for frame in 1...14 {
      let events = blackout.read([], time: 2.066 + Double(frame) / 30)
      precondition(events.allSatisfy { $0 == .end } && !blackout.canFling)
    }
    precondition(blackout.active == nil)
    var still = Express()
    _ = still.read([compact(100)], time: 1)
    _ = still.read([compact(145)], time: 1.033)
    for i in 1...100 {
      let events = still.read([compact(145 + Double(i % 3) - 1)], time: 1.033 + Double(i) / 30)
      if i > 3 { precondition(events.isEmpty) }
    }
    print("Passed partial palm, matched auxiliary motion, disagreement, timeout and static hold.")
    var resting = palm(650, 320)
    resting[0] = nil
    precondition(fast.read([compact(200), resting], time: 1).isEmpty)
    precondition(fast.read([resting, compact(210)], time: 1.033).isEmpty)
    let sweep = fast.read([compact(245), resting], time: 1.066)
    precondition(sweep.first == .begin(.fist))
    precondition(fast.read([], time: 1.10).isEmpty && fast.active == .fist)
    precondition(fast.read([], time: 1.27) == [.end])
    func index(_ y: Double) -> Joints {
      var p = DemoHand.points(CGPoint(x: 160, y: y), .fist, 1)
      p[8] = CGPoint(x: 120, y: y - 106)
      return p
    }
    _ = fast.read([resting, index(0)], time: 2)
    let scroll = fast.read([index(28), resting], time: 2.033)
    guard case .move(let delta) = scroll.last, delta.y > 0, delta.x == 0 else {
      fatalError("Finger scroll")
    }
    precondition(fast.read([compact(50), compact(500)], time: 2.066) == [.end])
    precondition(fast.read([compact(560), compact(0)], time: 2.12).contains(.zoom(1)))
    precondition(fast.read([compact(0), compact(560)], time: 2.22).isEmpty)
    // Return while still pinched must not undo the zoom. A released re-grab is tested below.
    precondition(fast.read([compact(60), compact(500)], time: 2.33).isEmpty)
    print("Passed quick sweep, loss, resting hand, index scroll and two-hand zoom.")
    // A brief dropout while zooming must not open a drag.
    precondition(fast.read([], time: 2.36).isEmpty)
    for i in 0..<5 {
      precondition(
        fast.read([compact(100 + 20 * Double(i))], time: 2.40 + 0.033 * Double(i)).isEmpty)
    }
    // Releasing while moving must produce only an end. No missing hand is needed.
    for canvas in [false, true] {
      var drag = Express(canvas: canvas)
      _ = drag.read([compact(50)], time: 1)
      precondition(drag.read([compact(90)], time: 1.033).first == .begin(.fist))
      var opened = compact(140)
      opened[4] = CGPoint(x: 68, y: -51)
      precondition(drag.read([opened], time: 1.066) == [.end] && drag.didRelease)
      for i in 0..<12 {
        precondition(drag.read([palm(150 - Double(i) * 9)], time: 1.10 + Double(i) / 30).isEmpty)
      }
      precondition(drag.read([compact(60)], time: 1.53).isEmpty)
      precondition(drag.read([compact(105)], time: 1.57).first == .begin(.fist))
      precondition(drag.read([palm(185)], time: 1.61) == [.end])
      var scrollRelease = Express(canvas: canvas)
      _ = scrollRelease.read([index(0)], time: 1)
      precondition(scrollRelease.read([index(28)], time: 1.033).first == .begin(.two))
      precondition(scrollRelease.read([palm(160, 60)], time: 1.066) == [.end])
      for i in 0..<16 {
        precondition(
          scrollRelease.read([palm(160, 60 - Double(i) * 7)], time: 1.10 + Double(i) / 30).isEmpty)
      }
    }
    var pinchZoom = Express()
    _ = pinchZoom.read([compact(0), compact(400)], time: 1)
    precondition(pinchZoom.read([compact(-50), compact(450)], time: 1.1).contains(.zoom(1)))
    precondition(
      pinchZoom.read([palm(20), compact(380)], time: 1.2).isEmpty && pinchZoom.didRelease)
    precondition(pinchZoom.read([palm(120), palm(280)], time: 1.3).isEmpty)
    precondition(pinchZoom.read([compact(100), compact(300)], time: 1.4).isEmpty)
    precondition(pinchZoom.read([compact(135), compact(265)], time: 1.5).contains(.zoom(-1)))
    var occludedPair = Express()
    _ = occludedPair.read([compact(25), compact(400)], time: 1)
    precondition(occludedPair.read([compact(45)], time: 1.033).isEmpty)
    precondition(occludedPair.read([compact(120), compact(300)], time: 1.066).isEmpty)
    var reopen = Express()
    for i in 0..<8 { precondition(reopen.read([compact(200)], time: 1 + Double(i) / 30).isEmpty) }
    for i in 0..<14 {
      precondition(reopen.read([palm(200 + Double(i) * 24)], time: 1.28 + Double(i) / 30).isEmpty)
    }
    print("Passed visible pinch, window, pan, scroll and zoom release and re-grab.")
    func zoomHand(_ wide: Bool, _ x: Double = 160) -> Joints {
      if !wide { return compact(x) }
      var q = palm(x)
      q[4] = CGPoint(x: x - 118, y: 6)
      return q
    }
    for direction in [-1, 1] {
      var zoom = Express()
      let wide = direction < 0
      for i in 0...23 {
        precondition(zoom.read([zoomHand(wide)], time: 1 + Double(i) / 30).isEmpty)
      }
      precondition(zoom.zoomReady)
      let events = (0..<16).flatMap { zoom.read([zoomHand(!wide)], time: 1.8 + Double($0) / 30) }
      precondition(events == [.begin(.pinch), .zoom(direction), .end])
      precondition(!zoom.zoomReady)
      var short = Express()
      for i in 0..<18 {
        precondition(short.read([zoomHand(wide)], time: 1 + Double(i) / 30).isEmpty)
      }
      for i in 0..<10 {
        precondition(short.read([zoomHand(!wide)], time: 1.6 + Double(i) / 30).isEmpty)
      }
    }
    for direction in [-1, 1] {
      let sign = Double(direction)
      var one = Express(canvas: true)
      for i in 0..<27 {
        var h = zoomHand(direction < 0, 160 + Double(i % 3) - 1)
        if i == 9 || i == 18 { h[4] = nil }
        precondition(one.read([h], time: 1 + Double(i) / 30).isEmpty)
      }
      precondition(one.zoomReady)
      let events = (0..<10).flatMap {
        one.read([zoomHand(direction > 0, 165)], time: 1.9 + Double($0) / 30)
      }
      precondition(events == [.begin(.pinch), .zoom(direction), .end])
      var two = Express(canvas: true)
      func pair(_ d: Double) -> [Joints] { [compact(150 - d * sign), compact(610 + d * sign)] }
      for i in 0..<90 {
        precondition(two.read(pair(Double(i % 5) - 2), time: 1 + Double(i) / 30).isEmpty)
      }
      precondition(two.read(pair(22), time: 4).contains(.zoom(direction)))
      // Two bursts of contact loss. Primary knuckles continue moving.
      var assistedPair = two
      for index in 1...9 {
        let sample = pair(22 + 6 * Double(index))
        var masked = sample
        if index % 3 != 0 {
          masked[0][8] = nil
          masked[1][4] = nil
          for hand in [0,1] { masked[hand][12] = nil; masked[hand][16] = nil }
        }
        let step = assistedPair.read(masked, time: 4 + Double(index)/30, backup: sample, backupAge: 0.016)
        precondition(step.contains(.zoom(direction)) && assistedPair.assisted == (index % 3 != 0))
        if index == 1 {
          var unsupported = two
          precondition(unsupported.read(masked, time:4.033, backup: sample, backupAge:0.04).isEmpty)
          precondition(unsupported.label == "Zoom paused")
          var released = two
          masked[0] = palm(150)
          precondition(released.read(masked, time:4.033, backup:sample).isEmpty && released.didRelease)
        }
      }
      var bounce = two
      precondition(bounce.read([palm(150),palm(610)],time:4.033).isEmpty && bounce.didRelease)
      precondition(bounce.read(pair(22),time:4.066).isEmpty)
      precondition(bounce.read(pair(0),time:4.099).isEmpty)
      precondition(bounce.read(pair(24),time:4.132).contains(.zoom(direction)))
      var blur = two
      var hiddenPair = pair(42)
      hiddenPair[0][8] = nil
      precondition(blur.read(hiddenPair, time: 4.033).isEmpty && !blur.didRelease)
      var aided = two
      precondition(
        aided.read(hiddenPair, time: 4.033, backup: pair(42)).contains(.zoom(direction))
          && aided.assisted)
      precondition(blur.zoomEvidence == "unconfirmedPinch")
      var longTips = hiddenPair
      for j in [12, 16, 20] {
        let w = longTips[0][0]!
        let span = max((w - longTips[0][9]!).length * 0.84, (longTips[0][5]! - longTips[0][17]!).length)
        longTips[0][j] = CGPoint(x:w.x,y:w.y - 1.75 * span)
      }
      var recovered = two, stale = two
      precondition(recovered.read(longTips,time:4.033,backup:pair(42),backupAge:0.022).contains(.zoom(direction)))
      precondition(recovered.assisted && recovered.zoomEvidence == "backupPinch")
      precondition(stale.read(longTips,time:4.033,backup:pair(42),backupAge:0.08).isEmpty)
      precondition(stale.label == "Zoom paused")
      var expired = blur
      var visibleRelease = blur
      precondition(expired.read(hiddenPair, time: 4.125).isEmpty && expired.didRelease)
      var opening = hiddenPair
      opening[1] = palm(610)
      precondition(visibleRelease.read(opening, time: 4.066).isEmpty && visibleRelease.didRelease)
      precondition(blur.read(pair(42), time: 4.066).isEmpty)
      precondition(blur.read(pair(50), time: 4.099).contains(.zoom(direction)))
      let large = two.zoomPixels
      precondition(two.read(pair(28), time: 4.033).contains(.zoom(direction)))
      precondition(large * sign > two.zoomPixels * sign && two.zoomPixels * sign > 0)
      let wheel = Desktop.zoomEvent(at: .zero, pixels: two.zoomPixels, scale: 1)!
      precondition(
        wheel.flags == .maskCommand
          && wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) * Int64(direction) > 0
          && wheel.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == 0)
      for i in 0..<30 {
        precondition(two.read(pair(28 + Double(i % 3) - 1), time: 4.066 + Double(i) / 30).isEmpty)
      }
      var turn = two
      precondition(turn.read(pair(14), time: 5.07).isEmpty)
      precondition(turn.read(pair(0), time: 5.11).contains(.zoom(-direction)))
      precondition(turn.zoomPixels * sign < 0)
      precondition(two.read(pair(0), time: 5.07).isEmpty)
      precondition(two.read([palm(150), palm(610)], time: 5.10).isEmpty && two.didRelease)
      precondition(two.read(pair(0), time: 5.15).isEmpty)
      precondition(two.read(pair(-26), time: 5.2).contains(.zoom(-direction)))
    }
    print(
      "Passed noisy one-hand holds, proportional two-hand Figma zoom, rest, return, release and direction switching."
    )
    precondition(
      Express.spacingPixels(from: 300, to: 340) == Express.spacingPixels(from: 600, to: 680))
    precondition(
      Express.spacingPixels(from: 300, to: 340) > Express.spacingPixels(from: 600, to: 640))
    for direction in [-1.0, 1.0] {
      func totalZoom(_ distance: Double) -> Double {
        var model = Express(canvas: true)
        _ = model.read([compact(100), compact(600)], time: 1)
        var total = 0.0
        for i in 1...6 {
          _ = model.read(
            [compact(100 - direction * distance), compact(600 + direction * distance)],
            time: 1 + Double(i) / 30)
          let (a, b) = Desktop.splitZoom(model.zoomPixels, scale: 1.5)
          precondition(abs(a) <= 50 && abs(b) <= 50)
          total += (a + b) * direction
        }
        return total
      }
      precondition(totalZoom(100) > totalZoom(65) && totalZoom(65) > totalZoom(25))
      var released = Express(canvas: true)
      _ = released.read([compact(100), compact(600)], time: 1)
      _ = released.read(
        [compact(100 - direction * 100), compact(600 + direction * 100)], time: 1.033)
      precondition(
        released.read([palm(100), palm(600)], time: 1.066).isEmpty && released.zoomPixels == 0)
    }
    // IMG_0032: index and thumb separate while the middle finger remains bent.
    // The motion must not start a finger scroll, including after a missing tip.
    for canvas in [false, true] {
      var fingers = Express(canvas: canvas)
      var closed = DemoHand.points(CGPoint(x: 160, y: 0), .fist, 1)
      closed[8] = CGPoint(x: 139, y: -74)
      closed[4] = CGPoint(x: 133, y: -74)
      closed[20] = CGPoint(x: 182, y: -5)
      var wide = closed
      wide[8] = CGPoint(x: 149, y: -91)
      wide[4] = CGPoint(x: 18, y: 8)
      for first in [closed, wide] {
        var check = Express(canvas: canvas)
        for i in 0..<25 {
          var hand = first
          if (8...13).contains(i) { hand[4] = nil }
          precondition(check.read([hand], time: 1 + Double(i) / 30).isEmpty)
          if i <= 20 { precondition(!check.zoomReady) }
        }
        precondition(check.zoomReady)
      }
      var amounts = [0.0, 0.0]
      for i in 0..<55 {
        var hand = (24..<45).contains(i) ? wide : closed
        if i == 10 { hand[4] = nil }
        for action in fingers.read([hand], time: 1 + Double(i) / 30) {
          switch action {
          case .zoom(let d):
            precondition(i >= 24 && d == (i < 45 ? 1 : -1))
            amounts[i < 45 ? 0 : 1] += canvas ? abs(fingers.zoomPixels) : 1
          case .begin(.pinch), .end: break
          default: fatalError("Pinch switched gestures")
          }
        }
      }
      precondition(amounts.allSatisfy { abs($0 - (canvas ? 48 : 1)) < 0.001 })
    }
    print("Passed curled-finger opening, closing and thumb dropout.")
    for wide in [false, true] {
      for index in [0, 9] {
        var check = Express(canvas: true)
        for i in 0..<25 {
          var hand = zoomHand(wide)
          if (9...12).contains(i) { hand[index] = nil }
          precondition(check.read([hand], time: 1 + Double(i) / 30).isEmpty)
          if i < 21 { precondition(!check.zoomReady) }
        }
        precondition(check.zoomReady)
        let actions = (0..<10).flatMap {
          check.read([zoomHand(!wide)], time: 2 - 0.16 + Double($0) / 30)
        }
        precondition(actions.contains(.zoom(wide ? -1 : 1)))
        precondition(!actions.contains(.zoom(wide ? 1 : -1)))
      }
    }
    print("Passed interrupted palm holds in both canvas zoom directions.")
    // Up to three missing camera frames must not emit a zoom or erase a steady
    // hold. Losing the hand for longer should require a new hold.
    for wide in [false, true] {
      for gap in [2, 3, 4, 6] {
        var one = Express()
        for i in 0..<26 {
          let hands = (10..<(10 + min(gap, 3))).contains(i) ? [] : [zoomHand(wide)]
          precondition(one.read(hands, time: 1 + Double(i) / 30).isEmpty)
        }
        precondition(one.zoomReady)
        for i in 0..<gap {
          precondition(one.read([], time: 1 + Double(26 + i) / 30).isEmpty)
        }
        let result = (0..<9).flatMap {
          one.read([zoomHand(!wide)], time: 1 + Double(26 + gap + $0) / 30)
        }
        precondition(result == (gap <= 3 ? [.begin(.pinch), .zoom(wide ? -1 : 1), .end] : []))
      }
    }
    for gap in [5, 6, 7, 8, 9] {
      for wide in [false, true] {
        var held = Express()
        for i in 0..<26 {
          precondition(held.read([zoomHand(wide)], time: 1 + Double(i) / 30).isEmpty)
        }
        for i in 26..<(26 + gap) {
          precondition(held.read([], time: 1 + Double(i) / 30).isEmpty)
        }
        precondition(!held.zoomReady)
        let t = 1 + Double(26 + gap) / 30
        var flipped = held
        var shifted = held
        for i in 0..<9 {
          let stamp = t + Double(i) / 30
          precondition(flipped.read([zoomHand(!wide)], time: stamp).isEmpty)
          precondition(shifted.read([zoomHand(wide, 310)], time: stamp).isEmpty)
          precondition(!shifted.zoomReady && !flipped.zoomReady)
        }
        precondition(held.read([zoomHand(wide)], time: t).isEmpty)
        precondition(held.zoomReady == (gap <= 8))
        let commands = (1...9).flatMap {
          held.read([zoomHand(!wide)], time: t + Double($0) / 30)
        }
        precondition(commands == (gap <= 8 ? [.begin(.pinch), .zoom(wide ? -1 : 1), .end] : []))
      }
    }
    print("Passed suspended pinch recovery, mismatched returns and expiry.")
    // A fourth missing frame preserves a hold only on a matching return.
    for wide in [false, true] {
      var steady = Express()
      for i in 0..<26 {
        precondition(steady.read([zoomHand(wide)], time: 1 + Double(i) / 30).isEmpty)
      }
      for i in 26..<30 {
        precondition(steady.read([], time: 1 + Double(i) / 30).isEmpty)
      }
      var stale = steady
      precondition(stale.read([], time: 2).isEmpty && !stale.zoomReady)
      precondition(steady.read([zoomHand(wide)], time: 2).isEmpty && steady.zoomReady)
      let steps = (1...9).flatMap {
        steady.read([zoomHand(!wide)], time: 2 + Double($0) / 30)
      }
      precondition(steps == [.begin(.pinch), .zoom(wide ? -1 : 1), .end])
    }
    // When a visible transition precedes four missing samples, verify
    // the endpoint again. Returning at a distant wrist cancels the hold.
    for wide in [true, false] {
      var pinch = Express()
      for i in 0..<26 {
        precondition(pinch.read([zoomHand(wide)], time: 1 + Double(i) / 30).isEmpty)
      }
      precondition(pinch.read([zoomHand(!wide)], time: 1 + 26.0 / 30).isEmpty)
      for i in 27..<31 {
        precondition(pinch.read([], time: 1 + Double(i) / 30).isEmpty)
      }
      var shifted = pinch
      for i in 31..<39 {
        precondition(shifted.read([zoomHand(!wide, 310)], time: 1 + Double(i) / 30).isEmpty)
      }
      precondition(pinch.read([zoomHand(!wide)], time: 1 + 31.0 / 30).isEmpty)
      let events = (32..<40).flatMap {
        pinch.read([zoomHand(!wide)], time: 1 + Double($0) / 30)
      }
      precondition(events == [.begin(.pinch), .zoom(wide ? -1 : 1), .end])
    }
    // Repeated blackouts can separate the pose hold and the endpoint.
    // An endpoint seen just before the second loss must settle again.
    for wide in [true, false] {
      for gap in 5...8 {
        var zoom = Express()
        for i in 0..<32 {
          let hands = (10..<16).contains(i) ? [] : [zoomHand(wide)]
          precondition(zoom.read(hands, time: 1 + Double(i) / 30).isEmpty)
        }
        precondition(zoom.zoomReady)
        precondition(zoom.read([zoomHand(!wide)], time: 1 + 32.0 / 30).isEmpty)
        for i in 33..<(33 + gap) {
          precondition(zoom.read([], time: 1 + Double(i) / 30).isEmpty)
        }
        precondition(!zoom.zoomReady)
        let t = 1 + Double(33 + gap) / 30
        var shifted = zoom
        for i in 0..<9 {
          precondition(shifted.read([zoomHand(!wide, 310)], time: t + Double(i) / 30).isEmpty)
        }
        precondition(zoom.read([zoomHand(!wide)], time: t).isEmpty)
        let events = (1...8).flatMap {
          zoom.read([zoomHand(!wide)], time: t + Double($0) / 30)
        }
        precondition(events == [.begin(.pinch), .zoom(wide ? -1 : 1), .end])
      }
    }
    print("Passed repeated hold and endpoint loss in both pinch directions.")
    print("Passed interrupted pinch endpoints and displaced-hand rejection.")
    print("Passed one-hand zoom through short gaps and reset after tracking loss.")
    var gradual = Express(canvas: true)
    for i in 0...23 { _ = gradual.read([compact(160)], time: 1 + Double(i) / 30) }
    var halfway = compact(160)
    halfway[4] = CGPoint(x: 110, y: -51)
    // A visible midpoint may follow a second blackout. It reconnects
    // the gesture without moving the canvas on the first returning frame.
    for wide in [false, true] {
      for gap in 5...8 {
        var zoom = Express(canvas: true)
        for i in 0..<32 {
          let hands = (10..<16).contains(i) ? [] : [zoomHand(wide)]
          precondition(zoom.read(hands, time: 1 + Double(i) / 30).isEmpty)
        }
        precondition(zoom.zoomReady)
        for i in 32..<(32 + gap) {
          precondition(zoom.read([], time: 1 + Double(i) / 30).isEmpty)
        }
        let t = 1 + Double(32 + gap) / 30
        precondition(zoom.read([halfway], time: t).isEmpty && zoom.zoomReady)
        var pixels = 0.0
        for i in 1...9 {
          let actions = zoom.read([zoomHand(!wide)], time: t + Double(i) / 30)
          for case .zoom(let step) in actions {
            precondition(step == (wide ? -1 : 1))
            pixels += zoom.zoomPixels
          }
        }
        precondition(abs(pixels - (wide ? -48 : 48)) < 0.001)
      }
    }
    print("Passed repeated midpoint recovery and single-pulse zoom limits.")
    _ = gradual.read([halfway], time: 1.8)
    precondition(gradual.read([halfway], time: 1.85).contains(.zoom(1)))
    let firstAmount = gradual.zoomPixels
    precondition(firstAmount > 0 && firstAmount < 48)
    _ = gradual.read([zoomHand(true)], time: 1.88)
    precondition(gradual.read([zoomHand(true)], time: 1.93).contains(.zoom(1)))
    precondition(abs(gradual.zoomPixels + firstAmount - 48) < 0.001)
    print(
      "Passed gradual zoom, spacing ratio, paused reversal, backup pinch and window toss retention."
    )
    var cancelled = Express()
    for i in 0...23 { _ = cancelled.read([compact(160)], time: 1 + Double(i) / 30) }
    precondition(cancelled.zoomReady)
    precondition(cancelled.read([compact(205)], time: 1.8).first == .begin(.fist))
    precondition(!cancelled.zoomReady)
    precondition(cancelled.read([zoomHand(true, 235)], time: 1.84) == [.end])
    for i in 0..<12 {
      precondition(cancelled.read([zoomHand(true, 235)], time: 1.87 + Double(i) / 30).isEmpty)
    }
    print("Passed deliberate hold zoom in and out, short hold rejection and drag cancellation.")
    var overlap = Express()
    precondition(overlap.read([palm(100), palm(110)], time: 1).isEmpty)
    precondition(overlap.read([palm(60), palm(150)], time: 1.033).isEmpty)
    var switcher = Express()
    _ = switcher.read([index(0)], time: 1)
    var returning = index(35)
    returning = returning.map { $0.map { $0 + CGPoint(x: 45, y: 0) } }
    precondition(switcher.read([returning], time: 1.033).isEmpty)
    precondition(switcher.read([index(60)], time: 1.066).isEmpty)
    print("Passed zoom dropout, overlapping hands and sideways return.")
    // Start zoom, then point with a still hand. A brief tremor must do nothing.
    var handoff = Express()
    _ = handoff.read([compact(50), compact(500)], time: 1)
    precondition(handoff.read([compact(0), compact(560)], time: 1.04).contains(.zoom(1)))
    for i in 0..<3 {
      precondition(handoff.read([index(Double(i % 2) * 3)], time: 1.07 + Double(i) / 30).isEmpty)
    }
    let next = handoff.read([index(28)], time: 1.17)
    precondition(next.first == .begin(.two))
    // First closed pose ends the scroll. It should also provide the anchor.
    precondition(handoff.read([compact(160)], time: 1.21) == [.end])
    precondition(handoff.read([compact(200)], time: 1.245).first == .begin(.fist))
    precondition(handoff.read([], time: 1.28).isEmpty && handoff.active == .fist)
    print("Passed rapid zoom to scroll, tremor rejection and scroll to sweep.")
    precondition(Desktop.figmaDocument(url: "https://www.figma.com/design/example/page", title: ""))
    precondition(
      !Desktop.figmaDocument(url: "https://figma.com.example.org/design/x", title: "Page – Figma"))
    precondition(Desktop.figmaDocument(url: nil, title: "Page – Figma - Google Chrome"))
    precondition(!Desktop.figmaDocument(url: nil, title: "Figma search results"))
    precondition(Desktop.figmaDocument(url:nil,title:"File – Figma - High memory usage - 1.0 GB - Google Chrome - Profile"))
    precondition(!Desktop.figmaDocument(url:"https://example.org/",title:"File – Figma - High memory usage - 964 MB - Google Chrome"))
    for scale in [0.55,1,1.5] {
      for amount in -64...64 {
        let packets = Desktop.zoomPackets(Double(amount),scale:scale)
        precondition(packets.reduce(0,+) == Int((Double(amount)*scale).rounded()))
        precondition(packets.allSatisfy { $0*amount > 0 && abs($0) <= 50 })
      }
    }
    print("Passed complete per-frame zoom delivery across all sensitivities")
    let lg = CGRect(x: -3440, y: 0, width: 3440, height: 1440)
    let anchor = Desktop.canvasAnchor(lg, displays: [lg])!
    precondition(lg.contains(anchor))
    for delta in [CGPoint(x: 1900, y: -920), CGPoint(x: -2300, y: 1450), CGPoint(x: 0, y: 350)] {
      let event = Desktop.canvasEvent(at: anchor, delta: delta)!
      precondition(event.location == anchor && event.type == .scrollWheel)
      precondition(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == Int64(delta.y))
      precondition(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == Int64(delta.x))
      precondition(event.getIntegerValueField(.scrollWheelEventIsContinuous) == 1)
    }
    for sign in [-1.0, 1.0] {
      let vertical = compact(160).map { $0.map { $0 + CGPoint(x: 0, y: sign * 45) } }
      var pan = Express(canvas: true)
      _ = pan.read([compact(160)], time: 1)
      let result = pan.read([vertical], time: 1.033)
      guard case .move(let pos) = result.last, pos.y * sign > 0 else {
        fatalError("Vertical canvas stroke")
      }
      precondition(pan.read([], time: 1.066).isEmpty && pan.active == .fist)
      var windows = Express()
      _ = windows.read([compact(160)], time: 1)
      precondition(windows.read([vertical], time: 1.033).first == .begin(.fist))
    }
    print("Passed Figma detection, visible anchor, two-axis pan and vertical grips.")
    var model = Natural()
    var clock = 1.0
    func sample(_ type: String, _ x: Double = 0, _ y: Double = 0) -> [Action] {
      clock += 1 / 30.0
      var p = DemoHand.points(CGPoint(x: x, y: y), type == "grab" ? .fist : .open, 1)
      if type == "fan" { p[4] = CGPoint(x: x - 118, y: y + 6) }
      if type == "gather" {
        for i in [4, 8, 12, 16, 20] { p[i] = CGPoint(x: x + Double(i), y: y - 51) }
      }
      if type == "flat" {
        p[4] = CGPoint(x: x - 70, y: y - 41)
        p[8] = CGPoint(x: x - 24, y: y - 110)
        p[20] = CGPoint(x: x + 25, y: y - 100)
      }
      return model.read(p, time: clock)
    }
    for _ in 0..<5 { _ = sample("gather") }
    precondition((0..<6).flatMap { _ in sample("fan") }.isEmpty)
    for _ in 0..<12 { _ = sample("fan") }
    precondition((0..<20).flatMap { _ in sample("gather") }.isEmpty)
    _ = model.reset()
    for _ in 0..<6 { _ = sample("fan") }
    for i in 0..<60 { precondition(sample("grab", Double(i % 3)).isEmpty) }
    let pull = (1...6).flatMap { sample("grab", Double($0) * 6) }
    precondition(pull.contains(.begin(.fist)))
    precondition(model.read([], time: clock + 0.01) == [.end])
    for direction in [1.0, -1.0] {
      _ = model.reset()
      let page = (0...10).flatMap { sample("flat", 0, Double($0) * direction * 5) }
      guard case .move(let v) = page.last else { fatalError("No scroll") }
      precondition(v.y * direction > 0 && v.x == 0)
      precondition(sample("fan") == [.end])
    }
    print("Passed quiet one-hand release, steady grip, motion, release and both scroll directions.")
    for scale in [0.42, 0.7, 1.0, 2] {
      for flip in [1.0, -1.0] {
        var engine = GestureEngine()
        var t = 0.0
        func feed(_ pose: Pose, _ x: Double = 0, _ g: Double = 1.0) -> [Action] {
          t += 1.0 / 24
          let raw = DemoHand.points(CGPoint(x: 200, y: 200), pose, g).map {
            $0.map { CGPoint(x: ($0.x * flip + x) * scale, y: $0.y * scale) }
          }
          guard let h = Hand(raw), h.pose == pose else {
            fatalError("Failed to classify \(pose), \(g)")
          }
          return engine.read(h, time: t)
        }
        func hold(_ pose: Pose, _ x: Double = 0, _ g: Double = 1.0) -> [Action] {
          (0..<10).flatMap { _ in feed(pose, x, g) }
        }
        precondition(hold(.fist).isEmpty)
        precondition(hold(.open).isEmpty && engine.ready)
        precondition(hold(.fist) == [.begin(.fist)])
        for n in 0...35 { precondition(feed(.fist, n % 2 == 0 ? 1 : -1).isEmpty) }
        let moves = hold(.fist, 84)
        guard case .move(let d) = moves.last else { fatalError("No movement") }
        precondition(d.x > 440 && d.x < 460 && abs(d.y) < 0.1)
        precondition(feed(.open) == [.end])
        _ = hold(.open)
        precondition(hold(.pinch, 0, 0.25) == [.begin(.pinch)])
        precondition(hold(.pinch, 0, 0.3).isEmpty)
        precondition(hold(.pinch, 0, 1.1) == [.zoom(1)])
        precondition(hold(.pinch, 0, 0.35) == [.zoom(-1)])
        precondition(engine.read(nil, time: t + 0.01) == [.end])
        _ = hold(.open)
        precondition(hold(.two) == [.begin(.two)])
        precondition(engine.read(Hand(palm: .zero, size: 80, pose: .two), time: t + 0.5) == [.end])
      }
    }
    // A tucked index knuckle should not cancel a fist, even if the ring
    // knuckle disappears too. An unobserved wrist must never move the target.
    var occluded = DemoHand.points(.zero, .fist, 1)
    occluded[5] = nil
    occluded[13] = nil
    precondition(Hand(occluded)?.pose == .fist)
    var tracking = GestureEngine()
    var time = 0.0
    for frame in 0..<30 {
      time += 1.0 / 30
      let p = DemoHand.points(
        CGPoint(x: max(0, frame - 20) * 5, y: 0), frame < 10 ? .open : .fist, 1)
      let h = tracking.resolve(p, time: time)
      _ = tracking.read(h, time: time)
    }
    precondition(tracking.active == .fist)
    var blur = DemoHand.points(CGPoint(x: 50, y: 0), .fist, 1)
    blur[9] = nil
    precondition(tracking.resolve(blur, time: time + 0.04)?.pose == .fist)
    precondition(tracking.resolve(blur, time: time + 0.12) == nil)
    blur[0] = nil
    precondition(tracking.resolve(blur, time: time + 0.04) == nil)
    precondition(tracking.read(nil, time: time + 0.05) == [.end])
    precondition(tracking.resolve([], time: time + 0.1) == nil)
    print("Passed knuckle occlusion, short blur, expired fallback and wrist loss.")
    let r = CGRect(x: -3440, y: -260, width: 3440, height: 1440)
    let checkLG = CGRect(x: -3440, y: -375, width: 3440, height: 1410)
    let chrome = CGSize(width: 860, height: 620)
    let bottom = CGPoint(x: -2150, y: 415)
    let laptop = CGRect(x: 0, y: 0, width: 1500, height: 900)
    func position(_ x: Double, _ y: Double) -> CGPoint {
      Desktop.dragPosition(CGPoint(x:x,y:y),start:bottom,size:chrome,screens:[checkLG,laptop])
    }
    precondition(position(-2150,558) == bottom)
    precondition(position(-2150,400).y == 400)
    precondition(position(-2150,-500).y == -375)
    precondition(position(-3600,100).x == -3440)
    precondition(position(-420,100).x == -420 && position(-360,100).x == -360)
    precondition(position(1000,100).x == 640)
    precondition(Desktop.dragPosition(CGPoint(x:100,y:650),start:.zero,size:chrome,
      screens:[laptop,CGRect(x:0,y:900,width:1500,height:900)]).y == 650)
    print("Passed Chrome bottom-edge overshoot, release and cross-display drag checks.")
    let q = Desktop.contain(CGPoint(x: -2900, y: -120), CGSize(width: 800, height: 600), r)
    precondition(q.x == -2900 && q.y == -120)
    let edge = Desktop.contain(CGPoint(x: -6000, y: -1000), CGSize(width: 800, height: 600), r)
    precondition(edge.x == -4144 && edge.y == -260)
    try? "tests passed".write(
      to: URL.moviesDirectory.appending(path: "AirGrip/tests-result.txt"), atomically: false, encoding: .utf8)
    print(
      "Passed 4 distances × 2 hands, neutral lock, jitter, grab, release, both zoom directions, scroll, signal loss and external display bounds."
    )
  }
}
