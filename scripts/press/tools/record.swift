import AVFoundation
import CoreMedia
import ScreenCaptureKit

// usage: record <out.mov> <seconds> <cursor 0|1> <pid> [<pid> ...]
// Records the main display at a constant 60 frames per second, showing only the windows of the given
// processes (the backdrop and the Debug build), so nothing else on the Mac can appear: not the menu bar, the
// Dock, notifications or any other app. ScreenCaptureKit hands over a frame only when the picture changes; each
// 1/60 s tick writes the newest one, so a still stretch repeats its frame. Touches <out.mov>.ready once the
// first frame has arrived, and prints how many distinct frames it received.
final class Recorder: NSObject, SCStreamOutput {
    let queue = DispatchQueue(label: "record", qos: .userInteractive)
    var latest: CVPixelBuffer?
    var distinct = 0
    var written = 0
    var skipped = 0
    var writer: AVAssetWriter!
    var input: AVAssetWriterInput!
    var adaptor: AVAssetWriterInputPixelBufferAdaptor!
    var timer: DispatchSourceTimer?
    let out: URL
    let seconds: Double

    init(_ out: URL, _ seconds: Double) {
        self.out = out
        self.seconds = seconds
    }

    func makeWriter(_ width: Int, _ height: Int) throws {
        try? FileManager.default.removeItem(at: out)
        writer = try AVAssetWriter(outputURL: out, fileType: .mov)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoQualityKey: 0.94, AVVideoExpectedSourceFrameRateKey: 60, AVVideoMaxKeyFrameIntervalKey: 60],
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        latest = buffer
        distinct += 1
        if timer == nil { startTicking() }
    }

    func startTicking() {
        FileManager.default.createFile(atPath: out.path + ".ready", contents: nil)
        let total = Int(seconds * 60)
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: .nanoseconds(1_000_000_000 / 60), leeway: .nanoseconds(0))
        var tick = 0
        t.setEventHandler { [self] in
            if tick >= total {
                t.cancel()
                finish()
                return
            }
            if input.isReadyForMoreMediaData, let latest {
                adaptor.append(latest, withPresentationTime: CMTime(value: CMTimeValue(tick), timescale: 60))
                written += 1
            } else {
                skipped += 1
            }
            tick += 1
        }
        timer = t
        t.resume()
    }

    func finish() {
        input.markAsFinished()
        writer.finishWriting { [self] in
            print("written=\(written) skipped=\(skipped) distinct=\(distinct) status=\(writer.status.rawValue)")
            try? FileManager.default.removeItem(atPath: out.path + ".ready")
            exit(writer.status == .completed && skipped == 0 ? 0 : 1)
        }
    }
}

let a = CommandLine.arguments
let recorder = Recorder(URL(fileURLWithPath: a[1]), Double(a[2])!)
let cursor = a[3] == "1"
let pids = Set(a.dropFirst(4).compactMap { pid_t($0) })
var stream: SCStream?
Task {
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { throw NSError(domain: "no display", code: 1) }
        let apps = content.applications.filter { pids.contains($0.processID) }
        guard apps.count == pids.count else { throw NSError(domain: "apps \(apps.count) of \(pids.count)", code: 2) }
        let mode = CGDisplayCopyDisplayMode(display.displayID)!
        let (width, height) = (mode.pixelWidth, mode.pixelHeight)
        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 8
        config.showsCursor = cursor
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.colorSpaceName = CGColorSpace.sRGB
        config.backgroundColor = .black
        try recorder.makeWriter(width, height)
        let filter = SCContentFilter(display: display, including: apps, exceptingWindows: [])
        let s = SCStream(filter: filter, configuration: config, delegate: nil)
        try s.addStreamOutput(recorder, type: .screen, sampleHandlerQueue: recorder.queue)
        try await s.startCapture()
        stream = s
    } catch {
        FileHandle.standardError.write("record: \(error)\n".data(using: .utf8)!)
        exit(2)
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + Double(a[2])! + 20) { exit(3) }
dispatchMain()
