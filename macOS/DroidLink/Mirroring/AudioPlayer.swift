import AVFoundation
import Synchronization

/// Plays the phone's sound: 48 kHz, stereo, 16-bit.
final class AudioPlayer: Sendable {
    private static let sampleRate = 48_000.0
    /// More waiting sound than this would make it lag behind the picture.
    private static let maximumWaiting = Int(sampleRate * 0.2)

    private struct Engine: @unchecked Sendable {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        let format = AVAudioFormat(standardFormatWithSampleRate: AudioPlayer.sampleRate, channels: 2)!
        var waiting = 0
    }

    private let state = Mutex(Engine())

    init() {
        state.withLock { state in
            state.engine.attach(state.player)
            state.engine.connect(state.player, to: state.engine.mainMixerNode, format: state.format)
        }
    }

    var isMuted: Bool {
        get { state.withLock { $0.engine.mainMixerNode.outputVolume == 0 } }
        set { state.withLock { $0.engine.mainMixerNode.outputVolume = newValue ? 0 : 1 } }
    }

    func play(_ data: Data) {
        let frames = data.count / 4
        guard frames > 0 else { return }
        state.withLock { state in
            // The engine stops when the Mac's output changes, for example to headphones.
            if !state.engine.isRunning {
                state.player.stop()
                state.waiting = 0
                guard (try? state.engine.start()) != nil else { return }
            }
            guard state.waiting < Self.maximumWaiting,
                  let buffer = Self.buffer(from: data, frames: frames, format: state.format) else { return }
            state.waiting += frames
            state.player.scheduleBuffer(buffer) { [weak self] in
                // A separate queue, because `stop()` can call this while the lock is held.
                DispatchQueue.global(qos: .userInteractive).async { [weak self] in self?.finished(frames) }
            }
            if !state.player.isPlaying { state.player.play() }
        }
    }

    func stop() {
        state.withLock { state in
            state.player.stop()
            state.engine.stop()
        }
    }

    private func finished(_ frames: Int) {
        state.withLock { $0.waiting = max(0, $0.waiting - frames) }
    }

    static func buffer(from data: Data, frames: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        data.withUnsafeBytes { bytes in
            for frame in 0..<frames {
                for channel in 0..<2 {
                    let sample = bytes.loadUnaligned(fromByteOffset: (frame * 2 + channel) * 2, as: Int16.self)
                    channels[channel][frame] = Float(Int16(littleEndian: sample)) / 32768
                }
            }
        }
        return buffer
    }
}
