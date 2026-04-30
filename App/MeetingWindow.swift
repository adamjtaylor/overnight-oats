import SwiftUI
import AppKit
import OvernightOatsCore

struct MeetingWindow: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState

        VStack(spacing: 0) {
            titleBar
            Divider()
            HSplitView {
                transcriptColumn
                    .frame(minWidth: 320)
                notesColumn
                    .frame(minWidth: 320)
            }
            if case .finished = appState.phase {
                Divider()
                finishedBanner
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Label(modeLabel, systemImage: modeIcon)
                    .foregroundStyle(modeColor)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: stop) {
                    Label("Stop", systemImage: "stop.circle.fill")
                }
                .keyboardShortcut(.return, modifiers: [.command])
                .disabled(appState.phase != .recording && appState.phase != .warmingUp)
            }
        }
        .navigationTitle("Meeting")
    }

    @ViewBuilder
    private var titleBar: some View {
        @Bindable var state = appState
        HStack(spacing: 8) {
            Image(systemName: "text.bubble")
                .foregroundStyle(.secondary)
            TextField("Untitled meeting", text: $state.meetingTitle)
                .textFieldStyle(.plain)
                .font(.title3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var transcriptColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if appState.liveTranscript.isEmpty {
                    Text(emptyTranscriptText)
                        .foregroundStyle(.secondary)
                        .padding()
                } else {
                    ForEach(appState.liveTranscript) { segment in
                        TranscriptSegmentRow(segment: segment)
                    }
                }
            }
            .padding()
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var emptyTranscriptText: String {
        switch appState.phase {
        case .warmingUp: return "Loading transcription model… first run may take a minute."
        case .recording: return "Listening…"
        case .processing: return "Processing notes…"
        default: return "Idle"
        }
    }

    @ViewBuilder
    private var notesColumn: some View {
        @Bindable var state = appState
        switch appState.phase {
        case .processing, .finished:
            processedNotesView
        default:
            VStack(alignment: .leading, spacing: 0) {
                Text("Your notes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                    .padding(.top, 8)
                TextEditor(text: $state.liveNotes)
                    .font(.system(.body, design: .monospaced))
                    .padding(8)
            }
        }
    }

    @ViewBuilder
    private var processedNotesView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Processed notes")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if appState.processedNotesPreview.isEmpty == false {
                    Button("Copy") {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(appState.processedNotesPreview, forType: .string)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)

            ScrollView {
                Text(displayedProcessedText)
                    .font(.system(.body, design: .default))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(8)
            }
        }
    }

    private var displayedProcessedText: String {
        if appState.processedNotesPreview.isEmpty {
            return "Streaming from Ollama…"
        }
        return appState.processedNotesPreview
    }

    @ViewBuilder
    private var finishedBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
            VStack(alignment: .leading) {
                Text(appState.statusMessage ?? "Saved").font(.callout)
                if let folder = appState.lastSavedFolder {
                    Text(folder.path).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let folder = appState.lastSavedFolder {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                }
            }
            Button("Done") { appState.dismissFinishedState() }
        }
        .padding(12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var modeLabel: String {
        switch appState.captureMode {
        case .micOnly: return "Mic only"
        case .micAndSystem: return "Mic + system"
        }
    }

    private var modeIcon: String {
        switch appState.captureMode {
        case .micOnly: return "lock.fill"
        case .micAndSystem: return "speaker.wave.3.fill"
        }
    }

    private var modeColor: Color {
        switch appState.captureMode {
        case .micOnly: return .green
        case .micAndSystem: return .yellow
        }
    }

    private func stop() {
        appState.stopMeeting()
    }
}

private struct TranscriptSegmentRow: View {
    let segment: TranscriptSegment

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(segment.timestamp.hms)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.tertiary)
            if let speaker = segment.speakerLabel {
                Text(speaker)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(segment.text)
                .textSelection(.enabled)
        }
    }
}

private extension TimeInterval {
    var hms: String {
        let total = Int(self)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%02d:%02d", m, s)
    }
}
