import Foundation
import OvernightOatsCore
@preconcurrency import WhisperKit

public enum TranscriberError: Error, Sendable {
    case microphonePermissionDenied
    case screenRecordingPermissionDenied
    case modelLoadFailed(String)
    case alreadyRunning
    case notRunning
}

/// Wraps WhisperKit + AudioStreamTranscriber to deliver a stream of confirmed +
/// pending transcript segments. Mic-only mode for Phase 1; system audio mode
/// will land in Phase 4 with a different audio path.
public actor LiveTranscriber {
    private let options: TranscriberOptions
    private var whisper: WhisperKit?
    private var stream: AudioStreamTranscriber?
    private var continuation: AsyncStream<TranscriptUpdate>.Continuation?
    private var isRunning: Bool = false

    public init(options: TranscriberOptions = .default) {
        self.options = options
    }

    public var modelName: String {
        options.modelName ?? "openai_whisper-large-v3-v20240930"
    }

    /// Initialize WhisperKit (downloads the model on first run). Safe to call
    /// multiple times — subsequent calls are no-ops.
    ///
    /// If the requested model is already on disk we point `modelFolder` at it
    /// directly so WhisperKit skips its HuggingFace round-trip. That round-trip
    /// can stall for minutes on a slow/blocked network even when the local
    /// cache is complete.
    public func warmUp() async throws {
        if whisper != nil { return }

        let modelsDir = options.modelsDirectory ?? Self.defaultModelsDirectory()
        try? FileManager.default.createDirectory(at: modelsDir, withIntermediateDirectories: true)

        let resolvedName = modelName
        let cachedModelFolder = Self.cachedModelFolder(in: modelsDir, modelName: resolvedName)
        let useCache = cachedModelFolder != nil

        let config = WhisperKitConfig(
            model: useCache ? nil : resolvedName,
            downloadBase: modelsDir,
            modelFolder: cachedModelFolder?.path,
            verbose: true,
            logLevel: .info,
            prewarm: false,
            load: true,
            download: !useCache
        )
        do {
            whisper = try await WhisperKit(config)
        } catch {
            throw TranscriberError.modelLoadFailed(String(describing: error))
        }
    }

    /// Returns the local folder for a WhisperKit model if its `.mlmodelc`
    /// bundles are already on disk (meaning the download is complete enough
    /// to skip the HuggingFace API call).
    private static func cachedModelFolder(in modelsDir: URL, modelName: String) -> URL? {
        let candidate = modelsDir
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent("argmaxinc", isDirectory: true)
            .appendingPathComponent("whisperkit-coreml", isDirectory: true)
            .appendingPathComponent(modelName, isDirectory: true)

        let required = ["AudioEncoder.mlmodelc", "TextDecoder.mlmodelc", "MelSpectrogram.mlmodelc"]
        for entry in required {
            let path = candidate.appendingPathComponent(entry).path
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
                return nil
            }
        }
        return candidate
    }

    /// Start mic-only live transcription. The returned AsyncStream emits a
    /// `TranscriptUpdate` whenever the underlying stream's confirmed/pending
    /// segments change. Stream finishes when `stop()` is called.
    public func startMicTranscription() async throws -> AsyncStream<TranscriptUpdate> {
        guard !isRunning else { throw TranscriberError.alreadyRunning }
        if whisper == nil { try await warmUp() }
        guard let whisper else {
            throw TranscriberError.modelLoadFailed("WhisperKit unavailable after warmUp")
        }
        guard await AudioProcessor.requestRecordPermission() else {
            throw TranscriberError.microphonePermissionDenied
        }

        let (asyncStream, cont) = AsyncStream.makeStream(of: TranscriptUpdate.self)
        self.continuation = cont

        let decoding = DecodingOptions(
            verbose: false,
            task: .transcribe,
            language: options.language,
            temperature: 0.0,
            sampleLength: 224,
            usePrefillPrompt: true,
            usePrefillCache: true,
            detectLanguage: options.language == nil,
            skipSpecialTokens: true,
            withoutTimestamps: false,
            wordTimestamps: false
        )

        let stream = AudioStreamTranscriber(
            audioEncoder: whisper.audioEncoder,
            featureExtractor: whisper.featureExtractor,
            segmentSeeker: whisper.segmentSeeker,
            textDecoder: whisper.textDecoder,
            tokenizer: whisper.tokenizer!,
            audioProcessor: whisper.audioProcessor,
            decodingOptions: decoding,
            useVAD: true,
            stateChangeCallback: { [weak self] _, newState in
                Task { [weak self] in
                    await self?.emit(state: newState)
                }
            }
        )

        self.stream = stream
        isRunning = true

        // `startStreamTranscription()` blocks for the lifetime of the recording
        // (it owns the realtime decoder loop). Run it in a detached task so we
        // can return the AsyncStream immediately and the caller can flip its
        // UI state to `.recording`.
        Task { [weak self] in
            do {
                try await stream.startStreamTranscription()
            } catch {
                await self?.handleStreamStartFailure(error)
            }
        }

        // Voice-processing mode (Apple's AEC + noise suppression + AGC) is a
        // property of the input node's audio unit. WhisperKit creates and
        // starts its `AVAudioEngine` inside an internal helper, so we can't
        // intercept before the engine starts. Workaround: give the engine a
        // beat to spin up, then briefly pause it, flip voice-processing on,
        // and restart. Best-effort; logs and continues without VP if anything
        // throws (some external mic configurations don't support it).
        if options.enableEchoCancellation {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                await self?.applyVoiceProcessing()
            }
        }

        return asyncStream
    }

    private func applyVoiceProcessing() {
        guard
            let processor = whisper?.audioProcessor as? AudioProcessor,
            let engine = processor.audioEngine
        else { return }
        let inputNode = engine.inputNode
        let wasRunning = engine.isRunning
        if wasRunning {
            engine.pause()
        }
        do {
            try inputNode.setVoiceProcessingEnabled(true)
        } catch {
            // Some external mic configurations refuse VP. Restart and continue
            // without echo cancellation rather than killing the recording.
            if wasRunning { try? engine.start() }
            return
        }
        if wasRunning {
            try? engine.start()
        }
    }

    private func handleStreamStartFailure(_ error: Error) {
        continuation?.finish()
        continuation = nil
        stream = nil
        isRunning = false
    }

    /// Stop the live transcription loop. Idempotent.
    public func stop() async {
        guard isRunning else { return }
        await stream?.stopStreamTranscription()
        continuation?.finish()
        continuation = nil
        stream = nil
        isRunning = false
    }

    private func emit(state: AudioStreamTranscriber.State) {
        let update = TranscriptUpdate(
            confirmed: state.confirmedSegments.map(Self.mapSegment),
            pending: state.unconfirmedSegments.map(Self.mapSegment)
        )
        continuation?.yield(update)
    }

    /// Map WhisperKit's `TranscriptionSegment` to our `TranscriptSegment`.
    /// Stable IDs are derived from `(seek, id, start)` so re-emissions of the
    /// same segment hit the same SwiftUI row identity.
    nonisolated static func mapSegment(_ s: TranscriptionSegment) -> TranscriptSegment {
        let stableID = stableUUID(seek: s.seek, segID: s.id, start: s.start)
        return TranscriptSegment(
            id: stableID,
            timestamp: TimeInterval(s.start),
            duration: TimeInterval(s.end - s.start),
            speakerLabel: nil,
            text: s.text.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private nonisolated static func stableUUID(seek: Int, segID: Int, start: Float) -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        var seekVal = UInt64(bitPattern: Int64(seek))
        var idVal = UInt64(bitPattern: Int64(segID))
        var startBits = UInt32(bitPattern: Int32(bitPattern: start.bitPattern))
        withUnsafeBytes(of: &seekVal) { bytes.replaceSubrange(0..<8, with: $0) }
        withUnsafeBytes(of: &idVal) { bytes.replaceSubrange(8..<16, with: $0) }
        // mix start into the lower bytes so segments with identical seek/id but
        // different start times still compare distinct
        let startBytes = withUnsafeBytes(of: &startBits) { Array($0) }
        for i in 0..<4 { bytes[12 + i] ^= startBytes[i] }
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    private static func defaultModelsDirectory() -> URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory())
        return appSupport
            .appendingPathComponent("OvernightOats", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }
}
