import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var token = TokenStore.read()
    @AppStorage("shelfMode") private var mode = ShelfMode.shelf
    @AppStorage("shelfBackground") private var background = ShelfBackground.black
    @AppStorage("showShuffle") private var showShuffle = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Yan çevirince") {
                    Picker("Açılış", selection: $mode) {
                        ForEach(ShelfMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Arka plan", selection: $background) {
                        ForEach(ShelfBackground.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Karıştır düğmesi", isOn: $showShuffle)
                }

                Section {
                    SecureField("Kişisel erişim anahtarı", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Link("Anahtarı Discogs'ta oluştur",
                         destination: URL(string: "https://www.discogs.com/settings/developers")!)
                } header: {
                    Text("Discogs")
                } footer: {
                    Text("Anahtar yalnızca bu telefonda saklanır.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Bitti") {
                    TokenStore.write(token.trimmingCharacters(in: .whitespacesAndNewlines))
                    dismiss()
                }
            }
        }
    }
}
