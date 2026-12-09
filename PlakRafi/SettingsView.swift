import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @AppStorage("sort") var sort = SortKey.added
    @AppStorage("marker") var marker = ShelfMarker.date
    @AppStorage("wood") var wood = false
    @AppStorage("dice") var dice = true
    @State var key = KeyStore.read()
    @State var testResult = ""
    @State var testing = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Sıralama") {
                    Picker("Sırala", selection: $sort) {
                        ForEach(SortKey.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
                Section("Yan çevirince açılan raf") {
                    Picker("Ayraç", selection: $marker) {
                        ForEach(ShelfMarker.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Toggle("Ahşap raf tahtası", isOn: $wood)
                    Toggle("Zar düğmesi", isOn: $dice)
                }
                Section {
                    SecureField("Gemini anahtarı", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Link("Ücretsiz anahtar al", destination: URL(string: "https://aistudio.google.com/apikey")!)
                    Button(testing ? "Deneniyor…" : "Anahtarı dene") {
                        KeyStore.write(key.trimmingCharacters(in: .whitespacesAndNewlines))
                        testing = true
                        Task {
                            testResult = await CoverAI.test()
                            testing = false
                        }
                    }
                    .disabled(testing || key.isEmpty)
                    if !testResult.isEmpty { Text(testResult).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Kapaktan tanıma")
                } footer: {
                    Text("Anahtar yalnızca bu telefonda saklanır. Kapak fotoğrafı tanınmak için Google'a gönderilir; ücretsiz planda Google bu fotoğrafları ürünlerini geliştirmek için kullanabilir.")
                }
                Section {
                    Text("Albüm bilgileri ve kapaklar MusicBrainz ve Cover Art Archive'dan gelir.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Bitti") {
                    KeyStore.write(key.trimmingCharacters(in: .whitespacesAndNewlines))
                    dismiss()
                }
            }
        }
    }
}
