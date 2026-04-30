import Foundation
import Observation
import OvernightOatsCore
import Transcription
import Storage
import NotesProcessing

@Observable
@MainActor
final class AppState {
    enum RecordingPhase: Equatable {
        case idle
        case warmingUp
        case recording
        case processing
        case finished(meetingID: UUID)
    }

    var captureMode: CaptureMode = .micOnly
    var phase: RecordingPhase = .idle
    var liveTranscript: [TranscriptSegment] = []
    var liveNotes: String = ""
    var selectedTemplateName: String = "general-meeting"
    var availableTemplates: [String] = ["general-meeting", "1-on-1", "interview", "brainstorm", "decision-log"]
    var ollamaModel: String = "gemma4:e4b"
    var availableOllamaModels: [String] = []
    var meetingStartedAt: Date?
    var meetingTitle: String = ""
    var statusMessage: String?
    var lastSavedFolder: URL?
    var processedNotesPreview: String = ""

    private enum ActiveTranscriber {
        case mic(LiveTranscriber)
        case combined(WindowedTranscriber)

        func stop() async {
            switch self {
            case .mic(let t): await t.stop()
            case .combined(let t): await t.stop()
            }
        }

        func modelName() async -> String {
            switch self {
            case .mic(let t): return await t.modelName
            case .combined(let t): return await t.modelName
            }
        }
    }

    private var transcriber: ActiveTranscriber?
    private var streamTask: Task<Void, Never>?
    private var meetingStore: MeetingStore?

    var menuBarIconName: String {
        switch phase {
        case .idle: return "waveform.circle"
        case .warmingUp: return "arrow.triangle.2.circlepath.circle"
        case .recording: return "record.circle"
        case .processing: return "ellipsis.circle"
        case .finished: return "checkmark.circle"
        }
    }

    func startMeeting() {
        guard phase == .idle else { return }
        liveTranscript = []
        liveNotes = ""
        processedNotesPreview = ""
        meetingStartedAt = Date()
        meetingTitle = ""
        phase = .warmingUp
        statusMessage = "Loading transcription model…"

        let opts = TranscriberOptions()
        let mode = captureMode

        streamTask = Task { [weak self] in
            do {
                let stream: AsyncStream<TranscriptUpdate>
                let active: ActiveTranscriber
                switch mode {
                case .micOnly:
                    let t = LiveTranscriber(options: opts)
                    stream = try await t.startMicTranscription()
                    active = .mic(t)
                case .micAndSystem:
                    let t = WindowedTranscriber(options: opts)
                    stream = try await t.startCombinedTranscription()
                    active = .combined(t)
                }
                await MainActor.run {
                    self?.transcriber = active
                    self?.phase = .recording
                    self?.statusMessage = nil
                }
                for await update in stream {
                    await MainActor.run {
                        self?.liveTranscript = update.combined
                    }
                }
            } catch {
                let message = String(describing: error)
                await MainActor.run {
                    self?.phase = .idle
                    self?.statusMessage = "Failed to start: \(message)"
                }
            }
        }
    }

    func stopMeeting() {
        guard phase == .recording || phase == .warmingUp else { return }
        let startedAt = meetingStartedAt ?? Date()
        let duration = Date().timeIntervalSince(startedAt)
        let title = meetingTitle.isEmpty ? Self.fallbackTitle(at: startedAt) : meetingTitle
        let notes = liveNotes
        let segments = liveTranscript
        let mode = captureMode
        let llmModel = ollamaModel
        let templateName = selectedTemplateName

        phase = .processing
        statusMessage = "Stopping recording…"
        processedNotesPreview = ""

        Task { [weak self] in
            guard let self else { return }
            let active = self.transcriber
            await active?.stop()
            let whisperModel = await active?.modelName() ?? "unknown"

            self.streamTask?.cancel()
            self.streamTask = nil
            self.transcriber = nil

            let transcriptMarkdown = segments.renderMarkdown()
            let notesRoot = MeetingStore.defaultNotesRoot()
            let templatesRoot = Self.bundledTemplatesRoot()

            // Run Ollama processing first; tokens stream to UI live.
            let processor = MeetingProcessor(templatesRoot: templatesRoot)
            self.statusMessage = "Processing notes with \(llmModel)…"

            let processed: String
            do {
                processed = try await processor.process(
                    templateName: templateName,
                    userNotes: notes,
                    transcript: transcriptMarkdown,
                    model: llmModel,
                    onToken: { [weak self] token in
                        Task { @MainActor [weak self] in
                            self?.processedNotesPreview += token
                        }
                    }
                )
            } catch {
                let detail = String(describing: error)
                self.statusMessage = "Ollama processing failed: \(detail). Saved transcript only."
                processed = Self.placeholderProcessedNotes(
                    notes: notes,
                    transcript: transcriptMarkdown,
                    error: detail
                )
            }

            // Persist to filesystem + SQLite index.
            let writer = MarkdownWriter(notesRoot: notesRoot)
            let meeting = Meeting(
                startedAt: startedAt,
                duration: duration,
                title: title,
                captureMode: mode,
                whisperModel: whisperModel,
                llmModel: llmModel,
                templateName: templateName,
                folderPath: notesRoot
            )

            do {
                let folder = try writer.write(
                    meeting: meeting,
                    finalNotes: processed,
                    transcript: transcriptMarkdown,
                    rawNotes: notes
                )
                let store = try Self.loadStore(existing: self.meetingStore)
                self.meetingStore = store
                try await store.insert(meeting, transcript: transcriptMarkdown, notes: notes)

                self.lastSavedFolder = folder
                self.processedNotesPreview = processed
                if self.statusMessage?.contains("failed") != true {
                    self.statusMessage = "Saved → \(folder.lastPathComponent)"
                }
                self.phase = .finished(meetingID: meeting.id)
            } catch {
                self.statusMessage = "Save failed: \(String(describing: error))"
                self.phase = .idle
            }
        }
    }

    func dismissFinishedState() {
        if case .finished = phase {
            phase = .idle
            statusMessage = nil
            processedNotesPreview = ""
        }
    }

    // MARK: - Helpers

    private static func loadStore(existing: MeetingStore?) throws -> MeetingStore {
        if let existing { return existing }
        return try MeetingStore()
    }

    private static func bundledTemplatesRoot() -> URL {
        // Templates ship inside the app bundle under `Templates/`.
        if let url = Bundle.main.resourceURL?.appendingPathComponent("Templates") {
            return url
        }
        // Fallback for SPM-only test contexts.
        return URL(fileURLWithPath: NSTemporaryDirectory())
    }

    private static func fallbackTitle(at date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d, h:mm a"
        return "Meeting — \(fmt.string(from: date))"
    }

    private static func placeholderProcessedNotes(
        notes: String,
        transcript: String,
        error: String
    ) -> String {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        var body = "## Notes (raw)\n\n"
        body += trimmed.isEmpty ? "_No notes were taken._" : trimmed
        body += "\n\n> ⚠ Ollama processing did not complete: \(error)\n"
        body += "> The transcript was saved alongside this file.\n"
        return body
    }
}
