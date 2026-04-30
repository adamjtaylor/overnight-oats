import Foundation
@preconcurrency import AVFoundation

public enum MicCaptureError: Error, Sendable {
    case engineSetupFailed(String)
    case converterCreationFailed
    case alreadyRunning
}

/// Microphone capture via AVAudioEngine that emits 16 kHz mono Float32 PCM
/// chunks to an AsyncStream. Independent of WhisperKit so it can be paired
/// with system-audio capture and mixed before transcription.
public actor MicCaptureSource {
    public static let targetSampleRate: Double = 16_000

    private var engine: AVAudioEngine?
    private var continuation: AsyncStream<[Float]>.Continuation?

    public init() {}

    public var isRunning: Bool { engine?.isRunning ?? false }

    /// Start capturing. Returns an AsyncStream of chunks (one yielded per
    /// hardware buffer, ~10–25 ms at typical sample rates after resampling).
    public func start(enableEchoCancellation: Bool) async throws -> AsyncStream<[Float]> {
        if engine != nil { throw MicCaptureError.alreadyRunning }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode

        if enableEchoCancellation {
            // Best-effort: some external mics refuse VP. Fall through if it
            // throws — the caller will get raw mic audio instead.
            try? inputNode.setVoiceProcessingEnabled(true)
        }

        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard let desiredFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Self.targetSampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw MicCaptureError.converterCreationFailed
        }
        guard let converter = AVAudioConverter(from: inputFormat, to: desiredFormat) else {
            throw MicCaptureError.converterCreationFailed
        }

        let (asyncStream, cont) = AsyncStream.makeStream(of: [Float].self)
        self.continuation = cont
        self.engine = engine

        // Tap the input node. Convert each callback's PCM buffer to 16 kHz
        // mono and push to the AsyncStream. The tap fires on a Core Audio
        // thread; we hop into the actor via a Task.
        let bufferSize: AVAudioFrameCount = 4096
        inputNode.installTap(onBus: 0, bufferSize: bufferSize, format: inputFormat) { [weak self] inBuffer, _ in
            guard let self else { return }
            let ratio = Self.targetSampleRate / inBuffer.format.sampleRate
            let outCapacity = AVAudioFrameCount(Double(inBuffer.frameLength) * ratio + 32)
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: desiredFormat, frameCapacity: outCapacity) else {
                return
            }

            var nsError: NSError?
            // Box the consumed flag so Swift 6 strict concurrency stops
            // complaining about captured-var mutation in the @Sendable block.
            let consumed = ConsumedFlag()
            converter.convert(to: outBuffer, error: &nsError) { _, status in
                if consumed.value {
                    status.pointee = .endOfStream
                    return nil
                }
                consumed.value = true
                status.pointee = .haveData
                return inBuffer
            }
            if nsError != nil { return }

            let count = Int(outBuffer.frameLength)
            guard count > 0, let ptr = outBuffer.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: ptr, count: count))

            Task { [weak self] in await self?.yield(samples) }
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            self.engine = nil
            self.continuation = nil
            throw MicCaptureError.engineSetupFailed(String(describing: error))
        }
        return asyncStream
    }

    public func stop() async {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        continuation?.finish()
        continuation = nil
    }

    private func yield(_ samples: [Float]) {
        continuation?.yield(samples)
    }
}

private final class ConsumedFlag: @unchecked Sendable {
    var value: Bool = false
}
