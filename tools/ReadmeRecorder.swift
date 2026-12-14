import AppKit
import AVFoundation
import ScreenCaptureKit

/// WindowServer composites only this process. The desktop is never an input to the movie.
final class ReadmeRecorder: NSObject, SCStreamOutput {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let stream: SCStream
    private let frames = DispatchQueue(label: "ClipEdge.README.frames")
    private var firstFrame: CMTime?

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "ReadmeRecorder", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    /// The staged UI is synchronous; keep AppKit drawing while ScreenCaptureKit replies.
    private static func wait<T>(_ start: (@escaping (Result<T, Error>) -> Void) -> Void) throws -> T {
        var result: Result<T, Error>?
        start { value in DispatchQueue.main.async { result = value } }
        let deadline = Date().addingTimeInterval(20)
        while result == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        guard let result else { throw failure("Timed out waiting for the fixture recording.") }
        return try result.get()
    }

    init(url: URL, screen: NSScreen, capture: CGRect, background: CGColor) throws {
        let content: SCShareableContent = try Self.wait { finish in
            SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, error in
                if let content { finish(.success(content)) }
                else { finish(.failure(error ?? Self.failure("Screen capture permission is required."))) }
            }
        }
        let screenID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        guard let display = content.displays.first(where: { $0.displayID == screenID?.uint32Value }),
              let fixture = content.applications.first(where: { $0.processID == getpid() }) else {
            throw Self.failure("The display or the fixture application is unavailable for isolated capture.")
        }
        let filter = SCContentFilter(display: display, including: [fixture], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: capture.minX - screen.frame.minX, y: screen.frame.maxY - capture.maxY,
                                   width: capture.width, height: capture.height)
        config.width = Int(capture.width * screen.backingScaleFactor)
        config.height = Int(capture.height * screen.backingScaleFactor)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.backgroundColor = background
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        stream = SCStream(filter: filter, configuration: config, delegate: nil)

        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: config.width, AVVideoHeightKey: config.height
        ])
        input.expectsMediaDataInRealTime = true
        super.init()
        writer.add(input)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: frames)
    }

    func start() throws {
        guard writer.startWriting() else { throw writer.error ?? Self.failure("Cannot write the fixture movie.") }
        try Self.wait { finish in stream.startCapture { finish($0.map(Result.failure) ?? .success(())) } }
        let deadline = Date().addingTimeInterval(5)
        while frames.sync(execute: { firstFrame == nil }) && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        }
        guard frames.sync(execute: { firstFrame != nil }) else { throw Self.failure("No fixture frames arrived.") }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .screen, sampleBuffer.isValid, sampleBuffer.imageBuffer != nil,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              input.isReadyForMoreMediaData, writer.status == .writing else { return }
        if firstFrame == nil {
            firstFrame = sampleBuffer.presentationTimeStamp
            writer.startSession(atSourceTime: sampleBuffer.presentationTimeStamp)
        }
        input.append(sampleBuffer)
    }

    func stop() throws {
        try Self.wait { finish in stream.stopCapture { finish($0.map(Result.failure) ?? .success(())) } }
        frames.sync {
            writer.endSession(atSourceTime: CMClockGetTime(CMClockGetHostTimeClock()))
            input.markAsFinished()
        }
        try Self.wait { finish in
            writer.finishWriting { finish(self.writer.status == .completed ? .success(()) : .failure(self.writer.error ?? Self.failure("The movie did not finish."))) }
        }
    }
}
