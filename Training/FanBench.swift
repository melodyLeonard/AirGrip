import Foundation
@main struct FanBench {
  struct Frame: Decodable { let t: Double; let hands: [[[Double]]] }
  static func main() throws {
    for path in CommandLine.arguments.dropFirst() {
      let rows = try Data(contentsOf: URL(fileURLWithPath: path)).split(separator: 10).map {
        try JSONDecoder().decode(Frame.self,from:Data($0))
      }
      let apps = ProcessInfo.processInfo.environment["APPS"] != nil
      var model = Express(canvas: !apps), router = SwipeRouter()
      model.continuousFan = !apps
      model.appFan = apps
      var total = 0, count = 0, last = -1.0
      var groups = [String]()
      for row in rows {
        let hands: [Joints] = row.hands.map { $0.map { $0[2] < 0.32 ? nil : CGPoint(x:$0[0],y:$0[1]) } }
        let drag = model.active == .fist
        let events = model.read(hands,time:row.t,windowThrows:apps)
        let actions = router.route(events,hands:hands,time:row.t,dragging:drag || model.active == .fist)
        guard model.singleZoomStep != nil else { continue }
        for case .zoom(let d) in actions {
          let pixels = apps ? d : Int(model.zoomPixels)
          precondition(pixels * d > 0)
          if row.t-last > 0.32 || total*d < 0 {
            if count > 0 {groups.append("\(total)/\(count)")}
            total = 0; count = 0
          }
          last = row.t
          total += pixels; count += 1
          if ProcessInfo.processInfo.environment["TRACE"] != nil { print(row.t,pixels,model.fanReady) }
        }
      }
      if count > 0 {groups.append("\(total)/\(count)")}
      print(URL(fileURLWithPath:path).lastPathComponent,groups.joined(separator:" "))
    }
  }
}
