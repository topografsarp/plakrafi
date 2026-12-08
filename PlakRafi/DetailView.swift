import SwiftUI

struct DetailView: View {
    let album: Album
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @State var tab = 0
    @State var confirmDelete = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    CoverView(album: album, size: 240)
                    Text(album.title).font(.title.bold())
                    Text(album.year > 0 ? "\(album.artist) · \(String(album.year))" : album.artist)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)

                Picker("Bölüm", selection: $tab) {
                    Text("Şarkılar").tag(0)
                    Text("Baskı").tag(1)
                    Text("Künye").tag(2)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }

            Section {
                switch tab {
                case 0:
                    ForEach(Array(album.tracks.enumerated()), id: \.offset) { _, t in
                        LabeledContent("\(t.position)  \(t.title)", value: t.duration)
                    }
                case 1:
                    row("Biçim", album.format.rawValue)
                    row("Tür", album.genre)
                    row("Plak şirketi", album.label)
                    row("Katalog no", album.catalogNumber)
                    row("Ülke", album.country)
                    row("Barkod", album.barcode)
                default:
                    ForEach(Array(album.credits.enumerated()), id: \.offset) { _, c in
                        LabeledContent(c.name, value: c.role)
                    }
                }
            }

            Section {
                if let url = URL(string: "https://www.discogs.com/release/\(album.releaseID)") {
                    Link("Discogs sayfası", destination: url)
                }
                Button("Rafta göster") {
                    library.selectedID = album.id
                    dismiss()
                }
                Button("Raftan sil", role: .destructive) { confirmDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(
            LinearGradient(colors: [album.spineColor, Theme.background], startPoint: .top, endPoint: .center)
                .ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .confirmationDialog("Bu albüm silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Sil", role: .destructive) {
                library.delete(album)
                dismiss()
            }
        }
    }

    @ViewBuilder
    private func row(_ name: String, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(name, value: value) }
    }
}
