import SwiftUI
import AppKit
import OvernightOatsCore
import Storage

struct LibraryWindow: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow

    @State private var meetings: [Meeting] = []
    @State private var search: String = ""
    @State private var loadError: String?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .navigationTitle("overnight oats")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.startMeeting()
                    openWindow(id: WindowID.meeting.rawValue)
                } label: {
                    Label("New Meeting", systemImage: "record.circle.fill")
                }
                .keyboardShortcut("n", modifiers: [.command])
                .disabled(appState.phase != .idle)
            }
        }
        .task {
            await reload()
        }
        .onChange(of: appState.phase) { _, newPhase in
            if case .finished = newPhase {
                Task { await reload() }
            }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search meetings", text: $search)
                    .textFieldStyle(.plain)
                    .onSubmit { Task { await reload() } }
            }
            .padding(8)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            if let err = loadError {
                ContentUnavailableView(
                    "Couldn't load meetings",
                    systemImage: "exclamationmark.triangle",
                    description: Text(err)
                )
            } else if meetings.isEmpty {
                ContentUnavailableView(
                    "No meetings yet",
                    systemImage: "tray",
                    description: Text("Click New Meeting to record your first one.")
                )
            } else {
                List(meetings) { meeting in
                    MeetingRow(meeting: meeting)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            NSWorkspace.shared.activateFileViewerSelecting([meeting.folderPath])
                        }
                }
                .listStyle(.sidebar)
            }
        }
        .frame(minWidth: 260)
    }

    private var detail: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.circle")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("overnight oats")
                .font(.title)
            Text("Local-first meeting notes. Click **New Meeting** in the toolbar to start.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func reload() async {
        do {
            let store = try MeetingStore()
            let results: [Meeting]
            if search.trimmingCharacters(in: .whitespaces).isEmpty {
                results = try await store.recent()
            } else {
                results = try await store.search(search)
            }
            meetings = results
            loadError = nil
        } catch {
            loadError = String(describing: error)
        }
    }
}

private struct MeetingRow: View {
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(meeting.title.isEmpty ? "Untitled" : meeting.title)
                .font(.body)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text(meeting.startedAt, style: .date)
                Text("•")
                Text(meeting.startedAt, style: .time)
                Text("•")
                Text(durationLabel)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var durationLabel: String {
        let mins = Int(meeting.duration / 60)
        if mins == 0 { return "<1m" }
        return "\(mins)m"
    }
}
