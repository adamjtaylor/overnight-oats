import SwiftUI
import OvernightOatsCore

@main
struct OvernightOatsApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopover()
                .environment(appState)
        } label: {
            Label("overnight oats", systemImage: appState.menuBarIconName)
        }
        .menuBarExtraStyle(.window)

        Window("Meeting", id: WindowID.meeting.rawValue) {
            MeetingWindow()
                .environment(appState)
                .frame(minWidth: 720, minHeight: 480)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 880, height: 560)

        Window("History", id: WindowID.history.rawValue) {
            HistoryWindow()
                .environment(appState)
                .frame(minWidth: 720, minHeight: 480)
        }

        Settings {
            SettingsView()
                .environment(appState)
        }
    }
}

enum WindowID: String {
    case meeting
    case history
}
