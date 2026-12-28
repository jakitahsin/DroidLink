import AVFoundation

/// Decodes and shows video. Apple allows a renderer to be used from any thread, and only the
/// session's video task uses this one.
final class VideoRenderer: @unchecked Sendable {
    private let renderer: AVSampleBufferVideoRenderer
    private var builder = H264SampleBuilder()
    private var needsKeyFrame = true

    init(_ renderer: AVSampleBufferVideoRenderer) {
        self.renderer = renderer
    }

    func configure(with data: Data) throws {
        try builder.configure(with: data)
        needsKeyFrame = true
    }

    /// Returns false when the decoder stopped and needs a new key frame from the phone.
    func show(_ data: Data, isKeyFrame: Bool) throws -> Bool {
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
            renderer.flush()
            needsKeyFrame = true
            if !isKeyFrame { return false }
        }
        if needsKeyFrame, !isKeyFrame { return true }
        needsKeyFrame = false
        renderer.enqueue(try builder.sample(from: data))
        return true
    }
}
