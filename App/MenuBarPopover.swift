import SwiftUI
import OvernightOatsCore

struct MenuBarPopover: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var state = appState

        VStack(alignment: .leading, spacing: 12) {
            header

            Divider()

            Picker("Mode", selection: $state.captureMode) {
                Label("Mic only — fully on-device", systemImage: "lock.fill")
                    .tag(CaptureMode.micOnly)
                Label("Mic + system audio", systemImage: "speaker.wave.3.fill")
                    .tag(CaptureMode.micAndSystem)
            }
            .pickerStyle(.inline)
            .labelsHidden()

            Picker("Template", selection: $state.selectedTemplateName) {
                ForEach(state.availableTemplates, id: \.self) { name in
                    Text(name).tag(name)
                }
            }

            Picker("Model", selection: $state.ollamaModel) {
                if state.availableOllamaModels.isEmpty {
                    Text(state.ollamaModel).tag(state.ollamaModel)
                } else {
                    ForEach(state.availableOllamaModels, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
            }

            Divider()

            Button(action: startMeeting) {
                Label(startButtonLabel, systemImage: "record.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(state.phase != .idle)

            if let status = state.statusMessage {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack {
                Button("Library") { openWindow(id: WindowID.library.rawValue) }
                Spacer()
                Button("Settings") {
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(width: 320)
    }

    private var header: some View {
        HStack {
            Image(systemName: appState.menuBarIconName)
                .imageScale(.large)
            VStack(alignment: .leading, spacing: 2) {
                Text("overnight oats").font(.headline)
                Text(statusText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var statusText: String {
        switch appState.phase {
        case .idle: return "Ready"
        case .warmingUp: return "Loading model…"
        case .recording: return "Recording…"
        case .processing: return "Processing notes…"
        case .finished: return "Saved"
        }
    }

    private var startButtonLabel: String {
        switch appState.phase {
        case .idle: return "Start meeting"
        case .warmingUp: return "Loading…"
        case .recording: return "Recording"
        case .processing: return "Processing"
        case .finished: return "Done"
        }
    }

    private func startMeeting() {
        openWindow(id: WindowID.meeting.rawValue)
        appState.startMeeting()
    }
}
