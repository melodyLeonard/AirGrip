import AVFoundation
import Vision

guard CommandLine.arguments.count == 2 else { fatalError("Usage: extract /path/to/landscape.mov") }
let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let reader = try AVAssetReader(asset: asset)
guard let track = asset.tracks(withMediaType: .video).first, track.preferredTransform.b == 0 else {
  fatalError("Expected a landscape video")
}
let output = AVAssetReaderTrackOutput(
  track: track,
  outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
  ])
reader.add(output)
let req = VNDetectHumanHandPoseRequest()
req.maximumHandCount = 2
let handler = VNSequenceRequestHandler()
let orientation: CGImagePropertyOrientation = track.preferredTransform.a < 0 ? .down : .up
guard reader.startReading() else { fatalError("Video unavailable") }
while let sample = output.copyNextSampleBuffer() {
  try autoreleasepool {
    let image = CMSampleBufferGetImageBuffer(sample)!
    let width = CGFloat(CVPixelBufferGetWidth(image))
    let height = CGFloat(CVPixelBufferGetHeight(image))
    let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
    try handler.perform([req], on: image, orientation: orientation)
    let hands = try (req.results ?? []).map { obs -> [[Double]] in
      let all = try obs.recognizedPoints(.all)
      let keys: [VNHumanHandPoseObservation.JointName] = [
        .wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip, .indexMCP, .indexPIP, .indexDIP,
        .indexTip, .middleMCP, .middlePIP, .middleDIP, .middleTip, .ringMCP, .ringPIP, .ringDIP,
        .ringTip, .littleMCP, .littlePIP, .littleDIP, .littleTip,
      ]
      return keys.map { k in
        guard let p = all[k] else { return [-1, -1, 0] }
        return [(1 - p.location.x) * width, (1 - p.location.y) * height, Double(p.confidence)]
      }
    }
    let data = try JSONSerialization.data(withJSONObject: ["t": t, "hands": hands])
    print(String(decoding: data, as: UTF8.self))
  }
}

if reader.status != .completed { fatalError("Video read failed") }
