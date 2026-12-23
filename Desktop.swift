import AppKit
import ApplicationServices

// One target per gesture. All coordinates use the global top-left display space.
final class Desktop {
  private var pid: pid_t?
  private var window: AXUIElement?
  private var start = CGPoint.zero, cursor = CGPoint.zero, sent = CGPoint.zero
  private var pose: Pose?
  private var profile = Profile.windows
  private var button: CGMouseButton?
  private var flags = CGEventFlags()
  private var rect = CGRect.zero
  var front: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }
  private func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
    return value
  }
  private func focused(_ owner: pid_t) -> AXUIElement? {
    let app = AXUIElementCreateApplication(owner)
    AXUIElementSetMessagingTimeout(app, 0.1)
    guard let w = attribute(app, kAXFocusedWindowAttribute),
      CFGetTypeID(w) == AXUIElementGetTypeID()
    else { return nil }
    return (w as! AXUIElement)
  }
  static func figmaDocument(url: String?, title: String) -> Bool {
    if let url, let u = URL(string: url), let host = u.host?.lowercased() {
      guard host == "figma.com" || host == "www.figma.com" else { return false }
      return ["design", "file", "board", "slides", "draw", "sites"].contains(
        u.pathComponents.dropFirst().first ?? "")
    }
    // Chrome sometimes inserts memory usage between the tab and browser names.
    // Use this fallback only when the window provided no document URL.
    let t = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: #" - high memory usage - [0-9.,]+ [mg]b(?= - google chrome(?: - |$))"#,
                            with: "", options: .regularExpression)
    return [" – figma", " - figma", " — figma", " · figma", " | figma"].contains { suffix in
      t.hasSuffix(suffix) || t.contains(suffix + " - google chrome")
        || t.contains(suffix + " — mozilla firefox")
    }
  }
  private static func browser(_ app: NSRunningApplication) -> Bool {
    let bundle = app.bundleIdentifier ?? ""

    guard
      [
        "com.google.Chrome", "com.apple.Safari", "com.microsoft.edgemac", "org.mozilla.firefox",
        "com.brave.Browser", "company.thebrowser.Browser", "company.thebrowser.dia",
      ].contains(bundle) || bundle.hasPrefix("com.google.Chrome.")
    else { return false }
    return true
  }
  private func isFigma(_ w: AXUIElement, _ app: NSRunningApplication) -> Bool {
    if app.bundleIdentifier == "com.figma.Desktop" { return true }
    guard Self.browser(app) else { return false }
    let document = attribute(w, kAXDocumentAttribute)
    return Self.figmaDocument(
      url: (document as? String) ?? (document as? URL)?.absoluteString,
      title: attribute(w, kAXTitleAttribute) as? String ?? "")
  }
  var figmaFocused: Bool {
    guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid(),
      let w = focused(app.processIdentifier)
    else { return false }
    return isFigma(w, app)
  }

  static func canvasKeyRole(_ role: String, size: CGSize?) -> Bool {
    // Chrome may focus Figma's one-pixel input sink on a bare canvas.
    if role == "AXTextField", let size {
      return size.width > 0 && size.width <= 2 && size.height > 0 && size.height <= 2
    }
    return ["AXWebArea", "AXGroup", "AXWindow", "AXScrollArea", "AXLayoutArea"].contains(role)
  }
  static func canvasKeys(_ step: Int) -> [CGEvent]? {
    guard step == 1 || step == -1 else { return nil }
    let code: CGKeyCode = step > 0 ? 24 : 27
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
    else { return nil }
    down.flags = .maskShift
    up.flags = .maskShift
    return [down, up]
  }
  func figmaStep(_ step: Int, owner: pid_t?) -> Bool {
    guard let owner, front == owner, AXIsProcessTrusted(), let keys = Self.canvasKeys(step),
      let w = focused(owner), let app = NSRunningApplication(processIdentifier: owner),
      isFigma(w, app) else { return false }
    let target = AXUIElementCreateApplication(owner)
    AXUIElementSetMessagingTimeout(target, 0.08)
    guard let raw = attribute(target, kAXFocusedUIElementAttribute),
      CFGetTypeID(raw) == AXUIElementGetTypeID() else { return false }
    let field = raw as! AXUIElement
    guard let role = attribute(field, kAXRoleAttribute) as? String else { return false }
    var size = CGSize.zero
    if role == "AXTextField", let value = attribute(field, kAXSizeAttribute),
       CFGetTypeID(value) == AXValueGetTypeID() {
      _ = AXValueGetValue(value as! AXValue, .cgSize, &size)
    }
    guard Self.canvasKeyRole(role, size: size),
      role == "AXTextField" || attribute(field, "AXEditable") as? Bool != true,
      let current = focused(owner), CFEqual(current, w), isFigma(current, app),
      front == owner else { return false }
    for key in keys { key.postToPid(owner) }
    return true
  }

  // Pixel scroll is relative, so a long pan never reaches a cursor boundary.
  static func canvasEvent(at point: CGPoint, delta: CGPoint) -> CGEvent? {
    let x = Int32(clamping: Int(delta.x.rounded()))
    let y = Int32(clamping: Int(delta.y.rounded()))
    guard x != 0 || y != 0,
      let event = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0)
    else { return nil }
    event.location = point
    event.flags = []
    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(y))
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(x))
    return event
  }
  static func canvasAnchor(_ rect: CGRect, displays: [CGRect]) -> CGPoint? {
    let visible = displays.map { rect.intersection($0) }.filter {
      !$0.isNull && $0.width > 100 && $0.height > 120
    }
    guard let r = visible.max(by: { $0.width * $0.height < $1.width * $1.height }) else {
      return nil
    }
    return CGPoint(x: r.midX, y: r.midY + min(40, r.height * 0.08))
  }
  // Only aggregate command sizes and timing. Never retain screen content,
  // application titles, pointer locations or camera imagery.
  private(set) var panRight = 0, panLeft = 0, panVertical = 0
  private(set) var zoomIn = 0, zoomOut = 0
  private(set) var wheelInPixels = 0, wheelOutPixels = 0
  private(set) var zoomRequested = 0, zoomDelivered = 0
  var controlZoom = false
  private func postZoom(_ event: CGEvent) {
    if controlZoom { event.flags = .maskControl }
    let y = Int(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
    wheelInPixels += max(0, y)
    wheelOutPixels += max(0, -y)
    event.post(tap: .cghidEventTap)
  }
  private(set) var panStarts = 0, gapCount = 0
  private var priorPanAt: Double?
  private var lastZoomKey = -1.0
  var zoomScale = 1.0
  static func zoomEvent(at point: CGPoint, pixels: Double, scale: Double) -> CGEvent? {
    guard pixels.isFinite, scale.isFinite, scale > 0 else { return nil }
    let y = max(-50, min(50, pixels * scale)).rounded()
    guard let event = canvasEvent(at: point, delta: CGPoint(x: 0, y: y)) else { return nil }
    event.flags = .maskCommand
    return event
  }
  private(set) var panUpdates = 0
  private var automaticCanvas = false
  private var pan = CanvasPan()
  private var stroke = PageStroke()
  private var pageWindow: AXUIElement?
  private var browserPage = false
  private(set) var pageUpdates = 0
  var panBoost = 4.6
  var pageScale = 1.0
  func clearStroke() {
    stroke = PageStroke()
    pageWindow = nil
  }
  private func read<T>(_ key: String, _ kind: AXValueType, _ value: inout T) -> Bool {
    guard let window, let raw = attribute(window, key), CFGetTypeID(raw) == AXValueGetTypeID()
    else { return false }
    return withUnsafeMutablePointer(to: &value) { AXValueGetValue(raw as! AXValue, kind, $0) }
  }
  // A frame owns its entire pixel budget. A following frame can no longer
  // invalidate a delayed half. Only split for the platform event size cap.
  static func zoomPackets(_ pixels: Double, scale: Double) -> [Int] {
    guard pixels.isFinite, scale.isFinite, scale > 0 else { return [] }
    let total = Int(min(100, max(-100, (pixels * scale).rounded())))
    if total == 0 { return [] }
    if abs(total) <= 50 { return [total] }
    return [total / 2, total - total / 2]
  }
  static func splitZoom(_ amount: Double, scale: Double) -> (Double, Double) {
    let total = max(-100, min(100, (amount * scale).rounded()))
    let first = abs(total) < 6 ? total : (total * 0.5).rounded()
    return (first, total - first)
  }
  private func hit(_ point: CGPoint, _ owner: pid_t, target: AXUIElement? = nil) -> Bool {
    var e: AXUIElement?
    var id: pid_t = 0
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.10)
    guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &e) == .success,
      let e, AXUIElementGetPid(e, &id) == .success, id == owner, let window = target ?? self.window
    else { return false }
    if CFEqual(e, window) { return true }
    guard let w = attribute(e, kAXWindowAttribute) else { return false }
    return CFEqual(w, window)
  }
  var stillFocused: Bool {
    guard let pid else { return true }
    guard pid == front, let window, let current = focused(pid) else { return false }
    return CFEqual(window, current)
  }
  private(set) var windowGrabs = 0, windowMoves = 0, windowTosses = 0, landed = 0
  private(set) var noVisibleRelease = 0, noThrowSpeed = 0, noEdge = 0, nearEdge = 0
  private var throwing = ThrowMotion()
  var allowFling = true
  private(set) var landedUp = 0, landedDown = 0, landedLeft = 0, landedRight = 0
  private(set) var launchedUp = 0, launchedDown = 0, launchedLeft = 0, launchedRight = 0
  private(set) var interruptedToss = 0, unverifiedToss = 0
  private var pendingLanding = false
  private var gliding = false
  private var glideID = 0
  private func cancelGlide() {
    if pendingLanding {
      interruptedToss += 1
      pendingLanding = false
    }
    glideID += 1
    gliding = false
  }
  private func edgeTravel(_ velocity: CGPoint) -> CGPoint? {
    // A drag can be clamped by macOS or our title bar guard. Use
    // the actual window position rather than a virtual point off screen.
    var origin = start + displayed
    guard read(kAXPositionAttribute, .cgPoint, &origin) else { return nil }
    displayed = origin - start
    let current = CGRect(origin: origin, size: rect.size)
    let screens = NSScreen.screens
    guard let top = screens.first?.frame.maxY else { return nil }
    let bounds = screens.map { screen -> CGRect in
      let f = screen.visibleFrame
      return CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
    }
    func area(_ r: CGRect) -> Double {
      let i = current.intersection(r)
      return i.isNull ? 0 : i.width * i.height
    }
    guard let r = bounds.max(by: { area($0) < area($1) }), area(r) > 0 else { return nil }
    return ThrowMotion.edge(origin, size: rect.size, bounds: r, velocity: velocity) - origin
  }
  private func glide(_ travel: CGPoint, duration: Double, ending: Bool) {
    cancelStep()
    cancelGlide()
    gliding = true
    pendingLanding = ending && pose == .fist && profile == .windows
    let token = glideID
    let startTime = ProcessInfo.processInfo.systemUptime
    func frame(_ prior: Double) {
      DispatchQueue.main.asyncAfter(deadline: .now() + DisplayStep.interval) { [weak self] in
        guard let self, token == self.glideID else { return }
        let u = min(1, (ProcessInfo.processInfo.systemUptime - startTime) / duration)
        let fraction = 1 - pow(1 - u, 3)
        let q = travel * fraction
        let p = travel * prior
        let delta = CGPoint(x: q.x.rounded() - p.x.rounded(), y: q.y.rounded() - p.y.rounded())
        guard AXIsProcessTrusted(), self.stillFocused,
          !CGEventSource.keyState(.combinedSessionState, key: 53),
          delta == .zero || self.render(delta) == nil
        else {
          self.end()
          return
        }
        if u < 1 {
          frame(fraction)
        } else if ending {
          if self.pose == .fist && self.profile == .windows {
            var actual = CGPoint.zero
            if self.read(kAXPositionAttribute, .cgPoint, &actual),
              (actual - (self.start + self.displayed)).length < 3
            {
              self.landed += 1
              if abs(travel.y) > abs(travel.x) {
                if travel.y < 0 { self.landedUp += 1 } else { self.landedDown += 1 }
              } else {
                if travel.x < 0 { self.landedLeft += 1 } else { self.landedRight += 1 }
              }
            } else {
              self.unverifiedToss += 1
            }
            self.pendingLanding = false
          }
          self.end()
        } else {
          self.cancelGlide()
        }
      }
    }
    frame(0)
  }
  private func fling(
    at time: Double, ending: Bool, releaseTravel: CGPoint? = nil, measuredThrow: CGPoint? = nil
  ) -> Bool {
    guard allowFling, profile == .windows || profile == .design, let pose, pose != .pinch else {
      return false
    }
    let toss = pose == .fist && profile == .windows
    guard
      let velocity = toss
        ? measuredThrow ?? throwing.windowVelocity(at: time, releaseTravel: releaseTravel)
        : throwing.velocity(at: time, scroll: pose == .two, releaseTravel: releaseTravel)
    else {
      if toss { noThrowSpeed += 1 }
      return false
    }
    let travel: CGPoint
    if pose == .fist && profile == .windows {
      guard let edge = edgeTravel(velocity) else {
        noEdge += 1
        return false
      }
      travel = edge
    } else {
      travel = ThrowMotion.coast(
        velocity, scroll: pose == .two, factor: browserPage ? pageScale : 1)
    }
    guard travel.length >= 12 else {
      if toss { nearEdge += 1 }
      return false
    }
    // Count the intended edge even if a later grab cancels the glide.
    if toss {
      windowTosses += 1
      if abs(travel.y) > abs(travel.x) {
        if travel.y < 0 { launchedUp += 1 } else { launchedDown += 1 }
      } else {
        if travel.x < 0 { launchedLeft += 1 } else { launchedRight += 1 }
      }
    }
    throwing = ThrowMotion()
    glide(travel, duration: min(0.55, 0.20 + travel.length / 5700), ending: ending)
    return true
  }
  private var displayStep = DisplayStep()
  private var generation = 0
  private var displayed = CGPoint.zero
  func cancelStep() {
    generation += 1
    displayStep = DisplayStep()
  }
  func end() {
    cancelGlide()
    throwing = ThrowMotion()
    cancelStep()
    displayed = .zero
    priorPanAt = nil
    if let b = button { mouse(b == .left ? .leftMouseUp : .otherMouseUp, b, cursor) }
    browserPage = false
    automaticCanvas = false
    button = nil
    flags = []
    pid = nil
    window = nil
    pose = nil
    sent = .zero
  }
  private func mouse(_ type: CGEventType, _ b: CGMouseButton, _ p: CGPoint) {
    let ev = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: b)
    ev?.flags = flags
    ev?.setIntegerValueField(.mouseEventButtonNumber, value: Int64(b.rawValue))
    if type == .otherMouseDragged || type == .leftMouseDragged {
      ev?.setIntegerValueField(.mouseEventDeltaX, value: Int64((p.x - cursor.x).rounded()))
      ev?.setIntegerValueField(.mouseEventDeltaY, value: Int64((p.y - cursor.y).rounded()))
    }
    ev?.post(tap: .cghidEventTap)
  }
  private func scroll(_ x: Int32, _ y: Int32, _ pixel: Bool) {
    let ev = CGEvent(
      scrollWheelEvent2Source: nil, units: pixel ? .pixel : .line, wheelCount: 2, wheel1: y,
      wheel2: x, wheel3: 0)
    ev?.location = cursor
    ev?.flags = []
    ev?.post(tap: .cghidEventTap)
  }
  private func key(_ code: CGKeyCode) {
    for pressed in [true, false] {
      let ev = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: pressed)
      ev?.flags = .maskCommand
      ev?.post(tap: .cghidEventTap)
    }
  }
  private func begin(_ gesture: Pose, _ mode: Profile) -> String? {
    end()
    guard let owner = front, owner != getpid(), let w = focused(owner) else {
      return "Focus another app first"
    }
    window = w
    pid = owner
    pose = gesture
    automaticCanvas =
      mode == .windows
      && NSRunningApplication(processIdentifier: owner).map { isFigma(w, $0) } == true
    profile = automaticCanvas ? .design : mode
    AXUIElementSetMessagingTimeout(w, 0.1)
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard read(kAXPositionAttribute, .cgPoint, &origin), read(kAXSizeAttribute, .cgSize, &size)
    else { return "Window unavailable" }
    rect = CGRect(origin: origin, size: size)
    browserPage =
      profile == .windows && gesture == .two
      && NSRunningApplication(processIdentifier: owner).map(Self.browser) == true
    if browserPage {
      if pageWindow.map({ CFEqual($0, w) }) != true { clearStroke() }
      pageWindow = w
      stroke.begin()
    } else {
      clearStroke()
    }
    pan = CanvasPan()
    pan.boost = panBoost
    if profile == .design && (gesture != .pinch || zoomScale > 0) {
      let displays = NSScreen.screens.compactMap { screen -> CGRect? in
        guard
          let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return nil }
        return CGDisplayBounds(n.uint32Value)
      }
      guard let anchor = Self.canvasAnchor(rect, displays: displays), hit(anchor, owner) else {
        return "Keep the middle of the canvas visible."
      }
      cursor = anchor
      return nil
    }
    if gesture == .fist && profile == .windows {
      var ok = DarwinBoolean(false)
      guard AXUIElementIsAttributeSettable(w, kAXPositionAttribute as CFString, &ok) == .success,
        ok.boolValue,
        (attribute(w, "AXFullScreen") as? Bool) != true
      else { return "Window is locked or full screen" }
      start = origin
      windowGrabs += 1
      return nil
    }
    if gesture == .pinch && (mode == .windows || mode == .design) { return nil }
    guard let point = CGEvent(source: nil)?.location, rect.contains(point), hit(point, owner) else {
      return "Place the pointer over the active canvas"
    }
    start = point
    cursor = point
    if gesture == .pinch || (gesture == .two && (mode == .design || mode == .windows)) {
      return nil
    }
    if mode == .alt { flags = .maskAlternate }
    if mode == .blender && gesture == .two { flags = .maskShift }
    // Delay the button-down until intentional travel, to avoid stray clicks.
    return nil
  }
  // Where a canvas zoom will land, so nothing of ours is drawn on top of it.
  var zoomTarget: CGPoint? {
    guard let owner = front, owner != getpid(), let w = focused(owner),
      let a = attribute(w, kAXPositionAttribute), CFGetTypeID(a) == AXValueGetTypeID(),
      let b = attribute(w, kAXSizeAttribute), CFGetTypeID(b) == AXValueGetTypeID()
    else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(a as! AXValue, .cgPoint, &origin),
      AXValueGetValue(b as! AXValue, .cgSize, &size)
    else { return nil }
    let displays = NSScreen.screens.compactMap { screen -> CGRect? in
      (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map {
        CGDisplayBounds($0.uint32Value)
      }
    }
    return Self.canvasAnchor(CGRect(origin: origin, size: size), displays: displays)
  }
  func swipe(_ amount: Double, mode: Profile) -> String? {
    guard AXIsProcessTrusted() else { return "Accessibility access required" }
    clearStroke()
    if let error = begin(.two, mode) { return error }
    let scale = browserPage ? pageScale : (profile == .design ? 0.68 : 0.8)
    let distance = amount * scale * (allowFling ? 1 : 0.34)
    glide(
      CGPoint(x: 0, y: distance),
      duration: allowFling ? min(0.45, 0.14 + abs(distance) / 4600) : 0.105, ending: true)
    return nil
  }
  func perform(
    _ action: Action, _ mode: Profile, time: Double, released: Bool = false,
    releaseTravel: CGPoint? = nil, measuredThrow: CGPoint? = nil, partialMove: Bool = false,
    zoomPixels: Double = 0
  ) -> String? {
    if action == .end {
      if !released && pose == .fist && profile == .windows { noVisibleRelease += 1 }
      if released
        && fling(at: time, ending: true, releaseTravel: releaseTravel, measuredThrow: measuredThrow)
      {
        return nil
      }
      end()
      return nil
    }
    guard AXIsProcessTrusted() else { return "Accessibility access required" }
    if case .begin(let gesture) = action { return begin(gesture, mode) }
    guard window != nil, stillFocused, let pid else { return "Focus changed" }
    switch action {
    case .move(let offset):
      let delta: CGPoint
      if profile == .design && pose == .fist {
        delta = pan.delta(offset, time: time)
      } else if browserPage {
        delta = CGPoint(x: 0, y: stroke.delta(offset.y, time: time, scale: pageScale))
      } else if profile == .design || (profile == .windows && pose == .two) {
        delta = (offset - sent) * 0.65
      } else {
        delta = offset - sent
      }
      let raw = offset - sent
      sent = offset
      guard delta != .zero else {
        if browserPage && abs(raw.y) > 12, let v = throwing.velocity(at: time, scroll: true),
          v.y * raw.y < 0
        {
          _ = fling(at: time, ending: false)
        }
        return nil
      }
      if gliding { cancelGlide() }
      // Partial palm motion is already covered by the measured release
      // displacement. Do not count it twice or accelerate from backup data.
      if !partialMove { throwing.add(raw, at: time) }
      generation += 1
      let token = generation
      let first = displayStep.start(delta, page: browserPage)
      let deadline = ProcessInfo.processInfo.systemUptime + 0.042
      if let error = render(first) {
        cancelStep()
        return error
      }
      if displayStep.remaining != .zero {
        DispatchQueue.main.asyncAfter(deadline: .now() + DisplayStep.interval) { [weak self] in
          guard let self, self.generation == token else { return }
          let tail = self.displayStep.finish()
          guard ProcessInfo.processInfo.systemUptime <= deadline,
            AXIsProcessTrusted(), self.stillFocused
          else { return }
          if self.render(tail) != nil { self.end() }
        }
      }
    case .zoom(let step):
      if profile == .design && zoomScale > 0 {
        guard hit(cursor, pid), !automaticCanvas || figmaFocused else {
          return "Canvas focus changed"
        }
        let amount = zoomPixels == 0 ? Double(step) * 40 : zoomPixels
        let packets = Self.zoomPackets(amount, scale: zoomScale)
        zoomRequested += packets.reduce(0) { $0 + abs($1) }
        for pixels in packets {
          guard front == pid, !CGEventSource.keyState(.combinedSessionState, key: 53),
            let event = Self.zoomEvent(at: cursor, pixels: Double(pixels), scale: 1)
          else { return "Zoom cancelled" }
          postZoom(event)
          zoomDelivered += abs(pixels)
        }
      } else if profile == .windows || profile == .design {
        if profile == .design && time - lastZoomKey < 0.115 { return nil }
        lastZoomKey = time
        key(step > 0 ? 24 : 27)
      } else {
        guard hit(cursor, pid) else { return "Pointer left target" }
        scroll(0, Int32(step), false)
      }
      if step > 0 { zoomIn += 1 } else { zoomOut += 1 }
    default: break
    }
    return nil
  }
  private func render(_ delta: CGPoint) -> String? {
    guard let window, let pid else { return "Focus changed" }
    displayed = displayed + delta
    let offset = displayed
    if profile == .design || browserPage {
      guard hit(cursor, pid), !automaticCanvas || figmaFocused else {
        return "Canvas focus changed"
      }
      if let event = Self.canvasEvent(at: cursor, delta: delta) {
        event.post(tap: .cghidEventTap)
        if browserPage {
          pageUpdates += 1
        } else if pose == .fist {
          panUpdates += 1
          panRight += max(0, Int(delta.x.rounded()))
          panLeft += max(0, -Int(delta.x.rounded()))
          panVertical += abs(Int(delta.y.rounded()))
          let t = ProcessInfo.processInfo.systemUptime
          if let last = priorPanAt {
            if t - last > 0.075 { gapCount += 1 }
          } else {
            panStarts += 1
          }
          priorPanAt = t
        }
      }
    } else if pose == .fist && profile == .windows {
      var p = start + offset
      let screens = NSScreen.screens
      if let top = screens.first?.frame.maxY {
        let bounds = screens.map { screen -> CGRect in
          let f = screen.visibleFrame
          return CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
        }
        p = Self.dragPosition(p, start: start, size: rect.size, screens: bounds)
      }
      p = CGPoint(x: p.x.rounded(), y: p.y.rounded())
      guard let v = AXValueCreate(.cgPoint, &p),
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v) == .success
      else { return "Cannot move this window" }
      windowMoves += 1
    } else if pose == .two && profile == .windows {
      guard hit(cursor, pid) else { return "Pointer left target" }
      scroll(Int32(delta.x.rounded()), Int32(delta.y.rounded()), true)
    } else {
      if button == nil {
        guard offset.length > 5, hit(start, pid) else { return nil }
        let b: CGMouseButton = (profile == .alt && pose == .fist) ? .left : .center
        button = b
        mouse(b == .left ? .leftMouseDown : .otherMouseDown, b, start)
      }
      guard let b = button else { return nil }
      let q = start + offset
      let p = CGPoint(
        x: max(rect.minX + 2, min(rect.maxX - 2, q.x)),
        y: max(rect.minY + 2, min(rect.maxY - 2, q.y)))
      mouse(b == .left ? .leftMouseDragged : .otherMouseDragged, b, p)
      cursor = p
    }
    return nil
  }
  // Keep an ordinary window inside the outer edges of the desktop. A shared
  // edge stays open so a drag can cross displays. Never snap a window that
  // was already partly off screen back into view at grab time.
  static func dragPosition(_ p: CGPoint, start: CGPoint, size: CGSize, screens: [CGRect]) -> CGPoint {
    guard let r = screens.max(by: { a, b in
      func area(_ screen: CGRect) -> CGFloat {
        let overlap = screen.intersection(CGRect(origin: p, size: size))
        return overlap.isNull ? 0 : overlap.width * overlap.height
      }
      let x = area(a), y = area(b)
      return x == y ? distance(p, size, a) > distance(p, size, b) : x < y
    }) else { return p }
    var q = contain(p, size, r)
    if p.y < r.minY && start.y < r.minY && start.y >= r.minY - 48 {
      q.y = max(p.y, start.y)
    }
    let vertical = screens.filter { $0 != r && $0.minX < p.x + size.width && $0.maxX > p.x }
    let horizontal = screens.filter { $0 != r && $0.minY < p.y + size.height && $0.maxY > p.y }
    if size.height <= r.height {
      if !vertical.contains(where: { $0.maxY > r.maxY }) {
        q.y = min(q.y, max(r.maxY - size.height, start.y))
      }
      if vertical.contains(where: { $0.minY < r.minY }) && p.y < r.minY {
        q.y = p.y
      }
    }
    if size.width <= r.width {
      if !horizontal.contains(where: { $0.minX < r.minX }) {
        q.x = max(q.x, min(start.x, r.minX))
      }
      if !horizontal.contains(where: { $0.maxX > r.maxX }) {
        q.x = min(q.x, max(start.x, r.maxX - size.width))
      }
    }
    return q
  }
  static func contain(_ p: CGPoint, _ s: CGSize, _ r: CGRect) -> CGPoint {
    let visible = min(96, s.width)
    return CGPoint(
      x: min(r.maxX - visible, max(r.minX + visible - s.width, p.x)),
      y: min(r.maxY - 40, max(r.minY, p.y)))
  }
  static func distance(_ p: CGPoint, _ s: CGSize, _ r: CGRect) -> Double {
    (p - contain(p, s, r)).length
  }
}
