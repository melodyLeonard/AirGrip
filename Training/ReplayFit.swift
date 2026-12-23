import Foundation

// Offline, deterministic black-box fitting. No camera, screen or input APIs.
struct LandmarkFrame: Decodable {
  let stage, attempt: Int
  let video: Double
  let hands: [[[Double]]]
}
struct Boundary: Decodable {
  let status: String
  let index, attempt: Int
}
struct Tick {
  var t: Double
  var hands: [Joints]
}
struct Event {
  var kind: Int  // grab, scroll, zoom in, zoom out
  var t: Double
  var offset = CGPoint.zero
  var travel = 0.0
}
struct Generator {
  var state: UInt64
  mutating func next() -> Double {
    state &+= 0x9e37_79b9_7f4a_7c15
    var v = state
    v = (v ^ (v >> 30)) &* 0xbf58_476d_1ce4_e5b9
    v = (v ^ (v >> 27)) &* 0x94d0_49bb_1331_11eb
    return Double((v ^ (v >> 31)) >> 11) * 0x1p-53
  }
  mutating func signed() -> Double { next() * 2 - 1 }
}

let bounds: [(WritableKeyPath<MotionProfile, Double>, Double, Double)] = [
  (\.pinch, 0.34, 0.50), (\.stride, 0.235, 0.36), (\.knuckle, 0.15, 0.255), (\.speed, 0.064, 0.129),
  (\.lateral, 0.17, 0.35), (\.cooldown, 0.10, 0.36), (\.extensionMin, 1.47, 1.74),
  (\.middleMax, 1.13, 1.4),
  (\.bend, 0.105, 0.22), (\.wrist, 0.08, 0.2), (\.stroke, 0.165, 0.27), (\.fingerGap, 0.18, 0.46),
  (\.separation, 1.40, 2.5), (\.reversal, 0.90, 1.32), (\.zoomStep, 0.59, 0.79),
]
func variant(_ original: [Tick], _ rng: inout Generator) -> ([Tick], Double, Bool) {
  let scale = 0.90 + 0.22 * rng.signed()
  let time = 1 + 0.16 * rng.signed()
  let noise = 0.4 + 3.1 * rng.next()
  let lost = 0.055 * rng.next()
  let skip = 0.12 * rng.next()
  let mirror = rng.next() < 0.5
  var out = [Tick]()
  for frame in original {
    if rng.next() < skip { continue }
    var h = [Joints]()
    for hand in frame.hands {
      if rng.next() < lost * 0.38 { continue }
      let x = rng.signed() * noise
      let y = rng.signed() * noise
      h.append(
        hand.map { q -> CGPoint? in
          guard let p = q, rng.next() >= lost else { return nil }
          return CGPoint(
            x: 960 + ((p.x - 960) * (mirror ? -1 : 1) + x + noise * rng.signed()) * scale,
            y: 540 + ((p.y - 540) + y + noise * rng.signed()) * scale)
        })
    }
    if h.count == 2 && rng.next() < 0.5 { h.reverse() }
    out.append(Tick(t: frame.t * time + 0.003 * rng.signed(), hands: h))
  }
  return (out, time, mirror)
}
func detect(_ p: MotionProfile, _ clip: [Tick], _ clock: Double = 1) -> [Event] {
  var model = Express(profile: p)
  var result = [Event]()
  for f in clip {
    for a in model.read(f.hands, time: f.t + 1) {
      switch a {
      case .begin(let k):
        if k != .pinch { result.append(Event(kind: k == .fist ? 0 : 1, t: f.t / clock)) }
      case .zoom(let z): result.append(Event(kind: z > 0 ? 2 : 3, t: f.t / clock))
      case .move(let d):
        let i = result.count - 1
        if i >= 0 {
          let old = result[i].offset
          result[i].travel += (d - old).length
          result[i].offset = d
        }
      case .end: break
      }
    }
  }
  return result
}
struct Metric {
  var miss = 0, extra = 0, wrong = 0, matched = 0
  var lag = 0.0, error = 0.0, jitter = 0.0
  var loss: Double {
    Double(miss) * 1.25 + Double(extra) * 1.65 + Double(wrong) * 7 + lag * 3 + error * 0.25 + jitter
      * 0.35
  }
  mutating func add(_ events: [Event], _ ref: [Event], _ stage: Int) {
    var used = Set<Int>()
    for e in events {
      if stage == 0 || stage == 7 || stage == 1 && e.kind != 0 || stage == 2 && e.kind != 1
        || stage == 4 && e.kind < 2
      {
        wrong += 1
        continue
      }
      var best = 0.23
      var index: Int?
      for (i, r) in ref.enumerated() where e.kind == r.kind && !used.contains(i) {
        let delta = abs(e.t - r.t)
        if delta < best {
          best = delta
          index = i
        }
      }
      guard let i = index else {
        extra += 1
        continue
      }
      used.insert(i)
      let r = ref[i]
      matched += 1
      lag += max(0, e.t - r.t)
      if e.kind < 2 {
        let norm = max(60, r.travel)
        error += min(3, (e.offset - r.offset).length / norm)
        jitter += min(3, max(0, e.travel - r.travel) / norm)
      }
    }
    miss += ref.count - used.count
  }
}
struct Sample {
  let stage: Int
  let clip: [Tick]
  let expected: [Event]
  let rate: Double
}
func evaluate(_ p: MotionProfile, _ data: [Sample]) -> Metric {
  var m = Metric()
  for s in data { m.add(detect(p, s.clip, s.rate), s.expected, s.stage) }
  return m
}
func augment(_ original: [Sample], _ seed: UInt64, _ n: Int) -> [Sample] {
  var rng = Generator(state: seed)
  var all = [Sample]()
  for _ in 0..<n {
    for s in original {
      let (clip, rate, mirror) = variant(s.clip, &rng)
      var expected = s.expected
      if mirror {
        for i in expected.indices { expected[i].offset.x *= -1 }
      }
      all.append(Sample(stage: s.stage, clip: clip, expected: expected, rate: rate))
    }
  }
  return all
}
@main struct Fit {
  static func main() throws {
    let args = CommandLine.arguments
    guard args.count >= 4, let seconds = Double(args[2]) else {
      print(
        "fit trace.jsonl seconds output.json [validation trials] [finalist log] [prior joint tracks ...]"
      )
      return
    }
    let file = URL(fileURLWithPath: args[3])
    let raw = try Data(contentsOf: URL(fileURLWithPath: args[1]))
    let decoder = JSONDecoder()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    var trials = [Int: [Int: [Tick]]]()
    var accepted = [Int: Int]()
    for line in raw.split(separator: 10) {
      let data = Data(line)
      if let row = try? decoder.decode(LandmarkFrame.self, from: data) {
        let h: [Joints] = row.hands.map {
          $0.map { $0.count == 2 && $0[0] >= 0 ? CGPoint(x: $0[0], y: $0[1]) : nil }
        }
        trials[row.stage, default: [:]][row.attempt, default: []].append(
          Tick(t: row.video, hands: h))
      } else if let b = try? decoder.decode(Boundary.self, from: data), b.status == "accepted" {
        accepted[b.index] = b.attempt
      }
    }
    let base = MotionProfile()
    let samples = (0..<8).compactMap { k -> Sample? in
      guard let attempt = accepted[k], let frames = trials[k]?[attempt] else { return nil }
      return Sample(stage: k, clip: frames, expected: detect(base, frames), rate: 1)
    }
    guard samples.count == 8 else {
      print("Need all eight accepted cases")
      exit(2)
    }
    let train = samples.filter { [0, 1, 2, 4, 7].contains($0.stage) }
    let test = samples.filter { [3, 5, 6].contains($0.stage) }
    let start = ProcessInfo.processInfo.systemUptime
    func elapsed() -> Double { ProcessInfo.processInfo.systemUptime - start }
    func log(_ s: String) {
      print(Int(elapsed()), s)
      fflush(stdout)
    }
    var best = base
    var rng = Generator(state: 482175)
    var rounds = 0
    if seconds > 0 {
      var fixed = augment(train, 1943, 12)
      var epoch = 0
      var finalists = [base]
      var score = evaluate(base, fixed).loss
      log("reference score \(score)")
      try encoder.encode(best).write(to: file, options: .atomic)
      while elapsed() < seconds {
        if Int(elapsed() / 180) > epoch {
          finalists.append(best)
          epoch += 1
          fixed = augment(train, UInt64(1943 + epoch), 12)
          best = epoch % 2 == 0 ? base : best
          score = evaluate(best, fixed).loss + evaluate(best, train).loss * 8
          log("new pool \(epoch)")
        }
        rounds += 1
        var candidate = best
        let radius = 0.04 + rng.next() * 0.50
        for _ in 0...Int(rng.next() * 4) {
          let (key, lo, hi) = bounds[Int(rng.next() * Double(bounds.count))]
          candidate[keyPath: key] = min(
            hi, max(lo, candidate[keyPath: key] + radius * rng.signed() * (hi - lo)))
        }
        let clean = evaluate(candidate, train)
        if clean.wrong == 0 && clean.miss == 0 && clean.extra == 0 && clean.error < 3
          && clean.jitter < 1.6
        {
          let noisy = augment(train, rng.state, 3)
          if evaluate(candidate, noisy).loss <= evaluate(best, noisy).loss {
            let value = evaluate(candidate, fixed).loss + clean.loss * 8
            if value < score - 0.001 {
              let unseen = augment(train, rng.state ^ 0xab7461, 8)
              if evaluate(candidate, unseen).loss <= evaluate(best, unseen).loss {
                score = value
                best = candidate
                try encoder.encode(best).write(to: file, options: .atomic)
                log(
                  "improved \(rounds) \(score) \(String(decoding:try encoder.encode(best),as:UTF8.self))"
                )
              }
            }
          }
        }
        if rounds % 500 == 0 { log("tried \(rounds) score \(score)") }
      }
      finalists.append(best)
      let select = augment(train, 524384, 80)
      var lowest = Double.infinity
      for profile in finalists {
        let check = evaluate(profile, select)
        let loss = check.loss + evaluate(profile, train).loss * 40
        log("selection \(loss) \(String(decoding:try encoder.encode(profile),as:UTF8.self))")
        if loss < lowest {
          lowest = loss
          best = profile
        }
      }
      try encoder.encode(best).write(to: file, options: .atomic)
    } else if args.count > 5 {
      // Evaluate each family independently. A better noise score cannot justify
      // an extra command, a lost start or a delayed clean stroke.
      let logText = try String(contentsOfFile: args[5], encoding: .utf8)
      var candidates = [MotionProfile]()
      for line in logText.split(separator: "\n") where line.contains(" selection ") {
        guard let i = line.firstIndex(of: "{") else { continue }
        let p = try decoder.decode(MotionProfile.self, from: Data(line[i...].utf8))
        candidates.append(p)
      }
      guard !candidates.isEmpty else {
        print("Missing finalists")
        exit(2)
      }
      // Check older motion traces before ranking settings. Their absolute time
      // offsets and gesture order never enter the live recognizer.
      struct Archive: Decodable {
        let t: Double
        let hands: [[[Double]]]
      }
      var archives = [Sample]()
      for path in args.dropFirst(6) {
        let raw = try Data(contentsOf: URL(fileURLWithPath: path))
        let clip = try raw.split(separator: 10).map { line -> Tick in
          let row = try decoder.decode(Archive.self, from: Data(line))
          let hands: [Joints] = row.hands.map { hand in
            hand.map { $0.count == 3 && $0[2] >= 0.32 ? CGPoint(x: $0[0], y: $0[1]) : nil }
          }
          return Tick(t: row.t, hands: hands)
        }
        archives.append(Sample(stage: -1, clip: clip, expected: detect(base, clip), rate: 1))
      }
      let stress = augment(train, 54_368_732, 48)
      let safety = augment(test, 28_716_140, 32)
      let reference = evaluate(base, stress)
      let safetyReference = evaluate(base, safety)
      log("selection reference \(reference) switches \(safetyReference)")
      var lowest = reference.loss
      for candidate in candidates {
        for mask in 1...7 {
          for fraction in [1.0, 0.5, 0.25] {
            var p = base
            for (i, item) in bounds.enumerated() {
              let group = i < 4 ? 1 : i < 12 ? 2 : 4
              if mask & group == 0 { continue }
              let key = item.0
              let value =
                base[keyPath: key] + fraction * (candidate[keyPath: key] - base[keyPath: key])
              p[keyPath: key] = (value * 10000).rounded() / 10000
            }
            let clean = evaluate(p, samples)
            if clean.wrong + clean.miss + clean.extra > 0 || clean.lag > 0.11 || clean.jitter > 0.8
              || clean.error > 1.0
            {
              continue
            }
            let archive = evaluate(p, archives)
            if archive.miss + archive.extra > 0 || archive.lag > 0.070 || archive.jitter > 0.6 {
              continue
            }
            let score = evaluate(p, stress)
            if score.wrong > reference.wrong || score.miss > reference.miss
              || score.extra > reference.extra || score.jitter > reference.jitter
            {
              continue
            }
            let loss = score.loss + clean.loss * 40
            if loss >= lowest { continue }
            let check = evaluate(p, safety)
            if check.loss > safetyReference.loss || check.miss > safetyReference.miss
              || check.extra > safetyReference.extra
            {
              continue
            }
            best = p
            lowest = loss
            log(
              "accepted \(loss) \(score) switches \(check) \(String(decoding:try encoder.encode(best),as:UTF8.self))"
            )
          }
        }
      }
      try encoder.encode(best).write(to: file, options: .atomic)
    } else {
      best = try decoder.decode(MotionProfile.self, from: Data(contentsOf: file))
    }
    log("rounds \(rounds)")
    for set in [train, test] {
      for p in [base, best] { log("clean cases \(set.map{$0.stage}) \(evaluate(p,set))") }
      var before = Metric()
      var after = Metric()
      let n = args.count > 4 ? max(1, Int(args[4]) ?? 64) : 64
      for i in 0..<n {
        for s in augment(set, UInt64(75_963_261 + i), 1) {
          before.add(detect(base, s.clip, s.rate), s.expected, s.stage)
          after.add(detect(best, s.clip, s.rate), s.expected, s.stage)
        }
      }
      log("variants \(n) before \(before) after \(after)")
    }
  }
}
