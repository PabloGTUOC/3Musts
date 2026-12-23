import SwiftUI

struct AboutView: View {
    var body: some View {
        List {
            Section("Safety") {
                Text("3Musts is a personal habit tracker, not medical advice. Stop if you feel pain. The rib cues are general movement cues and not a treatment for rib flare.")
            }

            Section("Exercise Data") {
                Link(
                    "Exercise data by RepDB (repdb.co)",
                    destination: URL(string: "https://repdb.co")!
                )
                Link(
                    "Additional exercises from free-exercise-db",
                    destination: URL(string: "https://github.com/yuhonas/free-exercise-db")!
                )
            }
        }
        .navigationTitle("About")
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
}
