import AVFoundation
import Vision

struct Reading {
  let time: Double
  let points: [CGPoint?]
  let size: CGSize
  let issue: String?
  var movieTime: Double? = nil
  var written = false
  var hands: [Joints] = []
  var dropped = 0
  var processedAt = 0.0
}
final class HandCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  // AVFoundation calls both video delegates on the same serial queue.
  private var dropped = 0
  private let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "airgrip.vision", qos: .userInitiated)
  private let request = VNDetectHumanHandPoseRequest()
  private var handler = VNSequenceRequestHandler()
  private var take: GestureTake?
  private var saved: ((Bool) -> Void)?
  private var receive: ((Reading) -> Void)?
  // Capture at 60 fps halves the longest possible exposure, so a moving hand
  // blurs less. The recognizer still gets about 30 frames a second, the rate
  // its timing was tuned for. Coordinates stay in the original 1920 scale.
  private var fast = false
  private var lastFrame = CMTime.invalid
  private var smoothing: Smoothing?
  static func fastFormat(_ device: AVCaptureDevice) -> (AVCaptureDevice.Format, CMTime)? {
    for format in device.formats {
      let d = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
      guard d.width == 1280, d.height == 720 else { continue }
      for range in format.videoSupportedFrameRateRanges
      where range.maxFrameRate >= 59 && range.maxFrameRate <= 61 {
        return (format, range.minFrameDuration)
      }
    }
    return nil
  }
  static func devices() -> [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.external, .builtInWideAngleCamera], mediaType: .video, position: .unspecified
    ).devices.filter { !$0.isContinuityCamera }
  }
  func stop() {
    queue.async { [self] in
      receive = nil
      session.stopRunning()
      if let take, let saved { take.finish(saved) }
      take = nil
      saved = nil
      session.inputs.forEach { session.removeInput($0) }
      session.outputs.forEach { session.removeOutput($0) }
    }
  }
  // Apply a floor only on this output. Leave exposure, the shared device
  // format, recording sessions and the auxiliary stream alone.
  func requestNormalRate(_ complete: @escaping (String) -> Void) {
    queue.async { [self] in
      guard session.isRunning, take == nil,
        let device = (session.inputs.first as? AVCaptureDeviceInput)?.device,
        device.localizedName.lowercased().contains("c922"),
        let connection = session.outputs.first?.connection(with: .video),
        connection.isVideoMaxFrameDurationSupported
      else { return complete("unsupported") }
      let floor = connection.isVideoMinFrameDurationSupported
        ? connection.videoMinFrameDuration : .invalid
      for range in device.activeFormat.videoSupportedFrameRateRanges
        where range.maxFrameRate >= 29.9 && range.minFrameRate <= 30
      {
        let interval = max(range.minFrameDuration, CMTime(value: 1, timescale: 30))
        guard interval <= range.maxFrameDuration, !floor.isNumeric || interval >= floor
        else { continue }
        connection.videoMaxFrameDuration = interval
        return complete("requested30")
      }
      complete("formatLimited")
    }
  }
  func start(
    _ camera: AVCaptureDevice, auxiliary: Bool = false, movie: URL? = nil,
    saved: @escaping (Bool) -> Void = { _ in },
    _ send: @escaping (Reading) -> Void
  ) {
    stop()
    queue.async { [self] in
      dropped = 0
      take = movie.map(GestureTake.init)
      self.saved = saved
      func fail() {
        send(
          Reading(time: CACurrentMediaTime(), points: [], size: .zero, issue: "Camera unavailable"))
      }
      guard let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else {
        return fail()
      }
      session.addInput(input)
      let preset: AVCaptureSession.Preset = auxiliary ? .hd1280x720 : .hd1920x1080
      if session.canSetSessionPreset(preset) { session.sessionPreset = preset }
      let output = AVCaptureVideoDataOutput()
      output.alwaysDiscardsLateVideoFrames = true
      guard session.canAddOutput(output) else { return fail() }
      session.addOutput(output)
      if let c = output.connection(with: .video), c.isVideoMirroringSupported {
        c.automaticallyAdjustsVideoMirroring = false
        c.isVideoMirrored = false
      }
      request.maximumHandCount = 2
      handler = VNSequenceRequestHandler()
      receive = send
      output.setSampleBufferDelegate(self, queue: queue)
      let settings = UserDefaults.standard
      smoothing = movie == nil && !settings.bool(forKey: "noSmoothing") ? Smoothing() : nil
      fast = false
      lastFrame = .invalid
      // Keep the device locked until the session runs, or macOS restores the
      // format chosen by the session preset.
      var locked = false
      if movie == nil, !auxiliary, !settings.bool(forKey: "noFast"),
        let (format, interval) = Self.fastFormat(camera),
        (try? camera.lockForConfiguration()) != nil
      {
        locked = true
        camera.activeFormat = format
        camera.activeVideoMinFrameDuration = interval
        camera.activeVideoMaxFrameDuration = interval
        fast = true
      }
      session.startRunning()
      if locked { camera.unlockForConfiguration() }
      if !session.isRunning { fail() }
    }
  }
  func captureOutput(
    _ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    dropped += 1
  }
  func captureOutput(
    _ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let image = CMSampleBufferGetImageBuffer(buffer) else { return }
    if fast {
      let stamp = CMSampleBufferGetPresentationTimeStamp(buffer)
      if lastFrame.isNumeric, stamp > lastFrame, (stamp - lastFrame).seconds < 0.024 { return }
      lastFrame = stamp
    }
    let t = CACurrentMediaTime()
    var size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
    if fast { size = CGSize(width: 1920, height: 1920 * size.height / size.width) }
    let mark: (Double, Bool)?
    do { mark = try take?.append(buffer, size) } catch {
      receive?(Reading(time: t, points: [], size: .zero, issue: "Movie write failed"))
      return
    }
    let missed = dropped
    dropped = 0
    func deliver(_ p: [CGPoint?], _ issue: String? = nil, _ candidates: [Joints] = []) {
      receive?(
        Reading(
          time: t, points: p, size: size, issue: issue, movieTime: mark?.0,
          written: mark?.1 ?? false, hands: candidates,
          dropped: missed, processedAt: CACurrentMediaTime()))
    }
    do {
      try handler.perform([request], on: image, orientation: .up)
      let hands = request.results ?? []
      let found = try hands.map { obs -> Joints in
        let all = try obs.recognizedPoints(.all)
        let keys: [VNHumanHandPoseObservation.JointName] = [
          .wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip, .indexMCP, .indexPIP, .indexDIP,
          .indexTip, .middleMCP, .middlePIP, .middleDIP, .middleTip, .ringMCP, .ringPIP, .ringDIP,
          .ringTip, .littleMCP, .littlePIP, .littleDIP, .littleTip,
        ]
        let points: [CGPoint?] = keys.map { k in
          guard let p = all[k], p.confidence >= 0.32 else { return nil }
          return CGPoint(x: (1 - p.location.x) * size.width, y: (1 - p.location.y) * size.height)
        }
        return points
      }
      let candidates = smoothing?.read(found, time: t) ?? found
      deliver(
        candidates.count == 1 ? candidates[0] : [],
        candidates.isEmpty ? "Show a hand" : candidates.count > 1 ? "Use one hand" : nil, candidates
      )
    } catch { deliver([], "Tracking paused") }
  }
}

// Confined to the capture queue. Only the explicitly selected recording
// session supplies a URL. No microphone input or audio track.
final class GestureTake {
  static let prompts = [
    "Open palm • Get ready", "Grab and hold still", "Move your grab right", "Move it back left",
    "Open palm • Release", "Zoom in your way", "Zoom out your way", "Open palm • Release",
    "Scroll down your way", "Scroll back up", "Open palm • Release", "Relax your hand",
  ]
  static let interval = 2.5
  static let duration = Double(prompts.count) * interval * 2
  let url: URL
  private var writer: AVAssetWriter?
  private var input: AVAssetWriterInput?
  private var origin = CMTime.invalid
  init(_ url: URL) { self.url = url }
  func append(_ buffer: CMSampleBuffer, _ size: CGSize) throws -> (Double, Bool) {
    let pts = CMSampleBufferGetPresentationTimeStamp(buffer)
    if writer == nil {
      let w = try AVAssetWriter(outputURL: url, fileType: .mov)
      let video = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
          AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width),
          AVVideoHeightKey: Int(size.height),
          AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 6_000_000, AVVideoMaxKeyFrameIntervalKey: 30,
          ],
        ])
      video.expectsMediaDataInRealTime = true
      guard w.canAdd(video) else { throw CocoaError(.fileWriteUnknown) }
      w.add(video)
      guard w.startWriting() else { throw w.error ?? CocoaError(.fileWriteUnknown) }
      w.startSession(atSourceTime: pts)
      origin = pts
      writer = w
      input = video
    }
    guard let input, let writer, writer.status == .writing else {
      throw CocoaError(.fileWriteUnknown)
    }
    let elapsed = (pts - origin).seconds
    guard elapsed.isFinite, elapsed >= 0 else { throw CocoaError(.fileWriteUnknown) }
    guard elapsed < Self.duration, input.isReadyForMoreMediaData else { return (elapsed, false) }
    guard input.append(buffer) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    return (elapsed, true)
  }
  func finish(_ done: @escaping (Bool) -> Void) {
    guard let writer, writer.status == .writing else {
      done(false)
      return
    }
    input?.markAsFinished()
    writer.finishWriting { done(writer.status == .completed) }
  }
}

// One-second aggregates only. No frames or landmark data are retained.
struct FrameTiming {
  private var start: Double?
  private var delivered = 0, dropped = 0, stale = 0
  private var work = 0.0, queue = 0.0
  private(set) var summary = "timing=pending"

  private var slowWindows = 0
  private(set) var deliveredRate = 0
  private(set) var needsRateRequest = false

  mutating func observe(_ frame: Reading, received: Double, expired: Bool) {
    guard let start else { self.start = frame.time; return }
    delivered += 1
    dropped += frame.dropped
    if expired { stale += 1 }
    work += max(0, frame.processedAt - frame.time)
    queue += max(0, received - frame.processedAt)
    let elapsed = frame.time - start
    guard elapsed >= 1 else { return }
    let rate = Int((Double(delivered) / elapsed).rounded())
    let scale = 1000 / Double(delivered)
    let processing = Int((work * scale).rounded())
    let dispatch = Int((queue * scale).rounded())
    let line = "deliveredFPS=\(rate) dropped=\(dropped) stale=\(stale) processingMS=\(processing) queueMS=\(dispatch)"
    // A Vision backlog or a busy main queue needs less work, not more frames.
    let sourceLimited = (1...12).contains(rate) && elapsed < 1.6 && dropped == 0
      && stale == 0 && processing < 40 && dispatch < 40
    let streak = sourceLimited ? slowWindows + 1 : 0
    self = FrameTiming()
    slowWindows = streak
    deliveredRate = rate
    needsRateRequest = streak >= 2
    self.start = frame.time
    summary = line
  }
}
