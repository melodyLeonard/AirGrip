import Foundation

// Run the same landmark pairs and elapsed timing as foreground Figma replay,
// inspecting unfiltered events as well as the requested zoom family.
@main struct VerifyZoom {
  struct Frame: Decodable {
    let t: Double
    let hands: [[[Double]]]
    let backup: [[[Double]]]?
    let skew: Double?
  }
  static func decode(_ points: [[[Double]]]) -> [Joints] {
    points.map { $0.map { $0[2] < 0.32 ? nil : CGPoint(x:$0[0],y:$0[1]) } }
  }
  static func main() throws {
    for arg in CommandLine.arguments.dropFirst() {
      let rows = try Data(contentsOf: URL(fileURLWithPath: arg)).split(separator:10).map {
        try JSONDecoder().decode(Frame.self, from:Data($0))
      }
      var model = Express(canvas:true), router = SwipeRouter()
      model.continuousFan = true
      var plus=0, minus=0, pair=0, other=0, helped=0, blocks=0, last = -1.0
      for row in rows {
        let hands=decode(row.hands)
        let drag=model.active == .fist
        let output=model.read(hands,time:row.t,backup:decode(row.backup ?? []),backupAge:abs(row.skew ?? 0))
        let events=router.route(output,hands:hands,time:row.t,dragging:drag || model.active == .fist)
        if model.assisted {helped+=1}
        for event in events {
          if case .begin(let pose)=event,pose != .pinch {other+=1}
          guard case .zoom(let d)=event else {continue}
          if row.t-last>0.32 {blocks+=1}
          if model.label == "Two-hand zoom" {pair+=1}
          if d>0 {plus+=1} else {minus+=1}
          last=row.t
        }
      }
      let name=URL(fileURLWithPath:arg).lastPathComponent
      print(name,"groups",blocks,"positive",plus,"negative",minus,"pair",pair,"assisted",helped,"other",other)
      switch name {
      case "extra": precondition(blocks==8 && plus==75 && minus==0 && other==0)
      case "masked33": precondition(blocks==8 && plus>0 && minus==0 && pair==0 && other==0 && helped>0)
      case "masked34": precondition(blocks==14 && minus>0 && plus==0 && pair==0 && other==0 && helped>0)
      case "maskedZoom": precondition(plus==117 && minus==0 && pair==plus && helped>=6)
      case "maskedOut": precondition(minus==90 && plus==0 && pair==minus && helped>0)
      case "grab29", "grab30", "grab31", "left", "right", "scroll", "down", "swipe", "throw":
        precondition(plus == 0 && minus == 0)
      default: break
      }
    }
  }
}
