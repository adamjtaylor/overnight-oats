import Foundation
import OvernightOatsCore
@preconcurrency import WhisperKit
import AudioCapture

/// Captures mic + system audio combined and transcribes in non-overlapping
/// 30-second windows by feeding `whisper.transcribe(audioArray:)`. Used in
/// "Mic + system" capture mode where WhisperKit's built-in
/// `AudioStreamTranscriber` (mic-only) doesn't fit.
public actor WindowedTranscriber {
    public static let sampleRate: Int = 16_000
    public static let windowSamples: Int = sampleRate * 30  // 30s

    private let options: TranscriberOptions
    private var whisper: WhisperKit?
    private var capture: CombinedCaptureSource?
    private var continuation: AsyncStream<TranscriptUpdate>.Continuation?

    private var ringBuffer: [Float] = []
    private var totalSamplesEmitted: Int = 0  // sample index where last window ended
    private var confirmedSegments: [TranscriptSegment] = []
    private var captureTask: Task<Void, Never>?
    private var schedulerTask: Task<Void, Never>?
    private var isRunning: Bool = false

    public init(options: TranscriberOptions = .default) {
        self.options = options
    }

    public var modelName: String {
        options.modelName ?? "openai_whisper-large-v3-v20240930"
    }

    public func warmUp() async throws {
        if whisper != nil { return }
        let modelsDir = options.modelsDirectory ?? Self.defaultModelsDirectory()
        try? FileManager.default.createDirectory(at: modelsDir, withIntermediateDirectories: true)

        let resolvedName = modelName
        let cachedFolder = Self.cachedModelFolder(in: modelsDir, modelName: resolvedName)
        let useCache = cachedFolder != nil

        let config = WhisperKitConfig(
            model: useCache ? nil : resolvedName,
            downloadBase: modelsDir,
            modelFolder: cachedFolder?.path,
            verbose: false,
            logLevel: .none,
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

    public func startCombinedTranscription() async throws -> AsyncStream<TranscriptUpdate> {
        guard !isRunning else { throw TranscriberError.alreadyRunning }
        if whisper == nil { try await warmUp() }

        // Permission flow: mic + screen recording must both be granted.
        if await PermissionsHelper.microphoneStatus() != .authorized {
            _ = await PermissionsHelper.requestMicrophone()
        }
        guard await PermissionsHelper.microphoneStatus() == .authorized else {
            throw TranscriberError.microphonePermissionDenied
        }
        if await PermissionsHelper.screenRecordingStatus() != .authorized {
            _ = await PermissionsHelper.requestScreenRecording()
        }
        guard await PermissionsHelper.screenRecordingStatus() == .authorized else {
            throw TranscriberError.screenRecordingPermissionDenied
        }

        let capture = CombinedCaptureSource()
        let stream = try await capture.start()
        self.capture = capture
        isRunning = true

        let (asyncStream, cont) = AsyncStream.makeStream(of: TranscriptUpdate.self)
        continuation = cont

        captureTask = Task { [weak self] in
            for await chunk in stream {
                await self?.append(chunk)
            }
        }
        schedulerTask = Task { [weak self] in
            while let self, !Task.isCancelled, await self.isRunning {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await self.maybeTranscribeWindow()
            }
        }

        return asyncStream
    }

    public func stop() async {
        guard isRunning else { return }
        isRunning = false
        captureTask?.cancel()
        schedulerTask?.cancel()
        await capture?.stop()
        capture = nil
        // Drain remaining buffered audio with a final partial window.
        if !ringBuffer.isEmpty {
            await transcribeCurrentWindow(final: true)
        }
        continuation?.finish()
        continuation = nil
        ringBuffer.removeAll()
    }

    private func append(_ samples: [Float]) {
        ringBuffer.append(contentsOf: samples)
    }

    private func maybeTranscribeWindow() async {
        if ringBuffer.count >= Self.windowSamples {
            await transcribeCurrentWindow(final: false)
        }
    }

    private func transcribeCurrentWindow(final: Bool) async {
        guard let whisper else { return }
        let take: Int
        if final {
            take = ringBuffer.count
        } else {
            take = min(ringBuffer.count, Self.windowSamples)
        }
        guard take > Self.sampleRate / 2 else { return }  // skip <0.5s
        let window = Array(ringBuffer.prefix(take))
        ringBuffer.removeFirst(take)

        let baseSeconds = Double(totalSamplesEmitted) / Double(Self.sampleRate)
        totalSamplesEmitted += take

        let decode = DecodingOptions(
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

        do {
            let results = try await whisper.transcribe(audioArray: window, decodeOptions: decode)
            for result in results {
                for seg in result.segments {
                    let mapped = TranscriptSegment(
                        timestamp: baseSeconds + TimeInterval(seg.start),
                        duration: TimeInterval(seg.end - seg.start),
                        speakerLabel: nil,
                        text: seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    confirmedSegments.append(mapped)
                }
            }
            continuation?.yield(TranscriptUpdate(confirmed: confirmedSegments, pending: []))
        } catch {
            // Skip this window on failure; keep going.
        }
    }

    // MARK: - Helpers

    private static func cachedModelFolder(in modelsDir: URL, modelName: String) -> URL? {
        let candidate = modelsDir
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent("argmaxinc", isDirectory: true)
            .appendingPathComponent("whisperkit-coreml", isDirectory: true)
            .appendingPathComponent(modelName, isDirectory: true)
        let required = ["AudioEncoder.mlmodelc", "TextDecoder.mlmodelc", "MelSpectrogram.mlmodelc"]
        for entry in required {
            var isDir: ObjCBool = false
            let path = candidate.appendingPathComponent(entry).path
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
                return nil
            }
        }
        return candidate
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
