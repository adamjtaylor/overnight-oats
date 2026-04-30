import SwiftUI

struct HistoryWindow: View {
    var body: some View {
        ContentUnavailableView(
            "No meetings yet",
            systemImage: "tray",
            description: Text("Past meetings will appear here once you've recorded one.")
        )
    }
}
