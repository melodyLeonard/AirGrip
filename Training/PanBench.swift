import Foundation

private struct Frame: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct PanBench {
  static func main() throws {
    let rows = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])).split(
      separator: 10
    ).map { try JSONDecoder().decode(Frame.self, from: Data($0)) }
    for canvas in [false, true] {
      var model = Express(canvas: canvas)
      var pan = CanvasPan()
      var last = CGPoint.zero
      var total = CGPoint.zero
      var active = false
      var sum = CGPoint.zero
      for r in rows {
        let hands: [Joints] = r.hands.map {
          $0.map { q in q[2] >= 0.32 ? CGPoint(x: q[0], y: q[1]) : nil }
        }
        for event in model.read(hands, time: r.t) {
          switch event {
          case .begin(let p):
            active = p == .fist
            last = .zero
            pan = CanvasPan()
            if p != .pinch { print(canvas, r.t, p, model.label) }
          case .end:
            if active { print("end", r.t, Int(sum.x), Int(sum.y)) }
            sum = .zero
            active = false
          case .move(let q):
            if active {
              let d = canvas ? pan.delta(q, time: r.t) : q - last
              sum.x += min(0, d.x)
              sum.y += max(0, d.x)
              total.x += min(0, d.x)
              total.y += max(0, d.x)
              last = q
            }
          default: break
          }
        }
      }
      print("canvas", canvas, "left/right", Int(total.x), Int(total.y))
    }
  }
}
