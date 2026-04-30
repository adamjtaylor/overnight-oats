import Foundation
import OvernightOatsCore

/// Streams normalized 16 kHz mono Float32 PCM audio to a consumer.
///
/// Concrete implementations:
/// - `MicCaptureSource` (AVAudioEngine, mic-only mode)
/// - `SystemCaptureSource` (ScreenCaptureKit, mic + system audio mode)
public protocol AudioCaptureSource: Sendable {
    /// Begin streaming audio. Calls `onAudio` with chunks of normalized PCM
    /// (16 kHz, mono, Float32). Throws if permissions or hardware are unavailable.
    func start(onAudio: @escaping @Sendable ([Float]) -> Void) async throws

    /// Stop streaming. Idempotent.
    func stop() async
}

public enum AudioCaptureError: Error, Sendable {
    case microphonePermissionDenied
    case screenRecordingPermissionDenied
    case noInputDevice
    case configurationFailed(String)
}

public extension CaptureMode {
    /// Pick the right capture source for this mode. Real implementations land in Phase 1 and 4.
    func makeSource() -> any AudioCaptureSource {
        // TODO: phase 1 = MicCaptureSource, phase 4 = SystemCaptureSource
        StubCaptureSource()
    }
}

private struct StubCaptureSource: AudioCaptureSource {
    func start(onAudio: @escaping @Sendable ([Float]) -> Void) async throws {}
    func stop() async {}
}
