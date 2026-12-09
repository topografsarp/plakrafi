import SwiftUI
import PhotosUI

enum DetailTab: String, CaseIterable, Identifiable {
    case album = "Albüm", press = "Baskı", notes = "Notlar"
    var id: String { rawValue }
}

struct DetailView: View {
    @EnvironmentObject var library: Library
    @Environment(\.verticalSizeClass) var verticalSizeClass
    @Environment(\.dismiss) var dismiss
    let albumID: UUID

    @State var tab = DetailTab.album
    @State var editing = false
    @State var confirmDelete = false
    @State var busy = false
    @State var message = ""
    @State var pickedPhoto: PhotosPickerItem?
    @State var pickingPhoto = false

    var body: some View {
        Group {
            if let album = library.album(albumID) {
                GeometryReader { geo in
                    if verticalSizeClass == .compact {
                        landscape(album, geo.size)
                    } else {
                        portrait(album, geo.size)
                    }
                }
                .sheet(isPresented: $editing) { EditView(album: album) }
            } else {
                Text("Albüm bulunamadı.").foregroundStyle(.secondary)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar { menu }
        .confirmationDialog("Bu albüm raftan silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Sil", role: .destructive) {
                library.delete(albumID)
            }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    library.setCover(image.squareCropped(), for: albumID)
                }
                pickedPhoto = nil
            }
        }
    }

    // MARK: Yerleşim

    private func landscape(_ album: Album, _ size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 36) {
            header(album, cover: min(size.height * 0.52, size.width * 0.28))
                .frame(width: size.width * 0.38, alignment: .leading)
            ScrollView { content(album) }
        }
        .padding(.horizontal, 28)
        .padding(.top, 8)
    }

    private func portrait(_ album: Album, _ size: CGSize) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(album, cover: min(size.width * 0.66, 320))
                content(album)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
    }

    private func header(_ album: Album, cover: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtView(album: album, size: cover)
                .padding(.bottom, 16)
            Text(album.title).font(.title.bold()).lineLimit(3)
            Button {
                library.searchText = album.artist
                library.path.removeAll()
            } label: {
                HStack(spacing: 4) {
                    Text(album.artist.isEmpty ? "Bilinmeyen sanatçı" : album.artist)
                    Image(systemName: "chevron.right").font(.subheadline)
                }
                .font(.title3)
                .foregroundStyle(.secondary)
            }
            let tags = ([album.year, album.genre] + album.styles).filter { !$0.isEmpty }
            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(tags, id: \.self) { tag in
                            Text(tag.uppercased(with: Locale(identifier: "en")))
                                .font(.system(size: 14, design: .monospaced))
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .overlay(Capsule().stroke(Color(white: 0.25), lineWidth: 1.5))
                        }
                    }
                    .padding(1)
                }
                .padding(.top, 8)
            }
            if album.autoFilled {
                Text("Bilgiler otomatik bulundu. Yanlışsa ••• → Düzenle.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 6)
            }
            if busy { ProgressView().padding(.top, 6) }
            if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private func content(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ForEach(DetailTab.allCases) { t in
                    Button { tab = t } label: {
                        Text(t.rawValue)
                            .font(.body.weight(tab == t ? .semibold : .regular))
                            .foregroundStyle(tab == t ? Color.black : Color.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(tab == t ? Color.white : Theme.card, in: Capsule())
                    }
                }
            }
            switch tab {
            case .album: albumTab(album)
            case .press: pressTab(album)
            case .notes: notesTab(album)
            }
        }
        .padding(.bottom, 30)
    }

    // MARK: Sekmeler

    @ViewBuilder
    private func albumTab(_ album: Album) -> some View {
        if album.tracks.isEmpty && album.credits.isEmpty {
            card { Text("Parça ve künye bilgisi yok. ••• → Bilgileri yeniden getir.").foregroundStyle(.secondary).padding(.vertical, 12) }
        }
        if !album.tracks.isEmpty {
            card(title: "Parçalar") {
                ForEach(Array(album.tracks.enumerated()), id: \.offset) { i, t in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(t.position.isEmpty ? "\(i + 1)" : t.position)
                            .font(.system(size: 14, design: .monospaced)).foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .leading)
                        Text(t.title)
                        Spacer()
                        Text(t.duration).font(.system(size: 14, design: .monospaced)).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 10)
                    if i < album.tracks.count - 1 { Divider() }
                }
            }
        }
        if !album.credits.isEmpty {
            card(title: "Künye") {
                ForEach(Array(album.credits.enumerated()), id: \.offset) { i, c in
                    row(c.role, c.name)
                    if i < album.credits.count - 1 { Divider() }
                }
            }
        }
    }

    private func pressTab(_ album: Album) -> some View {
        let released = [album.released.isEmpty ? album.year : album.released, album.country]
            .filter { !$0.isEmpty }.joined(separator: ", ")
        let rows = [("Plak şirketi", album.label), ("Katalog no", album.catalogNumber),
                    ("Çıkış", released), ("Biçim", album.formatDetail.isEmpty ? album.format.rawValue : album.formatDetail),
                    ("Barkod", album.barcode)].filter { !$0.1.isEmpty }
        return card {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                row(r.0, r.1)
                if i < rows.count - 1 || !album.pressNotes.isEmpty { Divider() }
            }
            if !album.pressNotes.isEmpty {
                Text(album.pressNotes).foregroundStyle(.secondary).padding(.vertical, 12)
            }
        }
    }

    private func notesTab(_ album: Album) -> some View {
        card {
            row("Eklenme", album.added.formatted(date: .long, time: .omitted))
            if !album.condition.isEmpty { Divider(); row("Kondisyon", album.condition) }
            Divider()
            Text(album.notes.isEmpty ? "Not yok. ••• → Düzenle ile ekleyebilirsin." : album.notes)
                .foregroundStyle(album.notes.isEmpty ? .secondary : .primary)
                .padding(.vertical, 12)
        }
    }

    private func card<C: View>(title: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title.uppercased(with: Locale(identifier: "tr")))
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.top, 14).padding(.bottom, 4)
            }
            content()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 12)
    }

    // MARK: ••• menüsü

    private var menu: some View {
        Menu {
            Button { editing = true } label: { Label("Düzenle", systemImage: "pencil") }
            Button { Task { await refresh() } } label: { Label("Bilgileri yeniden getir", systemImage: "arrow.clockwise") }
            Button { pickingPhoto = true } label: { Label("Kapağı galeriden seç", systemImage: "photo") }
            if let url = library.album(albumID)?.discogsSearch {
                Link(destination: url) { Label("Discogs'ta ara", systemImage: "safari") }
            }
            Button(role: .destructive) { confirmDelete = true } label: { Label("Raftan sil", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Diğer işlemler")
    }

    /// Bilgileri ve kapağı yeniden indirir; kendi notların ve kondisyon korunur.
    @MainActor
    private func refresh() async {
        guard let old = library.album(albumID) else { return }
        busy = true
        message = "Bilgiler aranıyor…"
        defer { busy = false }
        do {
            var id = old.musicBrainzID
            if id.isEmpty {
                let hits = try await MusicBrainz.search(text: "\(old.artist) \(old.title)")
                guard let best = hits.first else { message = "Bulunamadı."; return }
                id = best.id
            }
            let found = try await MusicBrainz.album(releaseID: id)
            var a = found.album
            a.id = old.id; a.added = old.added; a.notes = old.notes; a.condition = old.condition
            a.photoName = old.photoName; a.colorHex = old.colorHex
            library.update(a)
            if let cover = found.cover { library.setCover(cover, for: a.id) }
            message = ""
        } catch {
            message = error.localizedDescription
        }
    }
}
