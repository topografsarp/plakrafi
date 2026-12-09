import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @AppStorage("sort") var sort = SortKey.added
    @AppStorage("marker") var marker = ShelfMarker.date
    @AppStorage("wood") var wood = false
    @AppStorage("dice") var dice = true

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
                    Text("Albüm bilgileri ve kapaklar MusicBrainz ve Cover Art Archive'dan gelir.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Bitti") { dismiss() } }
        }
    }
}
