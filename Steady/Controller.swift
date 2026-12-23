import AVFoundation
import Carbon.HIToolbox
import SwiftUI

// Register one chord without intercepting ordinary typing in other apps.
private final class ControlShortcut {
  private var key: EventHotKeyRef?
  private var handler: EventHandlerRef?
  let toggle: () -> Void
  init(_ toggle: @escaping () -> Void) { self.toggle = toggle }
  func install() -> Bool {
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    guard
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, event, ctx in
          var id = EventHotKeyID()
          guard let ctx, let event,
            GetEventParameter(
              event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
              nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
            id.signature == 0x4147_5250, id.id == 1
          else { return OSStatus(eventNotHandledErr) }
          Unmanaged<ControlShortcut>.fromOpaque(ctx).takeUnretainedValue().toggle()
          return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    else { return false }
    return RegisterEventHotKey(
      UInt32(kVK_ANSI_G), UInt32(controlKey | optionKey | cmdKey),
      EventHotKeyID(signature: 0x4147_5250, id: 1), GetApplicationEventTarget(), 0, &key) == noErr
  }
  deinit {
    if let key { UnregisterEventHotKey(key) }
    if let handler { RemoveEventHandler(handler) }
  }
}

final class Controller: ObservableObject {
  @Published var movie: URL?
  @Published var saving = false
  @Published var coaching = false
  @Published var cue = "Waiting for camera"
  @Published var progress = 0.0
  private var trace: FileHandle?
  private var groupStart = 0.0
  private var step = 0, entered = 0.0
  private var base: CGPoint?
  private var waiting: Double?, started: Double?
  @Published var cameras = HandCamera.devices()
  @Published var selected = UserDefaults.standard.string(forKey: "camera") ?? ""
  @Published var profile =
    Profile(rawValue: UserDefaults.standard.string(forKey: "controls") ?? "") ?? .windows
  {
    didSet {
      UserDefaults.standard.set(profile.rawValue, forKey: "controls")
      automaticFigma = false
      resetScene()
    }
  }
  @Published private(set) var automaticFigma = false
  private var checkedTarget = 0.0
  var canvas: Bool { !coaching && !demo && (profile == .design || automaticFigma) }
  private func refreshTarget() {
    let detected = enabled && profile == .windows && desktop.figmaFocused
    if detected != automaticFigma {
      automaticFigma = detected
      release()
      note = detected ? "Figma detected. Grab and move to pan." : "Focus your app. Esc pauses."
    }
  }
  @Published var flingEnabled = !UserDefaults.standard.bool(forKey: "noFling") {
    didSet {
      UserDefaults.standard.set(!flingEnabled, forKey: "noFling")
      release()
    }
  }
  @Published var gain = 1.0
  @Published var panBoost = UserDefaults.standard.object(forKey: "panBoost") as? Double ?? 4.6 {
    didSet { UserDefaults.standard.set(panBoost, forKey: "panBoost") }
  }
  @Published var controlWheel = UserDefaults.standard.bool(forKey: "controlWheel") {
    didSet { UserDefaults.standard.set(controlWheel, forKey: "controlWheel") }
  }
  @Published var singleSteps = UserDefaults.standard.bool(forKey: "singleSteps") {
    didSet { UserDefaults.standard.set(singleSteps, forKey: "singleSteps") }
  }
  @Published var zoomScale = UserDefaults.standard.object(forKey: "zoomScale") as? Double ?? 1.0 {
    didSet { UserDefaults.standard.set(zoomScale, forKey: "zoomScale") }
  }
  @Published var pageScale = UserDefaults.standard.object(forKey: "pageScale") as? Double ?? 1.0 {
    didSet { UserDefaults.standard.set(pageScale, forKey: "pageScale") }
  }
  @Published var live = false
  @Published var enabled = false
  @Published var trusted = AXIsProcessTrusted()
  @Published var note = "Practice safely before enabling control."
  @Published var state = "Camera off"
  @Published var shape = "No hand"
  @Published var points = [CGPoint?]()
  @Published var fps = 0
  @Published var width = 0
  @Published var position = CGPoint.zero
  @Published var rotation = CGPoint.zero
  @Published var zoom = 1.0
  @Published var travel = 0.0
  @Published var counts = [String: Int]()
  @Published var demo = false
  private var engine = GestureEngine()
  private var dial = Dial()
  private var fist = Fist()
  @Published var useFist = !UserDefaults.standard.bool(forKey: "noFist") {
    didSet {
      UserDefaults.standard.set(!useFist, forKey: "noFist")
      release()
    }
  }
  private let dialHUD = DialHUD()
  private var dialBalance = 0.0, dialStepAt = -9.0
  private var dialTarget: CGPoint?
  // The dial replaces the older one-hand zoom unless that is switched back on.
  @Published var useDial = !UserDefaults.standard.bool(forKey: "noDial") {
    didSet {
      UserDefaults.standard.set(!useDial, forKey: "noDial")
      release()
    }
  }
  @Published var fanZoom = UserDefaults.standard.bool(forKey: "fanZoom") {
    didSet {
      UserDefaults.standard.set(fanZoom, forKey: "fanZoom")
      release()
    }
  }
  @Published private(set) var logging = false
  private var log: FileHandle?
  private var logStart = 0.0
  private var personal = Express()
  @Published var natural = !UserDefaults.standard.bool(forKey: "classic") {
    didSet {
      UserDefaults.standard.set(!natural, forKey: "classic")
      resetScene()
    }
  }
  @Published var transitions = false
  @Published var caseIndex = 0
  @Published var attempt = 1
  @Published var caseFrames = 0
  @Published var visibleFrames = 0
  private var boundary = 0.0
  let cases = [
    ("Still hand", "Raise an open palm. Hold it still, then relax."),
    ("Grab and release", "Pinch, sweep right and release. Repeat to the left."),
    ("Index scroll", "Point and move your index finger up and down several times."),
    ("Scroll to grab", "Scroll with your finger, then immediately pinch and sweep."),
    (
      "Two-hand zoom", "Pinch with both hands. Move apart or together. Open either hand to release."
    ),
    ("Zoom to scroll", "Pinch with both hands to zoom. Open, then point and scroll."),
    ("Fast switches", "Sweep, scroll and zoom in any order at your natural speed."),
    ("Release and rest", "Release your last gesture. Hold still, then lower both hands."),
  ]
  private var response = [String]()
  var usingNatural: Bool { transitions || (natural && !demo && (!coaching || movie != nil)) }
  private var launched = false
  private let camera = HandCamera()
  private let assistantCamera = HandCamera()
  private var secondary: Reading?
  private var priorSecondary: Reading?
  // A secondary callback can finish first even when captured later. Use
  // absolute skew for contact evidence. Preserve the normal drag timing.
  static func nearestZoomFrame(_ t: Double, _ recent: Reading?, _ prior: Reading?) -> Reading? {
    [recent, prior].compactMap { $0 }.min { abs(t - $0.time) < abs(t - $1.time) }
  }
  private var assistedFrames = 0
  private var blockedCounts = [String: Int]()
  private var pauseCounts = [String: Int]()
  private var wristMoves = 0
  // Report only aggregate drag direction and end reason, never a hand path.
  private var windowOffset = CGPoint.zero
  private var zoomTrace = [String]()
  private func traceZoom(_ event: String, _ t: Double) {
    let entry = "\(Int(t * 1000)).\(canvas ? "fig" : "app").\(event)"
    zoomTrace.append(entry)
    if zoomTrace.count > 48 { zoomTrace.removeFirst() }
  }
  private var holdCounts = [String: Int]()
  private var dragEndCounts = [String: Int]()
  private var backupMoves = 0, recoveredFrames = 0, dragPauses = 0
  private var assistantEpoch = 0
  @Published var useAssistant = !UserDefaults.standard.bool(forKey: "singleCamera") {
    didSet {
      UserDefaults.standard.set(!useAssistant, forKey: "singleCamera")
      configureAssistant()
    }
  }
  private func configureAssistant() {
    assistantEpoch += 1
    let token = assistantEpoch
    secondary = nil
    priorSecondary = nil
    backupTiming = FrameTiming()
    assistantCamera.stop()
    guard useAssistant, enabled, live, !coaching, movie == nil,
      let device = cameras.first(where: {
        $0.uniqueID != selected && $0.deviceType == .builtInWideAngleCamera
      })
    else { return }
    assistantCamera.start(device, auxiliary: true) { [weak self] result in
      DispatchQueue.main.async {
        guard let self, self.enabled, self.assistantEpoch == token else { return }
        let now = self.now
        self.backupTiming.observe(result, received: now, expired: now - result.time >= 0.18)
        self.priorSecondary = result.size == .zero ? nil : self.secondary
        self.secondary = result.size == .zero ? nil : result
      }
    }
  }
  private let desktop = Desktop()
  private var origin = CGPoint.zero, angles = CGPoint.zero, scrollStart = 0.0
  private var swipeRouter = SwipeRouter()
  private var swipeCount = 0
  private var actionPose: Pose?
  private var epoch = 0
  private var frameTiming = FrameTiming()
  private var backupTiming = FrameTiming()
  private var rateRequest = "idle"
  // Describe the observation at cancellation without assuming intent or storing landmarks.
  static func holdObservation(_ hand: Joints) -> String {
    guard hand.count == 21, let wrist = hand[0], let middle = hand[9] else { return "partialPalm" }
    if hand[4] == nil { return "noThumb" }
    if hand[8] == nil || hand[12] == nil || (hand[16] == nil && hand[20] == nil) { return "noTips" }
    var span = (middle - wrist).length * 0.84
    if let index = hand[5], let little = hand[17] { span = max(span, (index - little).length) }
    if span < 32 { return "smallPalm" }
    if let tip = hand[8], tip.y > wrist.y || middle.y >= wrist.y - max(20, (middle - wrist).length * 0.46) {
      return "lowered"
    }
    return "visible"
  }
  private var last = 0.0, measure = 0.0, frames = 0
  private var timer: Timer?
  private var monitors = [Any]()
  private var demoStart = 0.0
  private var owner: pid_t?
  private var lastRefresh = 0.0
  @Published private(set) var pendingControl = false
  @Published private(set) var shortcutReady = false
  private var shortcut: ControlShortcut?
  private var launchHandled = false
  private var previousStatus = ""
  @Published private(set) var zoomReady = false
  private var singleIn = 0, singleOut = 0
  private var releaseCount = 0, zoomPauses = 0, singleZoomSteps = 0, pairZoomSteps = 0
  private var showReleaseUntil = -1.0
  // Explicit, foreground-only landmark replay. No camera, arbitrary input
  // commands or edits. Only the requested zoom family reaches Figma.
  private struct FanFrame: Decodable {
    let t: Double
    let hands: [[[Double]]]
    let backup: [[[Double]]]?
    let skew: Double?
  }
  private func replayFan(_ path: String) {
    let file = URL(fileURLWithPath: path)
    guard AXIsProcessTrusted(), let pid = desktop.front, desktop.figmaFocused,
      let data = try? Data(contentsOf: file), data.count < 8_000_000,
      let frames = try? data.split(separator: 10).map({try JSONDecoder().decode(FanFrame.self, from: Data($0))}),
      let first = frames.first, let last = frames.last, last.t - first.t <= 35,
      frames.count <= 1800 else {
      finishReplay("No focused Figma document or invalid recording")
      return
    }
    var model = Express(canvas: true)
    model.continuousFan = true
    var router = SwipeRouter()
    desktop.zoomScale = zoomScale > 0 ? zoomScale : 1
    let paired = CommandLine.arguments.contains("--paired")
    desktop.controlZoom = controlWheel && !paired
    // Camera load check only. No live motion enters saved gesture replay.
    if CommandLine.arguments.contains("--camera-load"),
      AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
      let main = cameras.first(where: { $0.localizedName.lowercased().contains("c922") }),
      let other = cameras.first(where: { $0.deviceType == .builtInWideAngleCamera }) {
      camera.start(main) { [weak self] frame in
        DispatchQueue.main.async { if frame.size != .zero { self?.loadPrimary += 1 } }
      }
      assistantCamera.start(other, auxiliary: true) { [weak self] frame in
        DispatchQueue.main.async { if frame.size != .zero { self?.loadSecondary += 1 } }
      }
    }
    let start = now + 4
    var sent = 0
    let limit = CommandLine.arguments.contains("--short") ? 5.7 : 35.0
    func play(_ index: Int) {
      guard index < frames.count, frames[index].t - first.t <= limit else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.finishReplay("completed \(sent)") }
        return
      }
      let frame = frames[index]
      let due = start + frame.t - first.t
      DispatchQueue.main.asyncAfter(deadline: .now() + max(0, due - self.now)) {
        guard !self.replayStopped, self.desktop.front == pid, self.desktop.figmaFocused,
          !CGEventSource.keyState(.combinedSessionState, key: 53), self.now - due < 0.25,
          frame.hands.allSatisfy({$0.count == 21 && $0.allSatisfy({$0.count == 3})})
        else { self.finishReplay("focus, timing or cancel"); return }
        let hands: [Joints] = frame.hands.map { $0.map {
          $0[2] < 0.32 ? nil : CGPoint(x:$0[0],y:$0[1])
        } }
        let drag = model.active == .fist
        let side = frame.backup ?? []
        guard side.count <= 2, side.allSatisfy({$0.count == 21 && $0.allSatisfy({$0.count == 3})})
        else { self.finishReplay("invalid backup"); return }
        let backup: [Joints] = side.map { $0.map {
          $0[2] < 0.32 ? nil : CGPoint(x:$0[0],y:$0[1])
        } }
        let output = model.read(hands, time: frame.t, backup: backup, backupAge: abs(frame.skew ?? 0))
        if model.assisted { self.replayAided += 1 }
        if model.label == "Zoom paused" { self.replayPauses += 1 }
        let actions = router.route(output,hands:hands,time:frame.t,dragging:drag || model.active == .fist)
        let packet = Array(actions.suffix(3))
        let wanted = paired ? model.label == "Two-hand zoom" : model.singleZoomStep != nil
        if wanted, packet.count == 3, packet.first == .begin(.pinch),
          case .zoom(let sign) = packet[1], packet.last == .end {
          guard sent < 350, abs(model.zoomPixels) <= 64, model.zoomPixels * Double(sign) > 0
          else { self.finishReplay("unexpected output"); return }
          for action in packet {
            if let problem = self.desktop.perform(action,.windows,time:frame.t,zoomPixels:model.zoomPixels) {
              self.finishReplay(problem); return
            }
          }
          sent += 1
        }
        play(index+1)
      }
    }
    play(0)
  }
  private var loadPrimary = 0, loadSecondary = 0, replayAided = 0, replayPauses = 0
  private var replayStopped = false
  private func finishReplay(_ result: String) {
    replayStopped = true
    desktop.end()
    UserDefaults.standard.set("\(result) in=\(desktop.wheelInPixels) out=\(desktop.wheelOutPixels) pixels=\(desktop.zoomDelivered)/\(desktop.zoomRequested) cameras=\(loadPrimary)/\(loadSecondary) assisted=\(replayAided) pauses=\(replayPauses)", forKey:"replayResult")
    NSApp.terminate(nil)
  }
  func launch() {
    guard !launchHandled else { return }
    launchHandled = true
    if let i = CommandLine.arguments.firstIndex(of: "--replay-fan"), i + 1 < CommandLine.arguments.count {
      replayFan(CommandLine.arguments[i+1])
      return
    }
    // One-shot output check for a foreground Figma canvas. No camera or
    // global shortcut registration in this mode. Never wait for focus.
    if let check = CommandLine.arguments.first(where: { ["--check-figma-in", "--check-figma-out"].contains($0) }) {
      let sent = desktop.figmaStep(check == "--check-figma-in" ? 1 : -1, owner: desktop.front)
      UserDefaults.standard.set(check + (sent ? " posted" : " blocked"), forKey: "figmaCheck")
      NSApp.terminate(nil)
      return
    }
    let chord = ControlShortcut { [weak self] in self?.toggleControl() }
    shortcut = chord
    shortcutReady = chord.install()
    if CommandLine.arguments.contains("--enable") {
      natural = true
      if let cam = cameras.first(where: { $0.localizedName.lowercased().contains("c922") }) {
        selected = cam.uniqueID
      }
      toggleControl()
    } else if CommandLine.arguments.contains("--coach") {
      beginCoach()
    } else {
      note = "Press ⌃⌥⌘G to start control. Esc pauses."
    }
  }
  func toggleControl() {
    guard !coaching, !saving, !demo else { return }
    if enabled || pendingControl {
      stop()
      return
    }
    pendingControl = true
    trusted = AXIsProcessTrusted()
    if !trusted {
      note = "Allow AirGrip in Privacy & Security → Accessibility to turn on control."
      permission()
    }
    continueControl()
  }
  private func continueControl() {
    guard pendingControl, trusted, !coaching, !demo else { return }
    if live { enable() } else { start(control: true) }
  }
  private func reportStatus() {
    let holds = holdCounts.keys.sorted().map {
      "\($0)=\(holdCounts[$0] ?? 0)"
    }.joined(separator: ",")
    let directions = dragEndCounts.keys.sorted().map {
      "\($0)=\(dragEndCounts[$0] ?? 0)"
    }.joined(separator: ",")
    let ends = blockedCounts.keys.sorted().map { "\($0)=\(blockedCounts[$0] ?? 0)" }.joined(separator: ",")
    let reasons = pauseCounts.keys.sorted().map { "\($0)=\(pauseCounts[$0] ?? 0)" }.joined(
      separator: ",")
    let name = cameras.first(where: { $0.uniqueID == selected })?.localizedName ?? "none"
    let cameraAccess = AVCaptureDevice.authorizationStatus(for: .video).rawValue
    let s =
      "pid=\(getpid()) enabled=\(enabled) pending=\(pendingControl) trusted=\(trusted) camera=\(cameraAccess) live=\(live) frames=\(fps>0) shortcut=\(shortcutReady) profile=\(profile.rawValue) autoFigma=\(automaticFigma) pans=\(desktop.panUpdates) windowGrabs=\(desktop.windowGrabs) windowMoves=\(desktop.windowMoves) tosses=\(desktop.windowTosses) flingEnabled=\(flingEnabled) releaseBlocked=\(desktop.noVisibleRelease) speedBlocked=\(desktop.noThrowSpeed) noEdge=\(desktop.noEdge) nearEdge=\(desktop.nearEdge) landed=\(desktop.landed) landedUp=\(desktop.landedUp) landedDown=\(desktop.landedDown) landedLeft=\(desktop.landedLeft) landedRight=\(desktop.landedRight) interruptedToss=\(desktop.interruptedToss) launchedUp=\(desktop.launchedUp) launchedDown=\(desktop.launchedDown) launchedLeft=\(desktop.launchedLeft) launchedRight=\(desktop.launchedRight) singleIn=\(singleIn) singleOut=\(singleOut) unverifiedToss=\(desktop.unverifiedToss) panStarts=\(desktop.panStarts) right=\(desktop.panRight) left=\(desktop.panLeft) vertical=\(desktop.panVertical) gaps75ms=\(desktop.gapCount) zoomIn=\(desktop.zoomIn) zoomOut=\(desktop.zoomOut) pairZoom=\(pairZoomSteps) singleZoom=\(singleZoomSteps) wheelInPixels=\(desktop.wheelInPixels) wheelOutPixels=\(desktop.wheelOutPixels) zoomDelivered=\(desktop.zoomDelivered) zoomRequested=\(desktop.zoomRequested) zoomPausedFrames=\(zoomPauses) pageUpdates=\(desktop.pageUpdates) releases=\(releaseCount) backupFrames=\(now - (secondary?.time ?? -10) < 0.35) assisted=\(assistedFrames) secondaryMoves=\(backupMoves) bridged=\(recoveredFrames) swipes=\(swipeCount) pausedFrames=\(dragPauses) wristMoves=\(wristMoves) zoomTrace=\(zoomTrace.joined(separator: ",")) holds=\(holds) dragEnds=\(directions) blockedEnds=\(ends) pauseReasons=\(reasons) backupFPS=\(backupTiming.deliveredRate) rateRequest=\(rateRequest) \(frameTiming.summary) fps=\(fps) device=\(name)"
    if s != previousStatus {
      previousStatus = s
      UserDefaults.standard.set(s, forKey: "controlStatus")
    }
  }
  var now: Double { CACurrentMediaTime() }
  init() {
    if !cameras.contains(where: { $0.uniqueID == selected }) {
      selected =
        cameras.first { $0.localizedName.lowercased().contains("c922") }?.uniqueID ?? cameras.first?
        .uniqueID ?? ""
    }
    timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(timer!, forMode: .common)
    if let n = NSEvent.addGlobalMonitorForEvents(
      matching: .keyDown, handler: { [weak self] e in if e.keyCode == 53 { self?.pause() } })
    {
      monitors.append(n)
    }
    if let n = NSEvent.addLocalMonitorForEvents(
      matching: .keyDown,
      handler: { [weak self] e in
        if e.keyCode == 53 {
          self?.pause()
          return nil
        }
        return e
      })
    {
      monitors.append(n)
    }
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.stop() }
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.stop() }
  }
  func tick() {
    let t = now
    if t - lastRefresh > 1 {
      lastRefresh = t
      let access = AXIsProcessTrusted()
      if access != trusted {
        trusted = access
        if !access { stop() } else { continueControl() }
      }
      reportStatus()
      let list = HandCamera.devices()
      if list.map({ $0.uniqueID }) != cameras.map({ $0.uniqueID }) { cameras = list }
    }
    if demo {
      simulate(t)
      return
    }
    guard live else { return }
    if t - last > 0.22 {
      release()
      if t - last > 1 {
        state = "Waiting for camera"
        points = []
        fps = 0
      }
      if t - last > 3 {
        stop()
        note = "No camera frames. Check the webcam connection."
      }
    }
    if enabled {
      if t - checkedTarget > 0.24 {
        checkedTarget = t
        refreshTarget()
      }
      if CGEventSource.keyState(.combinedSessionState, key: 53) {
        pause()
        return
      }
      if owner != desktop.front || !desktop.stillFocused {
        let dragging = actionPose != nil
        release()
        owner = desktop.front
        if dragging {
          pause()
          note = "Focus changed. Gesture released."
        }
      }
    }
  }
  func permission() {
    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
    trusted = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
  }
  func start(control: Bool = false) {
    if !coaching { stop() }
    pendingControl = control
    resetScene()
    guard let device = cameras.first(where: { $0.uniqueID == selected }) else {
      pendingControl = false
      note = "Choose an available camera."
      return
    }
    let token = epoch
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .notDetermined:
      state = "Checking camera"
      AVCaptureDevice.requestAccess(for: .video) { [weak self] allowed in
        DispatchQueue.main.async {
          guard let self, self.epoch == token else { return }
          self.start(control: control)
        }
      }
      return
    case .authorized: break
    default:
      note = "Allow AirGrip in System Settings → Privacy & Security → Camera."
      record(["status": "denied"])
      stop()
      note = "Allow AirGrip in System Settings → Privacy & Security → Camera."
      state = "Camera unavailable"
      return
    }
    record(["status": "authorized"])
    live = true
    last = now
    boundary = last
    frameTiming = FrameTiming()
    rateRequest = "idle"
    measure = last
    frames = 0
    state = "Starting camera"
    note = "Practice only. Your apps and pointer stay untouched."
    if transitions {
      note = "Next saves this case. Retry keeps the attempt. Esc stops. No video or audio."
    }
    UserDefaults.standard.set(selected, forKey: "camera")
    let destination = movie
    if destination != nil { note = "Recording locally • No audio • Esc stops and saves" }
    camera.start(
      device, movie: destination,
      saved: { [weak self] ok in
        DispatchQueue.main.async {
          self?.saving = false
          self?.note = ok ? "Saved in Movies → AirGrip. Camera off." : "Movie could not be saved."
        }
      }
    ) { [weak self] result in
      DispatchQueue.main.async {
        guard let self, self.live, self.epoch == token else { return }
        if result.size == .zero {
          self.stop()
          self.note = result.issue ?? "Camera unavailable. Check other camera apps."
          return
        }
        let received = self.now
        let expired = self.movie == nil && received - result.time >= 0.18
        self.frameTiming.observe(result, received: received, expired: expired)
        if self.frameTiming.needsRateRequest, self.rateRequest == "idle",
          destination == nil, self.enabled, device.localizedName.lowercased().contains("c922")
        {
          self.rateRequest = "pending"
          self.camera.requestNormalRate { [weak self] status in
            DispatchQueue.main.async {
              guard let self, self.epoch == token else { return }
              self.rateRequest = status
            }
          }
        }
        guard !expired else { return }
        if self.transitions && result.time < self.boundary { return }
        self.last = result.time
        if self.pendingControl && self.trusted { self.enable() }
        self.frames += 1
        let dt = result.time - self.measure
        if dt >= 1 {
          self.fps = Int((Double(self.frames) / dt).rounded())
          self.measure = result.time
          self.frames = 0
        }
        let h = self.engine.resolve(result.points, time: result.time)
        self.points = result.points
        self.ingest(h, result.time, result.issue, result.hands)
        if self.transitions {
          self.transitionFrame(result)
        } else if let seconds = result.movieTime {
          self.film(result, seconds)
        } else {
          self.coach(result, h)
        }
      }
    }
  }
  func stop() {
    setLogging(false)
    if coaching {
      saving = movie != nil && live
      movie = nil
      record(["status": "stopped", "checks": counts])
      try? trace?.close()
      trace = nil
      transitions = false
      coaching = false
    }
    epoch += 1
    pause()
    camera.stop()
    live = false
    frameTiming = FrameTiming()
    rateRequest = "idle"
    fps = 0
    points = []
    width = 0
    shape = "No hand"
    state = "Camera off"
  }
  func pause() {
    replayStopped = true
    if pendingControl {
      epoch += 1
      pendingControl = false
    }
    if coaching {
      stop()
      return
    }
    release()
    enabled = false
    configureAssistant()
    automaticFigma = false
    demo = false
    note = "Control paused. Practice stays local."
    if !live {
      points = []
      width = 0
      state = "Camera off"
      shape = "No hand"
    }
  }
  func release() {
    _ = engine.reset()
    personal = Express(canvas: canvas)
    swipeRouter = SwipeRouter()
    zoomReady = false
    dial.reset()
    dialBalance = 0
    dialHUD.hide()
    desktop.end()
    desktop.clearStroke()
    actionPose = nil
  }
  func enable() {
    guard !coaching, !transitions, live, !demo, AXIsProcessTrusted() else { return }
    release()
    enabled = true
    configureAssistant()
    owner = desktop.front
    pendingControl = false
    refreshTarget()
    note = "Focus your app, then show an open palm. Esc pauses."
  }
  func resetScene() {
    release()
    position = .zero
    rotation = .zero
    zoom = 1
    travel = 0
    counts = [:]
  }
  private func ingest(_ h: Hand?, _ t: Double, _ issue: String?, _ hands: [Joints] = []) {
    width = Int(h?.size ?? 0)
    shape = h?.pose.rawValue ?? issue ?? "Hand unclear"
    if enabled
      && (desktop.front == getpid() || desktop.front != owner
        || NSWorkspace.shared.frontmostApplication?.bundleIdentifier
          == "com.apple.systempreferences")
    {
      release()
      owner = desktop.front
      state = "Focus target app"
      return
    }

    writeLog(hands, t)
    if useDial && usingNatural && !coaching && !transitions && !demo && readDial(hands, t) { return }

    let smoothFan = canvas && !singleSteps && zoomScale > 0
    let appFan = !canvas && enabled && usingNatural && profile == .windows
    if personal.canvas != canvas || personal.continuousFan != smoothFan { release() }
    personal.continuousFan = smoothFan
    personal.appFan = appFan
    let zoomFrame = smoothFan && personal.active == nil
    let view = zoomFrame ? Self.nearestZoomFrame(t, secondary, priorSecondary) : secondary
    let backup = view.flatMap { abs(t - $0.time) < 0.085 ? $0.hands : nil } ?? []
    let oldHold = personal.holdDirection
    let wasFan = personal.fanReady
    let wasReady = personal.zoomReady
    let wasDragging = personal.active == .fist
    let verticalStage = enabled && usingNatural && wasDragging && !canvas
      ? personal.verticalStage : "none"
    let grips =
      useFist && usingNatural && !coaching && !transitions
      ? fist.read(hands, time: t, grabbing: personal.active == .fist) : hands
    var actions =
      usingNatural
      ? personal.read(
        grips, time: t, gain: gain, backup: backup,
        windowThrows: enabled && profile == .windows && !canvas && flingEnabled,
        backupAge: view.map { zoomFrame ? abs(t - $0.time) : max(0, t - $0.time) } ?? 0)
      : engine.read(h, time: t, gain: gain)
    let quietFan = useDial && !fanZoom && !coaching && !transitions
    if quietFan && usingNatural && personal.singleZoomStep != nil, let i = actions.lastIndex(where: {
      if case .zoom = $0 { return true }
      return false
    }) {
      // Drop only the older one-hand zoom. Keep any release that came first.
      let from = i > 0 && actions[i - 1] == .begin(.pinch) ? i - 1 : i
      let to = i + 1 < actions.count && actions[i + 1] == .end ? i + 1 : i
      actions.removeSubrange(from...to)
    }
    // Count state transitions only. A candidate posture is not proof of intent.
    if enabled && usingNatural {
      if !personal.zoomEvidence.isEmpty {
        let reason = personal.zoomEvidence
        holdCounts[reason,default:0] += 1
        if !["restFiltered", "tipCluster", "backupGather"].contains(reason) { traceZoom(reason,t) }
      }
      if !wasFan && personal.fanReady {
        holdCounts["fan.armed",default:0] += 1
        traceZoom("armed", t)
      }
      if wasFan && !personal.fanReady && personal.singleZoomStep == nil {
        let cause = hands.isEmpty ? "missing" : hands.count > 1 ? "multiple"
          : personal.active != nil ? "gesture" : Self.holdObservation(hands[0])
        traceZoom("fanLost." + cause, t)
      }
      if personal.label == "Zoom paused" {
        let cause = view == nil ? "absent" : abs(t - view!.time) > 0.025 ? "skew"
          : backup.count != 2 ? "handCount" : "contact"
        holdCounts["pause.side." + cause, default:0] += 1
      }
      if personal.singleZoomStep != nil {
        holdCounts[canvas ? "canvas.zoom" : "app.zoom",default:0] += 1
      }
      let direction = personal.holdDirection
      if direction != 0 && direction != oldHold {
        holdCounts[direction > 0 ? "in.started" : "out.started", default: 0] += 1
      }
      if !wasReady && personal.zoomReady {
        holdCounts[direction > 0 ? "in.armed" : "out.armed", default: 0] += 1
      }
      if oldHold != 0 && (oldHold != direction || (wasReady && !personal.zoomReady))
        && !actions.contains(where: { if case .zoom = $0 { return true }; return false })
      {
        let cause = hands.isEmpty ? "missing" : hands.count > 1 ? "multiple"
          : personal.active != nil ? "gesture" : direction != 0 ? "changed" : Self.holdObservation(hands[0])
        let stage = wasReady ? "armed" : "holding"
        holdCounts[(oldHold > 0 ? "in." : "out.") + stage + "." + cause, default: 0] += 1
      }
    }
    if enabled && usingNatural && (profile == .windows || profile == .design) {
      actions = swipeRouter.route(
        actions, hands: hands, time: t, dragging: wasDragging || personal.active == .fist)
      if swipeRouter.swipe != 0 {
        desktop.allowFling = flingEnabled
        desktop.pageScale = pageScale
        if let reason = desktop.swipe(swipeRouter.swipe, mode: profile) {
          pause()
          note = reason
          return
        }
        swipeCount += 1
        actionPose = nil
      }
    }
    if enabled && usingNatural && personal.label == "Zoom paused" { zoomPauses += 1 }
    if enabled && usingNatural && personal.label == "Grip paused" {
      desktop.cancelStep()
      dragPauses += 1
      let reason = personal.pauseReason.isEmpty ? "flat" : personal.pauseReason
      pauseCounts[reason, default: 0] += 1
    }
    if enabled && usingNatural && profile == .windows && !canvas && actions.contains(.end)
      && actionPose == .fist && !personal.blockedEnd.isEmpty {
      blockedCounts[personal.blockedEnd, default: 0] += 1
    }
    if enabled && usingNatural && personal.bridged { recoveredFrames += 1 }
    if enabled && usingNatural && personal.wristMoved { wristMoves += 1 }
    if enabled && usingNatural && personal.backupMoved { backupMoves += 1 }
    if enabled && usingNatural && personal.assisted { assistedFrames += 1 }
    let readyForZoom = usingNatural && !quietFan && (personal.zoomReady || personal.fanReady)
    if zoomReady != readyForZoom {
      zoomReady = readyForZoom
    }
    if usingNatural {
      points = personal.selected
      // Draw the hand the camera saw, not the one adjusted for a fist grab.
      if points.count == 21, let seen = hands.first(where: { $0.count == 21 && $0[0] == points[0] }) {
        points = seen
      }
      if let current = Hand(points) {

        width = Int(current.size)
        shape = current.pose.rawValue
      }
      if !personal.label.isEmpty {
        shape = personal.label
      } else if let pose = personal.active {
        shape = pose == .two ? "Flat hand" : "Grab"
      } else if let step = actions.first(where: {
        if case .zoom = $0 { return true }
        return false
      }), case .zoom(let z) = step {
        shape = z > 0 ? "Spread" : "Gather"
      }
    }
    if (usingNatural && personal.didRelease)
      || (!usingNatural && h?.pose == .open && actions.contains(.end))
    {
      // End the action immediately, but keep return suppression on the same page.
      if actionPose != .two { desktop.clearStroke() }
      releaseCount += 1
      showReleaseUntil = t + 0.26
    }
    if transitions { response = actions.map { String(describing: $0) } }
    desktop.allowFling = flingEnabled
    desktop.panBoost = panBoost
    desktop.zoomScale = zoomScale
    desktop.controlZoom = controlWheel && personal.singleZoomStep != nil
    desktop.pageScale = pageScale
    // Consume the entire pinch packet before Desktop.begin anchors a wheel event.
    if enabled && usingNatural && canvas && (singleSteps || zoomScale == 0), let step = personal.singleZoomStep,
      actions.contains(.zoom(step)) || (step == 0 && actions.contains(.begin(.pinch))),
      automaticFigma || desktop.figmaFocused {
      if step == 0 {
        holdCounts["step.partial", default: 0] += 1
        return
      }
      desktop.end()
      actionPose = nil
      guard desktop.figmaStep(step, owner: owner) else {
        holdCounts["step.blocked", default: 0] += 1
        note = "Focus the Figma canvas to zoom."
        return
      }
      singleZoomSteps += 1
      if step > 0 { singleIn += 1 } else { singleOut += 1 }
      holdCounts[step > 0 ? "step.in" : "step.out", default: 0] += 1
      state = personal.label
      note = "Figma zoom shortcut sent"
      return
    }
    for action in actions {
      let speedBlocks = desktop.noThrowSpeed
      let launches = desktop.windowTosses
      if enabled,
        let reason = desktop.perform(
          action, profile, time: t, released: usingNatural && personal.canFling,
          releaseTravel: usingNatural ? personal.releaseTravel : nil,
          measuredThrow: usingNatural ? personal.measuredThrow : nil,
          partialMove: usingNatural && (personal.wristMoved || personal.backupMoved),
          zoomPixels: usingNatural ? personal.zoomPixels : 0)
      {
        pause()
        note = reason
        return
      }
      switch action {
      case .begin(let pose):
        windowOffset = .zero
        actionPose = pose
        origin = position
        angles = rotation
        scrollStart = travel
      case .move(let p):
        if actionPose == .fist { windowOffset = p }
        if p.length > 12 { counts[actionPose == .fist ? "grab" : "two", default: 0] = 1 }
        if actionPose == .two && (profile == .windows || profile == .design) {
          travel = scrollStart + p.y * 0.3
        } else if actionPose == .fist && (profile == .blender || profile == .alt) {
          rotation = angles + p * 0.008
        } else {
          let q = origin + p * 0.22
          position = CGPoint(x: min(155, max(-155, q.x)), y: min(88, max(-88, q.y)))
        }
      case .zoom(let step):
        if enabled && usingNatural {
          traceZoom((personal.label == "Two-hand zoom" ? "pair" : "single") + (step > 0 ? "+" : "-") + String(Int(abs(personal.zoomPixels))), t)
          if personal.label == "Two-hand zoom" {
            pairZoomSteps += 1
          } else if personal.label == "Zoom in" || personal.label == "Zoom out" {
            singleZoomSteps += 1
            if step > 0 { singleIn += 1 } else if step < 0 { singleOut += 1 }
          }
        }
        zoom = max(0.35, min(2.8, zoom * pow(1.15, Double(step))))
        counts[step > 0 ? "in" : "out", default: 0] = 1
      case .end:
        if enabled && usingNatural && profile == .windows && !canvas && actionPose == .fist {
          let p = windowOffset
          let axis = p.length < 12 ? "short" : abs(p.y) > abs(p.x)
            ? (p.y < 0 ? "up" : "down") : (p.x < 0 ? "left" : "right")
          let reason = desktop.windowTosses > launches ? "launched"
            : desktop.noThrowSpeed > speedBlocks ? "speed"
            : personal.blockedEnd.isEmpty ? "other" : personal.blockedEnd
          dragEndCounts[axis + "." + reason + "." + verticalStage, default: 0] += 1
        }
        actionPose = nil
      }
    }
    if let pose = usingNatural ? personal.active : engine.active {
      state =
        pose == .fist ? (canvas ? "Pan canvas" : profile.grab) : pose == .two ? profile.two : "Zoom"
    } else if zoomReady {
      state = "Zoom ready"
    } else if usingNatural && personal.label == "Two-hand zoom" {
      state = "Zoom"
    } else if t < showReleaseUntil {
      state = "Released"
    } else if usingNatural {
      state = hands.isEmpty ? "Show a hand" : "Natural gestures"
    } else if engine.ready {
      state = "Ready"
    } else {
      state = issue ?? "Open palm to arm"
    }
  }
  // Returns true while the dial owns the hand, so nothing else can react to it.
  private func readDial(_ hands: [Joints], _ t: Double) -> Bool {
    let wasActive = dial.active
    let free = personal.active == nil && actionPose == nil && personal.label != "Two-hand zoom"
    let change = dial.read(hands, time: t, allowed: free)
    guard dial.holding(t) else {
      if wasActive { dialHUD.hide() }
      return false
    }
    if dial.active && !wasActive {
      let started = dial
      release()
      dial = started
      dialTarget = enabled && canvas ? desktop.zoomTarget : nil
    }
    if wasActive && !dial.active {
      dialBalance = 0
      dialHUD.hide()
      desktop.end()
      showReleaseUntil = t + 0.26
    }
    zoomReady = dial.active
    state = dial.active ? "Zoom dial" : dial.arming ? "Hold the sign" : "Released"
    shape = !dial.active ? "OK sign"
      : dial.speed > 0.15 ? "Zoom in" : dial.speed < -0.15 ? "Zoom out" : "Raise or lower"
    if enabled && dial.active { dialHUD.show(speed: dial.speed, on: true, target: dialTarget) }
    guard change != 0 else { return true }

    zoom = max(0.35, min(2.8, zoom * exp(change * 0.55)))
    counts[change > 0 ? "in" : "out", default: 0] = 1
    guard enabled else { return true }

    desktop.zoomScale = zoomScale
    var step = 0
    var pixels = 0.0
    if canvas && zoomScale > 0 {
      // Figma zooms gradually. Carry what one event cannot hold.
      dialBalance += change * 150
      pixels = max(-60, min(60, dialBalance)).rounded(.towardZero)
      guard pixels != 0 else { return true }
      dialBalance -= pixels
      step = pixels > 0 ? 1 : -1
    } else {
      // Other apps only have zoom steps, so send one for each stretch of travel.
      let size = 0.24
      if dialBalance * change < 0 { dialBalance = 0 }
      dialBalance = max(-3 * size, min(3 * size, dialBalance + change))
      guard abs(dialBalance) >= size, t - dialStepAt >= 0.12 else { return true }
      step = dialBalance > 0 ? 1 : -1
      dialBalance -= Double(step) * size
      dialStepAt = t
    }
    desktop.controlZoom = canvas && controlWheel
    for action in [Action.begin(.pinch), .zoom(step), .end] {
      if let reason = desktop.perform(action, profile, time: t, zoomPixels: pixels) {
        pause()
        note = reason
        return true
      }
    }
    singleZoomSteps += 1
    if step > 0 { singleIn += 1 } else { singleOut += 1 }
    return true
  }

  // Optional and off by default: hand positions only, no picture, for tuning.
  func setLogging(_ on: Bool) {
    if !on {
      guard logging else { return }
      try? log?.close()
      log = nil
      logging = false
      return
    }
    guard !logging, live else { return }
    let folder = URL.moviesDirectory.appending(path: "AirGrip").appending(path: "Live")
    let file = folder.appending(path: "hands-\(Int(Date().timeIntervalSince1970)).jsonl")
    try? FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard
      FileManager.default.createFile(
        atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]),
      let handle = try? FileHandle(forWritingTo: file)
    else {
      note = "Cannot save hand positions in Movies."
      return
    }
    log = handle
    logStart = now
    logging = true
    note = "Saving hand positions, no video. Stops after 5 minutes."
  }
  private func writeLog(_ hands: [Joints], _ t: Double) {
    guard logging, let log else { return }
    if now - logStart > 300 {
      setLogging(false)
      return
    }
    let row: [String: Any] = [
      "t": t, "dial": dial.active ? 1 : dial.arming ? 0.5 : 0, "state": state,
      "grab": personal.active == .fist, "canvas": canvas, "on": enabled,
      "hands": hands.map { h in h.map { [$0?.x ?? -1, $0?.y ?? -1] } },
    ]
    guard var data = try? JSONSerialization.data(withJSONObject: row) else { return }
    data.append(10)
    try? log.write(contentsOf: data)
  }
  func play() {
    if demo {
      pause()
      return
    }
    guard !enabled, !live else { return }
    resetScene()
    demo = true
    demoStart = now
    note = "Simulated hand • Practice only"
  }
  private func simulate(_ t: Double) {
    let time = t - demoStart
    if time >= 10 {
      pause()
      note = "Demo complete. Start the camera to try it."
      return
    }
    let stage = Int(time / 2.5)
    let local = time - Double(stage) * 2.5
    let pose: Pose = local < 0.55 || local > 2.25 ? .open : [.fist, .pinch, .pinch, .two][stage]
    let a = (1 - cos(Double.pi * max(0, min(1, (local - 0.8) / 1.28)))) * 0.5
    let g = stage == 1 ? 0.25 + a : 1.25 - a
    let p = CGPoint(x: 300 + (stage == 0 ? a * 95 : 0), y: 220 + (stage == 3 ? a * 115 : -a * 28))
    points = DemoHand.points(p, pose, g)
    ingest(Hand(points), t, nil)
  }
}

enum DemoHand {
  static func points(_ p: CGPoint, _ pose: Pose, _ gap: Double) -> [CGPoint?] {
    func q(_ x: Double, _ y: Double) -> CGPoint { p + CGPoint(x: x, y: y) }
    var all: [CGPoint?] = [q(0, 62)]
    let thumb =
      pose == .pinch ? q(-40 - gap * 74, -107 + gap * 46) : pose == .fist ? q(-12, 0) : q(-95, -22)
    for k in 1...4 { all.append(q(-29, 39) + (thumb - q(-29, 39)) * (Double(k) / 4)) }
    for j in 0..<4 {
      let x = Double(j) * 28 - 42
      let base = q(x, -20 + (j == 3 ? 12 : 0))
      let straight = pose == .open || (pose == .two && j <= 1) || (pose == .pinch && j == 0)
      let length = [87.0, 99, 90, 69][j]
      all.append(base)
      if straight {
        for part in [0.4, 0.72, 1.0] {
          all.append(base + CGPoint(x: (pose == .pinch ? 0 : x * 0.48) * part, y: -length * part))
        }
      } else {
        all += [q(x, -41), q(x + 4, -22), q(x + 3, 5)]
      }
    }
    return all
  }
}

extension Controller {
  func nextCase(retry: Bool = false) {
    guard transitions, live, caseFrames > 0 else { return }
    record([
      "status": retry ? "retry" : "accepted", "index": caseIndex, "attempt": attempt,
      "frames": caseFrames, "visible": visibleFrames, "checks": counts,
    ])
    if retry {
      attempt += 1
    } else if caseIndex + 1 == cases.count {
      stop()
      note = "All cases saved. Camera stopped."
      return
    } else {
      caseIndex += 1
      attempt = 1
    }
    resetScene()
    boundary = now
    caseFrames = 0
    visibleFrames = 0
  }
  func transitionFrame(_ r: Reading) {
    guard r.time >= boundary else { return }
    caseFrames += 1
    if r.hands.contains(where: { $0[0] != nil && $0[9] != nil }) { visibleFrames += 1 }
    record([
      "t": r.time, "video": r.time - boundary, "stage": caseIndex, "attempt": attempt,
      "cue": cases[caseIndex].0, "ms": (now - r.time) * 1000, "events": response,
      "hands": r.hands.map { h in h.map { [$0?.x ?? -1, $0?.y ?? -1] } },
    ])
  }
  func film(_ reading: Reading, _ seconds: Double) {
    guard seconds < GestureTake.duration else {
      stop()
      return
    }
    let stage = Int(seconds / GestureTake.interval)
    let prompts = GestureTake.prompts
    cue = prompts[stage % prompts.count]
    progress = seconds / GestureTake.duration
    state = "Round \(1+stage/prompts.count) of 2  •  \(Int(ceil(GestureTake.duration-seconds)))s"
    record([
      "stage": stage, "cue": cue, "t": reading.time, "video": seconds, "written": reading.written,
      "hands": reading.hands.map { hand in hand.map { [$0?.x ?? -1, $0?.y ?? -1] } },
      "pose": shape, "points": points.map { [$0?.x ?? -1, $0?.y ?? -1] },
    ])
  }
  func beginCoach(film: Bool = false, manual: Bool = false) {
    guard !live, !enabled, !demo, !saving else { return }
    if !film && !manual && launched { return }
    launched = true
    let filming = film
    let timing = manual || (!film && CommandLine.arguments.contains("--transitions"))
    guard timing || filming || CommandLine.arguments.contains("--coach"), !coaching else { return }
    guard let screen = NSScreen.screens.first(where: { $0.localizedName.contains("LG") }),
      let cam = cameras.first(where: { $0.localizedName.lowercased().contains("c922") }),
      let win = NSApp.windows.first(where: { $0.title.hasPrefix("AirGrip") })
    else {
      note = "Connect the LG and C922 first."
      return
    }
    let r = screen.visibleFrame
    win.setFrameOrigin(NSPoint(x: r.midX - win.frame.width / 2, y: r.midY - win.frame.height / 2))
    NSApp.activate(ignoringOtherApps: true)
    win.makeKeyAndOrderFront(nil)
    selected = cam.uniqueID
    let path: URL
    if filming {
      let folder = URL.moviesDirectory.appending(path: "AirGrip").appending(path: UUID().uuidString)
      do {
        try FileManager.default.createDirectory(
          at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      } catch {
        note = "Cannot create folder in Movies."
        return
      }
      path = folder.appending(path: "gestures.jsonl")
    } else {
      path = URL.cachesDirectory.appending(path: "AirGrip-\(UUID().uuidString).jsonl")
    }
    cue = "Waiting for camera"
    progress = 0
    guard
      FileManager.default.createFile(
        atPath: path.path, contents: nil, attributes: [.posixPermissions: 0o600]),
      let file = try? FileHandle(forWritingTo: path)
    else { return }
    if filming { movie = path.deletingLastPathComponent().appending(path: "gestures.mov") }
    transitions = timing
    if timing {
      caseIndex = 0
      attempt = 1
      caseFrames = 0
      visibleFrames = 0
    }
    trace = file
    record([
      "display": win.screen?.localizedName ?? "unknown", "camera": cam.localizedName,
      "size": [r.width, r.height],
    ])
    coaching = true
    start()
  }
  func record(_ row: [String: Any]) {
    guard let trace, var data = try? JSONSerialization.data(withJSONObject: row) else { return }
    data.append(10)
    try? trace.write(contentsOf: data)
  }
  func coach(_ reading: Reading, _ hand: Hand?) {
    guard coaching else { return }
    let t = reading.time
    if waiting == nil { waiting = t }
    if started == nil && engine.ready { started = t }
    let prompts = [
      "Close fist • Hold still", "Keep fist • Slowly move right 5 cm",
      "Keep fist • Slowly move left 5 cm", "Open palm",
      "Curl last three fingers • Thumb and index slightly apart",
      "Spread thumb and index", "Bring thumb and index together", "Open palm",
      "Make a V • Index and middle up", "Move V down", "Open palm to finish",
    ]
    let stage = started == nil ? -1 : step
    if stage >= prompts.count || t - (waiting ?? t) > 120 {
      stop()
      note = stage >= prompts.count ? "Practice complete. Camera stopped." : "Practice timed out."
      return
    }
    cue = stage < 0 ? "Raise one open palm to begin" : prompts[stage]
    progress = Double(step) / Double(prompts.count)
    var advance = false
    if stage >= 0 {
      if groupStart == 0 { groupStart = t }
      if entered == 0 { entered = t }
      if let h = hand {
        let dx = (h.palm.x - (base ?? h.palm).x) / h.size
        switch stage {
        case 0:
          if engine.active == .fist {
            if base == nil {
              base = h.palm
              entered = t
            }
            advance = t - entered > 1.5
          } else {
            base = nil
          }
        case 1: advance = engine.active == .fist && dx > 0.38
        case 2: advance = engine.active == .fist && dx < -0.38
        case 3, 7, 10: advance = engine.ready
        case 4: advance = engine.active == .pinch
        case 5: advance = counts["in"] == 1
        case 6: advance = counts["out"] == 1
        case 8: advance = engine.active == .two
        case 9: advance = counts["two"] == 1
        default: break
        }
        if [1, 2, 5, 6, 9].contains(stage) && engine.active == nil && !engine.ready {
          cue = "Show an open palm to retry"
        } else if [1, 2, 5, 6, 9].contains(stage) && engine.ready {
          step = stage < 3 ? 0 : stage < 7 ? 4 : 8
          base = nil
          entered = t
        }
      }
      if ![3, 7, 10].contains(stage) && t - groupStart > 23 {
        step = stage < 3 ? 3 : stage < 7 ? 7 : 10
        entered = t
        base = nil
      } else if advance {
        if [3, 7, 10].contains(stage) { groupStart = t }
        step += 1
        entered = t
        base = hand?.palm
      }
    }
    if stage >= 0 || frames == 1 {
      record([
        "t": t, "ms": (now - t) * 1000, "stage": stage,
        "points": stage < 0 ? [] : reading.points.map { [$0?.x ?? -1, $0?.y ?? -1] }, "pose": shape,
        "state": state, "resolution": [reading.size.width, reading.size.height],
      ])
    }
  }
}
