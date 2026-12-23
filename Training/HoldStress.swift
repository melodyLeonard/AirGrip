import Foundation

@main struct HoldStress {
  static func main() {
    for dropout in [0.0, 0.08, 0.16] {
      for direction in [1, -1] {
        var good = 0
        var wrong = 0
        var grabs = 0
        var armed = 0
        for trial in 1...100 {
          var seed = UInt64(trial)
          func random() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Double(seed >> 32) / 4_294_967_296
          }
          var engine = Express(canvas: true)
          var ready = false
          var sent = false
          var unexpected = false
          var drag = false
          for i in 0..<55 {
            let p = CGPoint(x: 300 + sin(Double(i) / 8) * 4, y: 200 + cos(Double(i) / 7) * 4)
            var h = DemoHand.points(p, .open, 1)
            h[4] = p + CGPoint(x: -118, y: 6)
            let u = min(1, max(0, Double(i - 30) / 10))
            let amount = direction > 0 ? u : 1 - u
            for j in [4, 8, 12, 16, 20] {
              let closed = p + CGPoint(x: Double(j), y: -51)
              h[j] = closed + (h[j]! - closed) * amount
            }
            h = h.map { $0.map { $0 + CGPoint(x: random() * 4 - 2, y: random() * 4 - 2) } }
            for j in [4, 8, 12, 20] where random() < dropout { h[j] = nil }
            let events = engine.read([h], time: 1 + Double(i) / 30)
            if engine.zoomReady { ready = true }
            for event in events {
              if case .zoom(let z) = event {
                if z == direction && i >= 30 { sent = true } else { unexpected = true }
              }
              if event == .begin(.fist) { drag = true }
            }
          }
          if ready { armed += 1 }
          if sent { good += 1 }
          if unexpected { wrong += 1 }
          if drag { grabs += 1 }
        }
        print(
          dropout, direction, "ready", armed, "intended", good, "unexpected", wrong, "grabs", grabs)
      }
    }
  }
}
