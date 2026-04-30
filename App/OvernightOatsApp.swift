import SwiftUI
import OvernightOatsCore

@main
struct OvernightOatsApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        // Library is the main / default window. SwiftUI opens the first
        // non-Settings Scene at launch.
        Window("overnight oats", id: WindowID.library.rawValue) {
            LibraryWindow()
                .environment(appState)
                .frame(minWidth: 720, minHeight: 480)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 980, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Meeting") {
                    appState.startMeeting()
                }
                .keyboardShortcut("n", modifiers: [.command])
            }
        }

        Window("Meeting", id: WindowID.meeting.rawValue) {
            MeetingWindow()
                .environment(appState)
                .frame(minWidth: 720, minHeight: 480)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 880, height: 560)

        MenuBarExtra {
            MenuBarPopover()
                .environment(appState)
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appState)
        }
    }

    @ViewBuilder
    private var menuBarLabel: some View {
        switch appState.phase {
        case .idle:
            // Auto-tinted by macOS: white on dark menu bar, black on light.
            Image("MenuBarIcon")
                .renderingMode(.template)
        case .recording:
            // Same jar shape but tinted red so it's obvious we're hot.
            Image("MenuBarIcon")
                .renderingMode(.template)
                .foregroundStyle(.red)
        case .warmingUp, .processing:
            Image(systemName: appState.menuBarIconName)
        case .finished:
            Image(systemName: appState.menuBarIconName)
                .foregroundStyle(.green)
        }
    }
}

enum WindowID: String {
    case library
    case meeting
}
