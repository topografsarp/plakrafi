import SwiftUI

@main
struct PlakRafiApp: App {
    @StateObject private var library = Library(demo: UserDefaults.standard.bool(forKey: "demo"))

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}
