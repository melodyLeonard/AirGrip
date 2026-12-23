import Foundation

private struct Frame: Decodable {
  let t: Double
  let hands: [[[Double]]]
}
@main struct SwipeBench {
  static func main() throws {
    for path in CommandLine.arguments.dropFirst() {
      var engine = Express()
      var router = SwipeRouter()
      var page = PageStroke()
      var count = 0
      var scrolling = false
      var fast = [0, 0]
      var slow = [0, 0]
      for line in try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10) {
        let f = try JSONDecoder().decode(Frame.self, from: Data(line))
        let hands: [Joints] = f.hands.map {
          $0.map { a in a[2] >= 0.32 ? CGPoint(x: a[0], y: a[1]) : nil }
        }
        let prior = engine.active
        let actions = engine.read(hands, time: f.t)
        let result = router.route(
          actions, hands: hands, time: f.t, dragging: prior == .fist || engine.active == .fist)
        if router.swipe != 0 {
          fast[router.swipe < 0 ? 0 : 1] += 1
          page = PageStroke()
          scrolling = false
        }
        for a in result {
          switch a {
          case .begin(let kind):
            scrolling = kind == .two
            page.begin()
          case .move(let q) where scrolling:
            let dy = Int(page.delta(q.y, time: f.t))
            if dy != 0 {
              slow[dy < 0 ? 0 : 1] += abs(dy)
              count += 1
            }
          case .end: scrolling = false
          default: break
          }
        }
      }
      print(
        URL(fileURLWithPath: path).lastPathComponent, "up/down flicks", fast, "slow updates", count,
        "slow travel", slow)
    }
  }
}
