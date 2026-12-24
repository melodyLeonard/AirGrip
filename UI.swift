import SwiftUI

let accent = Color(red: 1, green: 0.42, blue: 0.27)
let sun = Color(red: 1, green: 0.77, blue: 0.38)
let muted = Color(red: 0.72, green: 0.67, blue: 0.62)
let panel = Color(red: 0.133, green: 0.114, blue: 0.102)
let raised = Color(red: 0.184, green: 0.157, blue: 0.141)
let cream = Color(red: 1, green: 0.965, blue: 0.894)
let backdrop = Color(red: 0.078, green: 0.067, blue: 0.059)

// The hand pictures from the design, drawn from the same 21 joints the camera finds.
struct HandGlyph: View {
  enum Shape { case open, gather, point, ok, pinch }
  let shape: Shape
  var color = cream
  private typealias P = CGPoint
  private static let base = [P(x: -44, y: -112), P(x: -14, y: -121), P(x: 16, y: -116), P(x: 44, y: -100)]
  private static let widths: [CGFloat] = [31, 32, 31, 27]

  private static func straight(_ i: Int, _ degrees: Double) -> [P] {
    let a = degrees * .pi / 180
    let length = [88.0, 99, 91, 70][i]
    return [0, 0.45, 0.75, 1].map { base[i] + P(x: sin(a), y: -cos(a)) * (length * $0) }
  }
  private static func folded(_ i: Int) -> [P] {
    [P(x: 0, y: 0), P(x: 1, y: -20), P(x: 3, y: 8), P(x: 4, y: 34)].map { base[i] + $0 }
  }
  private static func points(_ values: [(Double, Double)]) -> [P] { values.map { P(x: $0.0, y: $0.1) } }

  private var parts: (fingers: [[P]], thumb: [P], thumbInFront: Bool) {
    let root = [(-36.0, -28.0), (-66.0, -62.0)]
    switch shape {
    case .open:
      return (
        [Self.straight(0, -16), Self.straight(1, -5), Self.straight(2, 7), Self.straight(3, 21)],
        Self.points(root + [(-94, -88), (-118, -112)]), false
      )
    case .ok:
      return (
        [
          Self.points([(-44, -112), (-66, -158), (-96, -160), (-112, -130)]), Self.straight(1, -7),
          Self.straight(2, 6), Self.straight(3, 21),
        ], Self.points(root + [(-97, -86), (-112, -122)]), true
      )
    case .gather:
      return (
        [
          Self.points([(-44, -112), (-53, -158), (-46, -186), (-36, -204)]),
          Self.points([(-14, -121), (-20, -170), (-22, -196), (-22, -214)]),
          Self.points([(16, -116), (12, -166), (0, -192), (-8, -209)]),
          Self.points([(44, -100), (34, -146), (18, -172), (5, -192)]),
        ], Self.points(root + [(-74, -112), (-64, -150), (-48, -186)]), true
      )
    case .point:
      return (
        [Self.straight(0, -3), Self.folded(1), Self.folded(2), Self.folded(3)],
        Self.points([(-36, -28), (-68, -56), (-56, -80), (-8, -74)]), true
      )
    case .pinch:
      return (
        [
          Self.points([(-44, -112), (-64, -156), (-92, -158), (-108, -132)]), Self.folded(1),
          Self.folded(2), Self.folded(3),
        ], Self.points(root + [(-95, -88), (-108, -124)]), true
      )
    }
  }
  private static func curve(_ p: [P]) -> Path {
    var path = Path()
    path.move(to: p[0])
    for i in 1..<(p.count - 1) {
      path.addQuadCurve(to: i < p.count - 2 ? (p[i] + p[i + 1]) * 0.5 : p[i + 1], control: p[i])
    }
    return path
  }

  var body: some View {
    Canvas { context, size in
      let (fingers, thumb, front) = parts
      let scale = min(size.width / 240, size.height / 280)
      context.translateBy(x: (size.width - 240 * scale) / 2, y: (size.height - 280 * scale) / 2)
      context.scaleBy(x: scale, y: scale)
      context.translateBy(x: 144, y: 238)
      context.drawLayer { c in
        // Each part first cuts a thin gap into what is behind it.
        func draw(_ joints: [P], _ width: CGFloat, gap: CGFloat) {
          let path = Self.curve(joints)
          c.blendMode = .clear
          c.stroke(
            path, with: .color(.black),
            style: StrokeStyle(lineWidth: width + gap, lineCap: .round, lineJoin: .round))
          c.blendMode = .normal
          c.stroke(
            path, with: .color(color),
            style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        let isFolded = zip(fingers, Self.base).map { $0[3].y > $1.y }
        if !front { draw(thumb, 33, gap: 12) }
        if shape != .gather {
          for i in [3, 2, 1, 0] where !isFolded[i] { draw(fingers[i], Self.widths[i], gap: 12) }
        }
        var palm = Path()
        palm.addLines(
          Self.points([
            (-24, 2), (-30, -32), (-42, -106), (-14, -114), (14, -110), (42, -96), (38, -40), (24, 2),
          ]))
        palm.closeSubpath()
        c.fill(palm, with: .color(color))
        c.stroke(palm, with: .color(color), style: StrokeStyle(lineWidth: 30, lineJoin: .round))
        var wrist = Path()
        for x in [-1.0, 1] {
          wrist.move(to: P(x: 12 * x, y: 6))
          wrist.addLine(to: P(x: 10 * x, y: 40))
        }
        c.stroke(wrist, with: .color(color), lineWidth: 42)
        for i in [3, 2, 1, 0] where shape == .gather || isFolded[i] {
          draw(fingers[i], Self.widths[i] - 2, gap: 9)
        }
        if front { draw(thumb, 33, gap: 12) }
      }
    }.accessibilityHidden(true)
  }
}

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
      let size = max(1, min(2.2, s.height / 130))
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
              line, with: .color(accent.opacity(0.7)),
              style: StrokeStyle(lineWidth: 3 * size, lineCap: .round))
          }
        }
      }
      for (j, point) in mapped.enumerated() {
        if let point {
          let r = (j == 4 || j == 8 ? 5 : 3) * size
          c.fill(
            Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
            with: .color(j == 4 || j == 8 ? sun : .white))
        }
      }
    }
  }
}

// Something to move, scroll and zoom while nothing on the Mac is touched.
struct SceneView: View {
  @ObservedObject var d: Controller
  var body: some View {
    ZStack {
      if d.profile == .blender || d.profile == .alt { cube } else { window }
    }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
  }
  private var cube: some View {
    Canvas { c, s in
      let a = Double(0.58 + d.rotation.x)
      let b = Double(0.38 + d.rotation.y)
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
      let colors = [sun, sun, accent, accent, Color.pink, Color.pink]
      let depths = faces.map { f in f.reduce(0.0) { $0 + v[$1].1 } }
      for i in faces.indices.sorted(by: { depths[$0] < depths[$1] }) {
        var p = Path()
        p.addLines(faces[i].map { v[$0].0 })
        p.closeSubpath()
        c.fill(p, with: .color(colors[i].opacity(0.52)))
        c.stroke(p, with: .color(.white.opacity(0.8)), lineWidth: 1.4)
      }
    }.frame(width: 230, height: 230).scaleEffect(d.zoom).offset(x: d.position.x, y: d.position.y)
  }
  private var window: some View {
    VStack(spacing: 0) {
      HStack(spacing: 5) {
        ForEach([Color.red, Color.yellow, Color.green], id: \.self) {
          Circle().fill($0).frame(width: 8, height: 8)
        }
        Spacer()
      }.padding(9).background(.white.opacity(0.12))
      ZStack {
        LinearGradient(
          colors: [sun, accent, Color(red: 0.67, green: 0.06, blue: 0.30)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
        VStack(spacing: 14) {
          ForEach(0..<8, id: \.self) { i in
            RoundedRectangle(cornerRadius: 5).fill(.white.opacity(i % 4 == 0 ? 0.9 : 0.4))
              .frame(width: [150, 178, 120, 164][i % 4], height: 13)
          }
        }.offset(y: d.travel.truncatingRemainder(dividingBy: 108))
      }.frame(height: 118).clipped()
    }.frame(width: 214).background(raised).clipShape(RoundedRectangle(cornerRadius: 11))
      .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
      .scaleEffect(d.zoom).offset(x: d.position.x, y: d.position.y)
  }
}

// What the hand is doing right now, matched to a row in the list.
enum Move: String {
  case grab, scroll, dial, pair
}

struct MainPanel: View {
  @ObservedObject var d: Controller

  private var current: Move? {
    guard d.live || d.demo else { return nil }
    if d.state == "Zoom dial" { return .dial }
    if d.state == "Zoom" { return .pair }
    if d.state == d.profile.grab || d.state == "Pan canvas" { return .grab }
    if d.state == d.profile.two { return .scroll }
    return nil
  }
  // One short tip at a time, and only when something is worth fixing.
  private var tip: String? {
    guard d.live, !d.points.isEmpty else { return nil }
    if d.fps > 0 && d.fps < 22 { return "The camera is slow. More light on your hand helps." }
    if d.width > 0 && d.width < 48 { return "Move your hand a little closer." }
    return nil
  }
  private var needsPermission: Bool { d.pendingControl && !d.trusted }

  var body: some View {
    VStack(spacing: 16) {
      header
      stage.frame(height: 286).frame(maxWidth: .infinity)
        .background(panel, in: RoundedRectangle(cornerRadius: 18))
        .clipShape(RoundedRectangle(cornerRadius: 18))
      HStack(spacing: 12) {
        tile("Move", d.useFist ? "Pinch or fist, then sweep" : "Pinch and sweep", .gather, .grab)
        tile("Scroll", "Point and flick", .point, .scroll)
        if d.useDial { tile("Zoom", "OK sign, up or down", .ok, .dial) }
        tile("Big zoom", "Pinch with both hands", .pinch, .pair)
      }
      Text(hint).font(.system(size: 12)).foregroundStyle(muted).lineLimit(1).frame(height: 16)
    }.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 16).frame(width: 684)
      .background(backdrop.ignoresSafeArea()).foregroundStyle(cream).preferredColorScheme(.dark)
      .tint(accent)
      .sheet(isPresented: $d.showSettings) { SettingsPanel(d: d) }
      .onAppear { DispatchQueue.main.async { d.launch() } }
      .onDisappear { if !d.enabled { d.stop() } }
  }

  private var status: (String, Color) {
    if d.movie != nil { return ("Recording", .red) }
    if d.enabled { return ("On", accent) }
    if d.pendingControl { return (d.trusted ? "Starting…" : "Needs permission", sun) }
    if d.demo { return ("Demo", sun) }
    if d.live { return ("Practice", sun) }
    return ("Off", muted)
  }
  private var hint: String {
    if needsPermission { return "You only do this once" }
    if d.demo || (d.live && !d.enabled) { return "Nothing on your Mac moves in practice mode" }
    // Something the app has to say, such as a missing camera, comes first.
    if !d.enabled && !d.note.hasPrefix("Turn it on") { return d.note }
    if d.enabled && !d.note.hasPrefix("Click the window") { return d.note }
    return "Open your hand to let go   ·   Esc pauses"
      + (d.shortcutReady ? "   ·   ⌃⌥⌘G turns it on or off" : "")
  }
  private var header: some View {
    HStack(spacing: 11) {
      Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 0) {
        Text("AirGrip").font(.system(size: 17, weight: .heavy, design: .rounded))
        HStack(spacing: 6) {
          Circle().fill(status.1).frame(width: 7, height: 7)
          Text(status.0).font(.system(size: 12)).foregroundStyle(muted)
        }
      }
      Spacer()
      Button { d.showSettings = true } label: {
        Image(systemName: "slider.horizontal.3").font(.system(size: 16, weight: .medium))
          .frame(width: 32, height: 32).contentShape(Rectangle())
      }.buttonStyle(.plain).foregroundStyle(muted).help("Settings").accessibilityLabel("Settings")
        .disabled(d.coaching)
      Toggle(
        "AirGrip",
        isOn: Binding(get: { d.enabled || d.pendingControl }, set: { _ in d.toggleControl() })
      ).toggleStyle(PlainSwitch(large: true))
        .disabled(d.coaching || d.saving || d.demo)
    }.padding(.leading, 72)
  }

  private func big(_ title: String, main: Bool = false, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: main ? 15 : 15, weight: .semibold))
        .foregroundStyle(main ? Color(red: 0.09, green: 0.05, blue: 0.03) : cream)
        .padding(.horizontal, 24).frame(height: 40)
        .background(main ? accent : raised, in: RoundedRectangle(cornerRadius: 11))
    }.buttonStyle(.plain)
  }
  private func small(_ title: String, main: Bool = false, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 13, weight: .semibold))
        .foregroundStyle(main ? Color(red: 0.09, green: 0.05, blue: 0.03) : cream)
        .padding(.horizontal, 14).frame(height: 30)
        .background(main ? accent : cream.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }.buttonStyle(.plain)
  }

  @ViewBuilder private var stage: some View {
    if d.transitions {
      test
    } else if d.coaching {
      coach
    } else if needsPermission {
      permission
    } else if d.enabled {
      VStack(spacing: 4) {
        if d.points.isEmpty {
          HandGlyph(shape: .open, color: Color(red: 0.353, green: 0.306, blue: 0.275)).padding(.top, 20)
        } else {
          HandView(points: d.points).padding(.top, 12)
        }
        caption.padding(.bottom, 18)
      }
    } else if d.live || d.demo {
      ZStack {
        SceneView(d: d).offset(y: -18)
        HandView(points: d.points).frame(width: 92, height: 92).padding(14)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        small(d.demo ? "End demo" : "End practice") { if d.demo { d.play() } else { d.stop() } }
          .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        caption.padding(.bottom, 18).frame(maxHeight: .infinity, alignment: .bottom)
      }
    } else {
      welcome
    }
  }
  private var caption: some View {
    VStack(spacing: 3) {
      Text(d.points.isEmpty && !d.demo ? "Raise a hand" : friendly).font(
        .system(size: 18, weight: .bold, design: .rounded))
      if let tip { Text(tip).font(.system(size: 12)).foregroundStyle(sun) }
    }.frame(maxWidth: .infinity)
  }
  private var friendly: String {
    switch d.state {
    case "Natural gestures", "Ready", "Open palm to arm": return "Ready"
    case "Zoom dial":
      return d.shape == "Zoom in" ? "Zooming in" : d.shape == "Zoom out" ? "Zooming out" : "Raise or lower to zoom"
    case "Show a hand": return "Raise a hand"
    default: return d.state
    }
  }
  private var welcome: some View {
    VStack(spacing: 0) {
      HandGlyph(shape: .open).frame(width: 110, height: 122)
      Text("Control your Mac with your hands").font(.system(size: 21, weight: .heavy, design: .rounded))
        .padding(.top, 8)
      Text("Sit where the camera can see your whole hand.").font(.system(size: 13))
        .foregroundStyle(muted).padding(.top, 5)
      HStack(spacing: 10) {
        big("Turn on", main: true) { d.toggleControl() }.disabled(d.saving || d.selected.isEmpty)
        big("Practice first") { d.start() }.disabled(d.saving || d.selected.isEmpty)
          .help("Uses the camera, but nothing on your Mac moves")
      }.padding(.top, 20)
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  private var permission: some View {
    // Before macOS 27.3 the app is already in the list and only needs its switch.
    let drag = Permission.page != "Accessibility"
    return VStack(spacing: 0) {
      Text("One thing left").font(.system(size: 21, weight: .heavy, design: .rounded))
      Text("macOS wants your OK before an app can move windows.").font(.system(size: 13))
        .foregroundStyle(muted).padding(.top, 5).padding(.bottom, 20)
      VStack(spacing: 10) {
        step(1, "Open Settings", "Then choose \(Permission.page)") {
          small("Open Settings", main: true) {
            d.permission()
            Permission.open()
          }
        }
        step(
          2, drag ? "Add AirGrip to the list" : "Switch AirGrip on",
          drag ? "Click + and drag it in from Finder" : "It’s in the list on the right"
        ) {
          if drag { small("Show in Finder") { Permission.reveal() } }
        }
      }.frame(width: 500)
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  private func step(
    _ number: Int, _ title: String, _ detail: String, @ViewBuilder button: () -> some View
  ) -> some View {
    HStack(spacing: 14) {
      Text("\(number)").font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(sun)
        .frame(width: 28, height: 28).background(cream.opacity(0.09), in: Circle())
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 14, weight: .semibold))
        Text(detail).font(.system(size: 12)).foregroundStyle(muted)
      }
      Spacer()
      button()
    }.padding(.horizontal, 14).frame(height: 58)
      .background(raised.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
  }
  private var test: some View {
    VStack(spacing: 14) {
      Text("\(d.caseIndex + 1) of \(d.cases.count)").font(.caption.bold()).foregroundStyle(accent)
      Text(d.cases[d.caseIndex].0).font(.system(size: 25, weight: .bold, design: .rounded))
      Text(d.cases[d.caseIndex].1).font(.system(size: 15)).foregroundStyle(muted)
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button("Try again") { d.nextCase(retry: true) }
        Button(d.caseIndex + 1 == d.cases.count ? "Finish" : "Next") { d.nextCase() }
          .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
      }.controlSize(.large).disabled(!d.live || d.caseFrames == 0)
    }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  private var coach: some View {
    VStack(spacing: 18) {
      Text(d.cue).font(.system(size: 26, weight: .bold, design: .rounded))
        .multilineTextAlignment(.center)
      ProgressView(value: d.progress)
      Text("Esc stops").font(.system(size: 13)).foregroundStyle(muted)
    }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func tile(_ title: String, _ how: String, _ hand: HandGlyph.Shape, _ move: Move) -> some View {
    let on = current == move
    return VStack(spacing: 2) {
      HStack(spacing: 2) {
        if hand == .pinch { HandGlyph(shape: hand).scaleEffect(x: -1).frame(width: 64) }
        HandGlyph(shape: hand).frame(width: hand == .pinch ? 64 : 72)
      }.frame(height: hand == .pinch ? 74 : 78).frame(height: 80, alignment: .bottom)
      Text(title).font(.system(size: 15, weight: .bold, design: .rounded))
        .foregroundStyle(on ? accent : cream)
      Text(how).font(.system(size: 11)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.9)
    }.padding(.bottom, 14).padding(.top, 8).frame(maxWidth: .infinity)
      .background(panel, in: RoundedRectangle(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(accent, lineWidth: on ? 2 : 0))
      .animation(.easeOut(duration: 0.12), value: on).accessibilityElement(children: .combine)
  }
}

// The same switch everywhere, so on is always orange.
struct PlainSwitch: ToggleStyle {
  var large = false
  func makeBody(configuration: Configuration) -> some View {
    let height: CGFloat = large ? 26 : 20
    return HStack(spacing: 12) {
      if !large {
        configuration.label
        Spacer(minLength: 0)
      }
      Button { configuration.isOn.toggle() } label: {
        Capsule().fill(configuration.isOn ? accent : cream.opacity(0.18))
          .frame(width: height * 1.72, height: height)
          .overlay(alignment: configuration.isOn ? .trailing : .leading) {
            Circle().fill(.white).padding(2)
          }.animation(.easeOut(duration: 0.15), value: configuration.isOn)
      }.buttonStyle(.plain)
    }.accessibilityRepresentation {
      Toggle(isOn: configuration.$isOn) { configuration.label }
    }
  }
}

struct SettingsPanel: View {
  @ObservedObject var d: Controller
  @Environment(\.dismiss) private var dismiss
  @State private var advanced = false
  @State private var confirmFilm = false
  private var busy: Bool { d.live || d.enabled || d.demo || d.coaching || d.saving }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("Settings").font(.system(size: 17, weight: .bold, design: .rounded))
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 4)
      Form {
        Section {
          Picker("Camera", selection: $d.selected) {
            ForEach(d.cameras, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) }
          }.disabled(d.live || d.demo)
          Picker("Works with", selection: $d.profile) {
            Text("Windows, web pages and Figma").tag(Profile.windows)
            Text("Figma only").tag(Profile.design)
            Text("Blender").tag(Profile.blender)
            Text("Other 3D apps (Option key)").tag(Profile.alt)
          }.disabled(d.enabled || d.demo || d.transitions)
          VStack(alignment: .leading) {
            LabeledContent("Sensitivity", value: String(format: "%.2f×", d.gain))
            Slider(value: $d.gain, in: 0.35...2, step: 0.05).labelsHidden()
          }.disabled(d.enabled || d.demo || d.transitions)
        } footer: {
          if d.live { Text("Turn AirGrip off to change the camera.") }
        }
        Section("Gestures") {
          Toggle("Zoom with an OK sign", isOn: $d.useDial)
          Toggle("Grab with a closed fist", isOn: $d.useFist)
          Toggle("Throw windows and glide after a fast swipe", isOn: $d.flingEnabled)
        }
        Section("Speed") {
          Picker("Page scrolling", selection: $d.pageScale) {
            Text("Short").tag(0.6)
            Text("Standard").tag(1.0)
            Text("Long").tag(1.5)
          }
          Picker("Figma panning", selection: $d.panBoost) {
            Text("Short").tag(2.6)
            Text("Standard").tag(4.6)
            Text("Long").tag(6.0)
          }
          Picker("Figma zoom", selection: $d.zoomScale) {
            Text("Fine").tag(0.55)
            Text("Standard").tag(1.0)
            Text("Fast").tag(1.5)
            Text("In steps").tag(0.0)
          }
        }
        Section {
          DisclosureGroup("Advanced", isExpanded: $advanced) {
            Picker("Gesture style", selection: $d.natural) {
              Text("Natural").tag(true)
              Text("Classic (open palm first)").tag(false)
            }.disabled(d.enabled || d.coaching || d.demo)
            Toggle("Use the MacBook camera as a second view", isOn: $d.useAssistant)
            if d.useDial { Toggle("Also zoom by spreading my fingers", isOn: $d.fanZoom) }
            if d.fanZoom || !d.useDial {
              Toggle("One Figma step per spread", isOn: $d.singleSteps)
            }
            if !d.singleSteps {
              Toggle("Use Control instead of Command for zoom", isOn: $d.controlWheel)
            }
            Toggle(
              isOn: Binding(get: { d.logging }, set: { d.setLogging($0) })
            ) {
              Text("Save hand positions for tuning")
              Text("No picture or sound. Kept on this Mac, stops after 5 minutes.")
            }.disabled(!d.live)
            LabeledContent("Watch a demo") {
              Button("Play") {
                dismiss()
                d.play()
              }.disabled(busy)
            }
            LabeledContent("Gesture test") {
              Button("Start") {
                dismiss()
                d.beginCoach(manual: true)
              }.disabled(busy)
            }
            LabeledContent("Record a practice video") {
              Button("Record…") { confirmFilm = true }.disabled(busy)
            }
          }
        }
      }.formStyle(.grouped).scrollContentBackground(.hidden).toggleStyle(PlainSwitch())
    }.frame(width: 460, height: 560).background(backdrop).preferredColorScheme(.dark).tint(accent)
      .alert("Record two rounds of gestures?", isPresented: $confirmFilm) {
        Button("Record 60 seconds") {
          dismiss()
          d.beginCoach(film: true)
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(
          "Saves silent video and hand positions to Movies/AirGrip on this Mac. Follow the prompts. Esc stops early."
        )
      }
  }
}

struct ControlMenu: View {
  @ObservedObject var d: Controller
  @Environment(\.openWindow) var openWindow
  private func show() {
    openWindow(id: "main")
    NSApp.activate(ignoringOtherApps: true)
  }
  var body: some View {
    Text(
      d.enabled
        ? (d.automaticFigma ? "On, using Figma" : "On")
        : d.pendingControl ? (d.trusted ? "Starting…" : "Needs permission")
          : d.live ? "Practice" : "Off")
    Button(
      (d.enabled ? "Turn off" : d.pendingControl ? "Cancel" : "Turn on")
        + (d.shortcutReady ? "    ⌃⌥⌘G" : "")
    ) { d.toggleControl() }.disabled(d.coaching || d.saving || d.demo)
    if d.live && !d.enabled { Button("End practice") { d.stop() } }
    Divider()
    Button("Show AirGrip") { show() }
    Button("Settings…") {
      show()
      d.showSettings = true
    }.disabled(d.coaching)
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
    Window("AirGrip", id: "main") {
      // The header sits beside the window buttons instead of below them.
      MainPanel(d: d).padding(.top, -28)
    }
      .windowResizability(.contentSize).windowStyle(.hiddenTitleBar)
    MenuBarExtra {
      ControlMenu(d: d)
    } label: {
      Image(
        systemName: d.enabled
          ? (d.zoomReady ? "magnifyingglass" : "hand.raised.fill") : "hand.raised"
      ).accessibilityLabel(d.enabled ? "AirGrip on" : "AirGrip off")
    }
  }
}
