import SwiftUI
import ThreeMustsKit

struct ContentView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Must.allCases, id: \.self) { must in
                        Text(must.rawValue.capitalized)
                    }
                } header: {
                    Text("Daily Musts")
                }

                Section {
                    NavigationLink("About") {
                        AboutView()
                    }
                }
            }
            .navigationTitle("3Musts")
        }
    }
}

#Preview {
    ContentView()
}
