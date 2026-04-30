import Foundation
@preconcurrency import AVFoundation
import CoreMedia
@preconcurrency import ScreenCaptureKit

public enum SystemCaptureError: Error, Sendable {
    case noDisplay
    case streamSetupFailed(String)
    case alreadyRunning
}

/// Captures system audio (everything routed to speakers / output) via
/// ScreenCaptureKit and emits 16 kHz mono Float32 PCM chunks to an
/// AsyncStream. Skips video by configuring a 2x2 stub frame at 1 fps.
public actor SystemCaptureSource {
    public static let targetSampleRate: Double = 16_000

    private var stream: SCStream?
    private var output: AudioStreamOutput?
    private var continuation: AsyncStream<[Float]>.Continuation?

    public init() {}

    public func start() async throws -> AsyncStream<[Float]> {
        if stream != nil { throw SystemCaptureError.alreadyRunning }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch {
            throw SystemCaptureError.streamSetupFailed("Screen Recording permission not granted: \(error)")
        }
        guard let display = content.displays.first else {
            throw SystemCaptureError.noDisplay
        }

        // We need a content filter to start an SCStream. We pick a display
        // and exclude the empty list — this gives us all system audio.
        // ScreenCaptureKit captures video too, but we configure a tiny stub
        // frame so it costs nothing.
        let filter = SCContentFilter(
            display: display,
            excludingApplications: [],
            exceptingWindows: []
        )

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = Int(Self.targetSampleRate)
        config.channelCount = 1
        // Stub video config: 2x2, 1 fps. We never read these frames.
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        config.queueDepth = 6

        let (asyncStream, cont) = AsyncStream.makeStream(of: [Float].self)
        self.continuation = cont

        let output = AudioStreamOutput { [weak self] samples in
            Task { [weak self] in await self?.yield(samples) }
        }
        self.output = output

        let scStream = SCStream(filter: filter, configuration: config, delegate: nil)
        do {
            try scStream.addStreamOutput(output, type: .audio, sampleHandlerQueue: .global(qos: .userInitiated))
            // Add a no-op video output so SCStream is happy.
            try scStream.addStreamOutput(output, type: .screen, sampleHandlerQueue: .global(qos: .background))
            try await scStream.startCapture()
        } catch {
            self.continuation = nil
            self.output = nil
            throw SystemCaptureError.streamSetupFailed(String(describing: error))
        }
        self.stream = scStream
        return asyncStream
    }

    public func stop() async {
        if let stream {
            try? await stream.stopCapture()
        }
        stream = nil
        output = nil
        continuation?.finish()
        continuation = nil
    }

    private func yield(_ samples: [Float]) {
        continuation?.yield(samples)
    }
}

// MARK: - SCStreamOutput

private final class AudioStreamOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let onAudio: ([Float]) -> Void

    init(onAudio: @escaping ([Float]) -> Void) {
        self.onAudio = onAudio
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        guard let samples = Self.convertToFloatMono(sampleBuffer) else { return }
        onAudio(samples)
    }

    /// Pull Float32 mono samples out of a CMSampleBuffer. Handles common
    /// formats from ScreenCaptureKit. If multi-channel, mixes by averaging.
    private static func convertToFloatMono(_ sampleBuffer: CMSampleBuffer) -> [Float]? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return nil
        }
        let asbd = asbdPtr.pointee
        let numFrames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numFrames > 0 else { return nil }
        let channels = Int(asbd.mChannelsPerFrame)
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0

        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return nil }
        var dataLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &dataLength, dataPointerOut: &dataPointer) == kCMBlockBufferNoErr,
              let bytes = dataPointer else {
            return nil
        }

        var output = [Float](repeating: 0, count: numFrames)

        if isFloat && asbd.mBitsPerChannel == 32 {
            let floatPtr = UnsafeRawPointer(bytes).assumingMemoryBound(to: Float.self)
            if channels == 1 {
                for i in 0..<numFrames { output[i] = floatPtr[i] }
            } else if isInterleaved {
                for i in 0..<numFrames {
                    var sum: Float = 0
                    for c in 0..<channels { sum += floatPtr[i * channels + c] }
                    output[i] = sum / Float(channels)
                }
            } else {
                // Non-interleaved: average across channel buffers.
                let perChannelFrames = numFrames
                for i in 0..<numFrames {
                    var sum: Float = 0
                    for c in 0..<channels {
                        sum += floatPtr[c * perChannelFrames + i]
                    }
                    output[i] = sum / Float(channels)
                }
            }
        } else if !isFloat && asbd.mBitsPerChannel == 16 {
            // Int16 PCM → Float
            let scale: Float = 1.0 / 32768.0
            let int16Ptr = UnsafeRawPointer(bytes).assumingMemoryBound(to: Int16.self)
            if channels == 1 {
                for i in 0..<numFrames { output[i] = Float(int16Ptr[i]) * scale }
            } else if isInterleaved {
                for i in 0..<numFrames {
                    var sum: Int32 = 0
                    for c in 0..<channels { sum += Int32(int16Ptr[i * channels + c]) }
                    output[i] = Float(sum) / Float(channels) * scale
                }
            } else {
                let perChannelFrames = numFrames
                for i in 0..<numFrames {
                    var sum: Int32 = 0
                    for c in 0..<channels { sum += Int32(int16Ptr[c * perChannelFrames + i]) }
                    output[i] = Float(sum) / Float(channels) * scale
                }
            }
        } else {
            return nil
        }

        return output
    }
}
