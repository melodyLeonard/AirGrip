// Replays landmark clips only inside the dedicated, foreground browser test window.
import AppKit
import ApplicationServices
private struct Frame: Decodable { let t:Double; let hands:[[[Double]]] }
@main struct BrowserCheck {
  static func main() throws {
    let dir = Bundle.main.bundleURL.deletingLastPathComponent()
    func file(_ name:String)->URL { dir.appendingPathComponent(name) }
    func read(_ name:String)->String { (try? String(contentsOf:file(name),encoding:.utf8))?.trimmingCharacters(in:.whitespacesAndNewlines) ?? "" }
    func log(_ items:Any...) {
      let line = ([String(Date().timeIntervalSince1970)] + items.map{String(describing:$0)}).joined(separator:" ")
      print(line); fflush(stdout)
    }
    func wait(_ seconds: Double) {
      if seconds > 0 { RunLoop.main.run(until: Date(timeIntervalSinceNow:seconds)) }
    }
    _ = NSApplication.shared
    let start = Date()
    log("trusted",AXIsProcessTrusted())
    while !AXIsProcessTrusted() || read("ready").isEmpty {
      if Date().timeIntervalSince(start)>300 { return }
      wait(0.25)
    }
    guard let pid = Int32(read("ready")), let app = NSRunningApplication(processIdentifier:pid),
      app.bundleIdentifier == "com.google.Chrome" else {log("bad PID");return}
    let ax = AXUIElementCreateApplication(pid)
    func attr(_ obj:AXUIElement,_ key:String)->CFTypeRef? {
      var value:CFTypeRef?
      AXUIElementCopyAttributeValue(obj,key as CFString,&value)
      return value
    }
    let name = read("title")
    guard name.hasPrefix("AirGrip Local Check "), name.count>25 else {return}
    func current()->AXUIElement? {
      guard let w = attr(ax,kAXFocusedWindowAttribute), CFGetTypeID(w)==AXUIElementGetTypeID() else{return nil}
      let window = w as! AXUIElement
      guard (attr(window,kAXTitleAttribute) as? String)?.contains(name)==true else{return nil}
      return window
    }
    log("waiting",pid)
    for _ in 0..<120 {
      if app.isActive && current() != nil {break}
      wait(0.25)
    }
    guard app.isActive, let target=current() else {log("window not ready");return}
    func check() {
      guard app.isActive, let win = current(), CFEqual(win,target),
        !CGEventSource.keyState(.combinedSessionState,key:53) else {log("focus lost or stopped");exit(1)}
    }
    func location()->CGPoint {
      var origin=CGPoint.zero
      if let value=attr(target,kAXPositionAttribute) { AXValueGetValue(value as! AXValue,.cgPoint,&origin) }
      return origin
    }
    var center=location()
    var size=CGSize.zero
    if let v=attr(target,kAXSizeAttribute) {AXValueGetValue(v as! AXValue,.cgSize,&size)}
    if let screen=NSScreen.screens.first(where:{$0.localizedName.lowercased().contains("lg")}),
       let n=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
      let rect=CGDisplayBounds(n.uint32Value)
      center=CGPoint(x:rect.midX-size.width/2,y:rect.midY-size.height/2)
    }
    func recenter() {
      check()
      if let v=AXValueCreate(.cgPoint,&center) {AXUIElementSetAttributeValue(target,kAXPositionAttribute as CFString,v)}
      wait(0.23)
    }
    let cases:[(String,Double,Double,Bool)] = [
      ("pinch32",20.5,27.3,true),("zoom",0,5.6,true),("out",0,4.7,true),
      ("left",0,5.95,true),("right",0,6.5,true),("right",6.5,12.6,true),
      ("scroll",0,22.4,false),("down",0,21.3,false),("swipe",0,16.2,false),
      ("grab29",0,4.3,false),("grab30",0,3.5,false),("grab31",0,5,false),
      ("grab31",17.55,21.25,false),("grab31",31.3,35.5,false),
      ("stage0",6,10,true),("stage1",11,16.3,false),("stage2",15,20,false),
      ("stage3",21,28,false),("stage4",12,16,true),("stage5",24,31,true),
      ("stage6",14,26,true),("stage7",5,9,true),("phone4",7.3,12,false)]
    let recheck = CommandLine.arguments.contains("--recheck")
    for version in (recheck ? [38] : [37,38]) {
      for (index,c) in cases.enumerated() {
        if recheck && [6,7,8,11].contains(index) { continue }
        if !recheck && index >= 14 {continue}
        let (clip,lo,hi,canvas)=c
        let rows=try Data(contentsOf:file(clip)).split(separator:10).map{try JSONDecoder().decode(Frame.self,from:Data($0))}.filter{$0.t>=lo && $0.t<=hi}
        guard let initial=rows.first else {continue}
        let d=Desktop()
        var old=Express37(canvas:canvas), model=Express(canvas:canvas), router=SwipeRouter()
        recenter()
        log("begin",version,index,clip,lo,location())
        try "\(version) · \(clip) · \(index)".write(to:file("case"),atomically:true,encoding:.utf8)
        wait(0.32)
        let origin=ProcessInfo.processInfo.systemUptime-initial.t
        var pos=location()
        for f in rows {
          wait(origin+f.t-ProcessInfo.processInfo.systemUptime)
          check()
          let h:[Joints]=f.hands.map{$0.map{$0[2]<0.32 ? nil : CGPoint(x:$0[0],y:$0[1])}}
          let drag=(version==37 ? old.active : model.active) == .fist
          let input = version==37 ? old.read(h,time:f.t,windowThrows:!canvas) : model.read(h,time:f.t,windowThrows:!canvas)
          let acts=router.route(input,hands:h,time:f.t,dragging:drag || (version==37 ? old.active : model.active) == .fist)
          let mode:Profile=canvas ? .design : .windows
          if router.swipe != 0 {check(); if let e=d.swipe(router.swipe,mode:mode){log(e);return}}
          for a in acts {
            check()
            if !canvas && (a == .begin(.pinch) || a == .zoom(1) || a == .zoom(-1)) {log("unexpected zoom");continue}
            log("action",f.t,a)
            if let err=d.perform(a,mode,time:f.t,released:version==37 ? old.canFling : model.canFling,
              releaseTravel:version==37 ? old.releaseTravel : model.releaseTravel,
              measuredThrow:version==37 ? old.measuredThrow : model.measuredThrow,
              partialMove:version==37 ? old.wristMoved || old.backupMoved : model.wristMoved || model.backupMoved,
              zoomPixels:version==37 ? old.zoomPixels : model.zoomPixels) {log("error",err);d.end();break}
          }
          let next=location()
          if next != pos {log("position",next);pos=next}
        }
        wait(0.68);check();d.end()
        log("finish",version,index,clip,"pixels",d.wheelInPixels,d.wheelOutPixels,"pixels delivered and requested",d.zoomDelivered,d.zoomRequested,"pans",d.panUpdates,"page",d.pageUpdates,"moves",d.windowMoves,"landed UDLR",d.landedUp,d.landedDown,d.landedLeft,d.landedRight,location())
      }
    }
    recenter();log("done")
  }
}
