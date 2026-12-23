import SwiftUI
import ThreeMustsKit

struct ContentView: View {
    var body: some View {
        VStack(spacing: 6) {
            Text("3Musts")
                .font(.headline)
            Text("\(Must.allCases.count) musts")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ContentView()
}
