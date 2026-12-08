import SwiftUI

/// Telefon dikeyken ana ekranı, yan çevrilince rafı gösterir.
struct RootView: View {
    @EnvironmentObject private var library: Library
    @State private var adding = false
    @State private var settings = false

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if geo.size.width > geo.size.height {
                    LandscapeView(size: geo.size, settings: $settings)
                } else {
                    HomeView(width: geo.size.width, adding: $adding, settings: $settings)
                }
            }
            .ignoresSafeArea(.keyboard)
            .background(Theme.background.ignoresSafeArea())
            .navigationDestination(for: Album.self) { DetailView(album: $0) }
        }
        .sheet(isPresented: $adding) { AddView() }
        .sheet(isPresented: $settings) { SettingsView() }
        .alert("Sorun", isPresented: Binding(
            get: { library.errorMessage != nil },
            set: { if !$0 { library.errorMessage = nil } })) {
            Button("Tamam", role: .cancel) {}
        } message: {
            Text(library.errorMessage ?? "")
        }
    }
}
