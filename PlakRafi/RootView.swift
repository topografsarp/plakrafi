import SwiftUI

/// Telefon dikeyken ana ekranı, yan çevrilince rafı gösterir.
struct RootView: View {
    @EnvironmentObject var library: Library
    /// Yan çevrilmiş iPhone'da dikey boyut sınıfı 'compact' olur; klavye bunu değiştirmez.
    @Environment(\.verticalSizeClass) var verticalSizeClass
    @State private var adding = false
    @State private var settings = false

    /// Ekran görüntüsü için: -demo YES -screen home|shelf|detail
    private let screen = UserDefaults.standard.string(forKey: "screen") ?? ""

    var body: some View {
        NavigationStack(path: $library.path) {
            GeometryReader { geo in
                if screen == "shelf" {
                    // Simülatör dik dururken yan ekranı çizer.
                    LandscapeView(size: CGSize(width: geo.size.height, height: geo.size.width))
                        .frame(width: geo.size.height, height: geo.size.width)
                        .rotationEffect(.degrees(90))
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                } else if verticalSizeClass == .compact {
                    LandscapeView(size: geo.size)
                } else {
                    HomeView(width: geo.size.width, adding: $adding, settings: $settings)
                }
            }
            .ignoresSafeArea(.keyboard)
            .background(Theme.background.ignoresSafeArea())
            .navigationDestination(for: UUID.self) { DetailView(albumID: $0) }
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
        .onAppear {
            if screen == "detail", let id = library.selectedID { library.path = [id] }
        }
    }
}
