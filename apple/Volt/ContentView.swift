import SwiftUI

struct ContentView: View {
    var body: some View {
        ContentUnavailableView(
            "Volt",
            systemImage: "lock.shield",
            description: Text("Your vault is coming soon.")
        )
    }
}

#Preview {
    ContentView()
}
