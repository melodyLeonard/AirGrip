import Foundation

// Exercise realistic ordering, time offsets, and landmark losses. The second
// view is a transformed recording, not a second labelled observation.
@main struct CameraZoom {
  struct Frame: Decodable { let t: Double; let hands: [[[Double]]] }
  static func main() throws {
    for arg in CommandLine.arguments.dropFirst() {
      let rows = try Data(contentsOf: URL(fileURLWithPath: arg)).split(separator:10).map {
        try JSONDecoder().decode(Frame.self, from:Data($0))
      }
      let name = URL(fileURLWithPath:arg).lastPathComponent
      let paired = ["zoom","out"].contains(name)
      let sign = ["zoom","pinch33","rest33"].contains(name) ? 1 : -1
      for mode in ["clean","loss","late","blind","offset"] {
        var model = Express(canvas:true), router = SwipeRouter()
        model.continuousFan = true
        var updates=0, reversed=0, paused=0, assisted=0, other=0, blocks=0
        var travel=0.0, last = -1.0, previous = [Joints]()
        var strikes=0, injected=0
        for (i,row) in rows.enumerated() {
          var hands: [Joints] = row.hands.map { $0.map { $0[2] < 0.32 ? nil : CGPoint(x:$0[0],y:$0[1]) } }
          let original = hands
          let source = mode == "offset" ? previous : original
          let side: [Joints] = source.reversed().map { h in h.map { $0.map { $0 * 0.66 + CGPoint(x:20,y:8) } } }
          previous = original
          let before = injected
          if mode != "clean" {
            if paired {
              // Mimic the two reported runs of three ambiguous frames.
              if updates > 0 && injected < 6 && hands.count == 2 && [1,3,4,11,13,15].contains(i - strikes) {
                hands[0][8] = nil
                if injected < 3 { hands[1][4] = nil }
                else { hands[0][12] = nil; hands[0][16] = nil }
                injected += 1
              }
            } else {
              for j in hands.indices {
                if let a=hands[j][4],let b=hands[j][8], (a-b).length < 65 {
                  hands[j][4]=nil; hands[j][3]=nil
                }
                if i%7<2 { hands[j][20]=nil }
              }
            }
          }
          let t=row.t+500000
          let drag=model.active == .fist
          let output=model.read(hands,time:t,backup:mode=="blind" ? [] : side,backupAge:mode=="late" ? 0.08 : mode=="offset" ? 0.033 : 0)
          let events=router.route(output,hands:hands,time:t,dragging:drag || model.active == .fist)
          if mode == "loss" && injected > before {
            let distances = original.map { p -> String in
              guard let w=p[0],let m=p[9],let th=p[4],let finger=p[8] else {return "missing"}
              let s=max((w-m).length*0.84, (p[5] != nil && p[17] != nil ? (p[5]! - p[17]!).length : 0))
              return String(format:"%.2f/%.0f",(th-finger).length/s,s)
            }
            print(name,row.t,distances,model.label,model.zoomEvidence,Int(model.zoomPixels))
          }
          if model.label=="Zoom paused" {paused+=1}
          if model.assisted {assisted+=1}
          for event in events {
            if case .begin(let pose) = event,pose != .pinch {other+=1}
            guard case .zoom(let d)=event else {continue}
            if updates==0 {strikes=i}
            if t-last>0.32 {blocks+=1}
            if sign*d<0 {reversed+=1}
            travel+=abs(model.zoomPixels)
            updates+=1;last=t
          }
        }
        print(name,mode,"bursts",blocks,"updates",updates,"wrong",reversed,"pixels",Int(travel),"pause",paused,"aided",assisted,"other",other,"masked",injected)
      }
    }
  }
}
