import SwiftUI

let mint = Color(red: 0.39, green: 0.91, blue: 0.77)
let muted = Color(red: 0.66, green: 0.72, blue: 0.78)
let panel = Color(red: 0.10, green: 0.13, blue: 0.17)
let violet = Color(red: 0.65, green: 0.61, blue: 1)
struct HandView: View {
  let points: [CGPoint?]
  var body: some View {
    Canvas { c, s in
      let valid = points.compactMap { $0 }
      guard points.count == 21, !valid.isEmpty else { return }
      let xs = valid.map { $0.x }
      let ys = valid.map { $0.y }
      let mid = CGPoint(x: (xs.min()! + xs.max()!) / 2, y: (ys.min()! + ys.max()!) / 2)
      let scale = min(
        (s.width - 24) / max(90, xs.max()! - xs.min()!),
        (s.height - 24) / max(110, ys.max()! - ys.min()!))
      let mapped = points.map {
        $0.map { ($0 - mid) * scale + CGPoint(x: s.width / 2, y: s.height / 2) }
      }
      for chain in [
        [0, 1, 2, 3, 4], [0, 5, 6, 7, 8], [5, 9, 10, 11, 12], [9, 13, 14, 15, 16],
        [13, 17, 18, 19, 20], [17, 0],
      ] {
        for (i, j) in zip(chain, chain.dropFirst()) {
          if let a = mapped[i], let b = mapped[j] {
            var line = Path()
            line.move(to: a)
            line.addLine(to: b)
            c.stroke(
              line, with: .color(mint.opacity(0.65)),
              style: StrokeStyle(lineWidth: 3, lineCap: .round))
          }
        }
      }
      for (j, point) in mapped.enumerated() {
        if let point {
          let r: Double = j == 4 || j == 8 ? 5 : 3
          c.fill(
            Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
            with: .color(r > 3 ? violet : .white))
        }
      }
    }
  }
}

struct SceneView: View {
  @ObservedObject var d: Controller
  var body: some View {
    ZStack {
      Canvas { c, s in
        for x in stride(from: 10.0, to: s.width, by: 18) {
          for y in stride(from: 10.0, to: s.height, by: 18) {
            c.fill(
              Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)),
              with: .color(.white.opacity(0.15)))
          }
        }
      }
      if d.profile == .blender || d.profile == .alt {
        Canvas { c, s in
          let a = 0.58 + d.rotation.x
          let b = 0.38 + d.rotation.y
          let v = (0..<8).map { i -> (CGPoint, Double) in
            let x: Double = i & 1 == 0 ? -1 : 1
            let y: Double = i & 2 == 0 ? -1 : 1
            let z: Double = i & 4 == 0 ? -1 : 1
            let u = x * cos(a) + z * sin(a)
            let w = z * cos(a) - x * sin(a)
            let depth = w * cos(b) + y * sin(b)
            let p = CGPoint(x: u, y: y * cos(b) - w * sin(b)) * (58 / (1 - depth * 0.085))
            return (p + CGPoint(x: s.width / 2, y: s.height / 2), depth)
          }
          let faces = [
            [0, 1, 3, 2], [4, 5, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3], [0, 4, 5, 1], [2, 3, 7, 6],
          ]
          let colors = [violet, violet, mint, mint, Color.blue, Color.blue]
          let depths = faces.map { f in f.reduce(0.0) { $0 + v[$1].1 } }
          for i in faces.indices.sorted(by: { depths[$0] < depths[$1] }) {
            var p = Path()
            p.addLines(faces[i].map { v[$0].0 })
            p.closeSubpath()
            c.fill(p, with: .color(colors[i].opacity(0.52)))
            c.stroke(p, with: .color(.white.opacity(0.8)), lineWidth: 1.4)
          }
        }.frame(width: 230, height: 230).scaleEffect(d.zoom).offset(
          x: d.position.x, y: d.position.y)
      } else {
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 5) {
            ForEach([Color.red, Color.yellow, Color.green], id: \.self) {
              Circle().fill($0).frame(width: 8, height: 8)
            }
            Spacer()
            Text(d.profile == .windows ? "Studio" : "Canvas").font(.caption.weight(.medium))
            Spacer()
            Image(systemName: "sidebar.right")
          }.padding(10).background(.white.opacity(0.1))
          ZStack {
            LinearGradient(
              colors: [Color.indigo, Color.purple.opacity(0.7), Color.teal],
              startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(spacing: 12) {
              ForEach(0..<8, id: \.self) { i in
                HStack(spacing: 12) {
                  Image(
                    systemName: ["mountain.2.fill", "moon.stars.fill", "cloud.sun.fill", "wind"][
                      i % 4]
                  ).font(.title2).frame(width: 35)
                  Text(["Alpine", "Midnight", "Horizon", "Breeze"][i % 4]).font(
                    .system(size: 19, weight: .medium, design: .rounded))
                  Spacer()
                }.padding(.horizontal, 22)
              }
            }.offset(y: d.travel.truncatingRemainder(dividingBy: 144))
          }.frame(height: 120).clipped()
        }.frame(width: 228).background(panel).clipShape(RoundedRectangle(cornerRadius: 12))
          .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.4)))
          .shadow(color: .black.opacity(0.35), radius: 12, y: 8).scaleEffect(d.zoom).offset(
            x: d.position.x, y: d.position.y)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.24))
      .clipped()
  }
}

struct MainPanel: View {
  @State private var confirmFilm = false
  @ObservedObject var d: Controller
  func line(_ icon: String, _ title: String, _ detail: String, _ key: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon).font(.title3).foregroundStyle(mint).frame(width: 28)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.system(size: 14, weight: .semibold))
        Text(detail).font(.system(size: 12)).foregroundStyle(muted).fixedSize(
          horizontal: false, vertical: true)
      }
      Spacer()
      Image(systemName: d.counts[key] == 1 ? "checkmark.circle.fill" : "circle").foregroundStyle(
        d.counts[key] == 1 ? mint : muted.opacity(0.4))
    }
  }
  var body: some View {
    VStack(spacing: 17) {
      HStack(spacing: 11) {
        Image(systemName: "hand.raised.fingers.spread.fill").font(.system(size: 24))
          .foregroundStyle(mint)
        Text("AirGrip").font(.system(size: 26, weight: .bold, design: .rounded))
        Text(
          d.movie != nil
            ? "● REC"
            : d.enabled ? "CONTROL ON" : d.pendingControl ? "WAITING" : d.demo ? "DEMO" : "PRACTICE"
        )
        .tracking(1.1).font(
          .system(size: 10, weight: .bold)
        ).foregroundStyle(d.movie != nil ? .red : d.enabled ? .orange : mint).padding(
          .horizontal, 10
        ).padding(.vertical, 5)
        .background((d.enabled ? Color.orange : mint).opacity(0.12), in: Capsule())
        Spacer()
        if !d.coaching {
          Button("Gesture test") { d.beginCoach(manual: true) }.disabled(
            d.live || d.pendingControl || d.demo || d.saving)
        }
        Picker("Camera", selection: $d.selected) {
          ForEach(d.cameras, id: \.uniqueID) { cam in Text(cam.localizedName).tag(cam.uniqueID) }
        }.labelsHidden().frame(width: 235).disabled(d.live || d.demo)
        Button(d.coaching || d.live ? "Stop camera" : "Start camera") {
          if d.live || d.coaching { d.stop() } else { d.start() }
        }.buttonStyle(.borderedProminent).tint(mint).foregroundStyle(.black).disabled(
          d.demo || d.pendingControl || d.saving || d.selected.isEmpty)
      }
      Picker("Controls", selection: $d.profile) {
        ForEach(Profile.allCases, id: \.self) { p in Text(p.rawValue).tag(p) }
      }.labelsHidden().pickerStyle(.segmented)
        .disabled(d.enabled || d.demo || d.transitions).onChange(of: d.profile) { _, _ in
          d.resetScene()
        }
      HStack(alignment: .top, spacing: 16) {
        VStack(spacing: 0) {
          HStack {
            Text(d.demo ? "Simulated motion" : "Practice space").font(.headline)
            Spacer()
            Text("\(Int(d.zoom*100))%").foregroundStyle(muted).monospacedDigit()
            Button("Reset") { d.resetScene() }.disabled(d.enabled || d.demo || d.transitions)
          }.padding(14)
          if d.transitions {
            VStack(spacing: 14) {
              Text("CASE \(d.caseIndex+1) OF \(d.cases.count)   •   ATTEMPT \(d.attempt)").font(
                .caption.bold()
              ).foregroundStyle(mint)
              Text(d.cases[d.caseIndex].0).font(.system(size: 29, weight: .bold))
              Text(d.cases[d.caseIndex].1).font(.system(size: 19)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
              Text("\(d.visibleFrames) frames with wrist and knuckle • \(d.caseFrames) total").font(
                .caption.monospacedDigit()
              ).foregroundStyle(muted)
              HStack {
                Button("Retry") { d.nextCase(retry: true) }
                Button(d.caseIndex + 1 == d.cases.count ? "Finish" : "Next") { d.nextCase() }
                  .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).tint(mint)
                  .foregroundStyle(.black)
              }.controlSize(.large).disabled(!d.live || d.caseFrames == 0)
            }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
          } else if d.coaching {
            VStack(spacing: 20) {
              Text(d.cue).font(.system(size: 32, weight: .bold)).multilineTextAlignment(.center)
              ProgressView(value: d.progress).tint(mint)
              Text(
                d.movie != nil
                  ? "Use your natural gestures • Esc stops" : "Follow each cue • Esc stops"
              ).foregroundStyle(muted)
            }.padding(20).frame(maxHeight: .infinity)
          } else {
            SceneView(d: d)
          }
          HStack(spacing: 14) {
            ZStack {
              if d.points.isEmpty {
                Image(systemName: "hand.raised").font(.system(size: 32)).foregroundStyle(muted)
              } else {
                HandView(points: d.points)
              }
            }.frame(width: 112, height: 104).background(
              .black.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 6) {
              Text(d.state).font(.system(size: 17, weight: .semibold)).foregroundStyle(mint)
              Text(d.shape).foregroundStyle(.white)
              Text(d.demo ? "No webcam input" : "\(d.fps) fps   ·   Palm \(d.width) px").font(
                .caption.monospacedDigit()
              ).foregroundStyle(muted)
            }
            Spacer()
          }.padding(14)
        }.frame(width: 445).background(panel, in: RoundedRectangle(cornerRadius: 17))
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Text("Gestures").font(.headline)
            Button("Record…") { confirmFilm = true }.disabled(
              d.saving || d.coaching || d.live || d.demo
            )
            .alert("Record two gesture rounds?", isPresented: $confirmFilm) {
              Button("Record 60 seconds") { d.beginCoach(film: true) }
              Button("Cancel", role: .cancel) {}
            } message: {
              Text(
                "The C922 will save full-frame video without sound and hand positions to Movies/AirGrip. Follow the LG prompts. Esc ends capture early."
              )
            }
            Spacer()
            Button(d.demo ? "End demo" : "Play demo") { d.play() }.disabled(
              d.coaching || d.live || d.enabled)
          }
          Picker("Style", selection: d.transitions ? .constant(true) : $d.natural) {
            Text("Natural").tag(true)
            Text("Classic").tag(false)
          }.labelsHidden().pickerStyle(.segmented).disabled(d.coaching || d.enabled || d.demo)
          Text(
            d.usingNatural
              ? (d.useDial
                ? "Open to release. Make an OK sign to zoom with one hand."
                : "Open to release. Hold still for 0.7 s to arm one-hand zoom.")
              : "Show an open palm before each gesture. Open again to release."
          ).font(
            .system(size: 13)
          ).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
          Divider()
          line(
            "hand.raised.fill", d.canvas ? "Pan canvas" : d.profile.grab,
            d.usingNatural
              ? d.useFist ? "Pinch or close a fist, then sweep. In Figma, a flat palm works too." : "Pinch to drag. In Figma, sweep a flat palm sideways."
              : "Close a fist, then move your hand.", "grab")
          line(
            "plus.magnifyingglass", "Zoom in",
            d.usingNatural
              ? d.useDial ? "OK sign, then raise your hand. Or spread two pinches." : (d.canvas ? "Hold gathered tips, then fan out repeatedly. Lower your hand to switch direction." : "Hold gathered tips, then fan. Or spread two pinches.")
              : "Curl three fingers. Spread thumb and index.", "in")
          line(
            "minus.magnifyingglass", "Zoom out",
            d.usingNatural
              ? d.useDial ? "OK sign, then lower your hand. Or bring two pinches together." : (d.canvas ? "Hold a spread palm, then gather repeatedly. Or bring two pinches together." : "Hold a spread palm, then gather. Or bring pinches together.")
              : "Start wide. Bring thumb and index together.",
            "out")
          line(
            "hand.point.up.left.fill", d.profile.two,
            d.usingNatural
              ? "Point or use a flat hand. Spread to release." : "Hold two fingers up and move.",
            "two"
          )
          Spacer(minLength: 1)
          Divider()
          HStack {
            Text("Sensitivity")
            Spacer()
            Text(String(format: "%.2f×", d.gain)).foregroundStyle(muted).monospacedDigit()
          }
          Slider(value: $d.gain, in: 0.35...2, step: 0.05).tint(mint).disabled(
            d.enabled || d.demo || d.transitions)
          Text(
            d.canvas
              ? "Sweep fast for distance. Hold a pinch and move slowly for fine adjustments."
              : d.profile == .windows
                ? "Browser scrolling ignores quick returns. Pause 0.6 s to reverse. Figma tabs pan automatically."
                : "Focus your app and place the pointer over the canvas first."
          ).font(.caption).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity).background(
          panel, in: RoundedRectangle(cornerRadius: 17))
      }
      HStack(spacing: 12) {
        Text(d.note).font(.system(size: 12)).foregroundStyle(muted).lineLimit(2)
        Spacer()
        if !d.trusted { Button("Accessibility…") { d.permission() }.disabled(d.demo) }
        Button(d.enabled ? "Turn off" : d.pendingControl ? "Cancel" : "Turn on") {
          d.toggleControl()
        }
        .disabled(d.coaching || d.saving || d.demo)
        if d.shortcutReady { Text("⌃⌥⌘G").foregroundStyle(muted) }
      }.frame(height: 34)
    }.padding(22).frame(width: 850, height: 650)
      .background(Color(red: 0.055, green: 0.073, blue: 0.10)).preferredColorScheme(.dark)
      .onAppear { DispatchQueue.main.async { d.launch() } }
      .onDisappear { if !d.enabled { d.stop() } }
  }
}
struct ControlMenu: View {
  @ObservedObject var d: Controller
  @Environment(\.openWindow) var openWindow
  var body: some View {
    Text(
      d.enabled
        ? "AirGrip on"
        : d.pendingControl
          ? "Waiting for permission or camera" : d.live ? "Practice only" : "AirGrip off")
    Button(
      (d.enabled ? "Turn off" : d.pendingControl ? "Cancel" : "Turn on")
        + (d.shortcutReady ? "    ⌃⌥⌘G" : "")
    ) { d.toggleControl() }
    .disabled(d.coaching || d.saving || d.demo)
    if d.live && !d.enabled { Button("Stop camera") { d.stop() } }
    if d.automaticFigma { Text("Figma tab • Canvas pan") }
    Picker("Controls", selection: $d.profile) {
      ForEach(Profile.allCases, id: \.self) { p in
        Text(
          p == .windows
            ? "Windows + automatic Figma" : p == .design ? "Figma • Always pan" : p.rawValue
        ).tag(p)
      }
    }.disabled(d.coaching || d.demo)
    Toggle("Fling windows and coast on swipes", isOn: $d.flingEnabled)
    Toggle("MacBook camera grip assist", isOn: $d.useAssistant)
    Toggle("Grab with a tightly closed fist", isOn: $d.useFist)
    Toggle("Zoom dial with an OK sign", isOn: $d.useDial)
    if d.useDial { Toggle("Keep the older one-hand zoom too", isOn: $d.fanZoom) }
    Toggle(
      "Save hand positions for tuning (no video)",
      isOn: Binding(get: { d.logging }, set: { d.setLogging($0) })
    ).disabled(!d.live)
    Picker("Figma sweep distance", selection: $d.panBoost) {
      Text("Short").tag(2.6)
      Text("Long").tag(4.6)
      Text("Extra long").tag(6.0)
    }
    Toggle("One step per one-hand Figma pinch", isOn: $d.singleSteps)
    if !d.singleSteps { Toggle("Use Control for one-hand zoom", isOn: $d.controlWheel) }
    Picker("Figma zoom", selection: $d.zoomScale) {
      Text("Fine").tag(0.55)
      Text("Standard").tag(1.0)
      Text("Fast").tag(1.5)
      Text("Keyboard steps").tag(0.0)
    }
    Picker("Browser scroll distance", selection: $d.pageScale) {
      Text("Short").tag(0.6)
      Text("Standard").tag(1.0)
      Text("Long").tag(1.5)
    }
    Button("Show AirGrip") {
      openWindow(id: "main")
      NSApp.activate(ignoringOtherApps: true)
    }
    Divider()
    Button("Quit AirGrip") {
      d.stop()
      NSApp.terminate(nil)
    }
  }
}
@main struct AirGripApp: App {
  @StateObject private var d = Controller()
  var body: some Scene {
    Window(Text(ProcessInfo.processInfo.processName), id: "main") { MainPanel(d: d) }
      .windowResizability(.contentSize)
    MenuBarExtra {
      ControlMenu(d: d)
    } label: {
      Image(
        systemName: d.enabled
          ? (d.zoomReady ? "magnifyingglass" : "hand.raised.fill") : "hand.raised"
      ).accessibilityLabel(
        d.enabled ? "AirGrip on" : "AirGrip off")
    }
  }
}
