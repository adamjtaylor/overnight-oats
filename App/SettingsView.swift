import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        TabView {
            GeneralPane()
                .tabItem { Label("General", systemImage: "gearshape") }
            ModelsPane()
                .tabItem { Label("Models", systemImage: "cpu") }
            PrivacyPane()
                .tabItem { Label("Privacy", systemImage: "lock.shield") }
        }
        .frame(width: 520, height: 380)
    }
}

private struct GeneralPane: View {
    var body: some View {
        Form {
            Text("Settings will be wired up in a later phase.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

private struct ModelsPane: View {
    var body: some View {
        Form {
            Text("Whisper and Ollama model management — coming soon.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

private struct PrivacyPane: View {
    var body: some View {
        Form {
            Text("Permission status and capture-mode defaults.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}
