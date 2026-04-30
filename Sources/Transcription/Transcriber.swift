import Foundation
import OvernightOatsCore

/// Runtime configuration for the live transcriber.
public struct TranscriberOptions: Sendable {
    /// WhisperKit model name (e.g. `openai_whisper-large-v3-v20240930`,
    /// `openai_whisper-large-v3-turbo`, or `nil` for WhisperKit's recommended default).
    public var modelName: String?

    /// Force a language (`"en"`, `"es"`, …) or `nil` for auto-detection.
    public var language: String?

    /// Enable speaker diarization. Phase 7. Currently a no-op flag.
    public var enableDiarization: Bool

    /// Enable Apple's voice-processing mode on the mic input. This activates
    /// system-level acoustic echo cancellation, noise suppression, and AGC —
    /// the same stack FaceTime / Zoom use. With AEC on, the mic stops
    /// transcribing audio coming back through the speakers when meeting in
    /// mic-only mode without headphones.
    public var enableEchoCancellation: Bool

    /// Override of the model storage directory. Defaults to
    /// `~/Library/Application Support/OvernightOats/Models/`.
    public var modelsDirectory: URL?

    public init(
        modelName: String? = nil,
        language: String? = nil,
        enableDiarization: Bool = false,
        enableEchoCancellation: Bool = true,
        modelsDirectory: URL? = nil
    ) {
        self.modelName = modelName
        self.language = language
        self.enableDiarization = enableDiarization
        self.enableEchoCancellation = enableEchoCancellation
        self.modelsDirectory = modelsDirectory
    }

    public static let `default` = TranscriberOptions()
}

/// One snapshot from the live transcription loop. The transcriber distinguishes
/// **confirmed** segments (committed, will not change) from **unconfirmed** ones
/// (the model's current best guess for the most recent audio, may change).
public struct TranscriptUpdate: Sendable, Hashable {
    public let confirmed: [TranscriptSegment]
    public let pending: [TranscriptSegment]

    public init(confirmed: [TranscriptSegment], pending: [TranscriptSegment]) {
        self.confirmed = confirmed
        self.pending = pending
    }

    public var combined: [TranscriptSegment] { confirmed + pending }
}
