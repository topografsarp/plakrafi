import SwiftUI
import PhotosUI

/// Fotoğraftan albümü bulur ve kendiliğinden rafa ekler.
/// Önce albüm bulunur (ör. Pink Floyd – Animals), sonra seçilen biçime uyan baskısı eklenir.
struct AddView: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss

    @AppStorage("addFormat") var format = MediaFormat.vinyl
    @State var photo: UIImage?
    @State var picked: PhotosPickerItem?
    @State var camera = false
    @State var query = ""
    @State var results: [AlbumHit] = []
    @State var status = ""
    @State var busy = false
    @FocusState var typing: Bool
    /// Süren arama; yenisi başlayınca ya da ekran kapanınca durdurulur.
    @State var work: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Biçim", selection: $format) {
                        ForEach(MediaFormat.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("Elindeki baskının biçimi. Aynı albümün doğru baskısını seçmek için kullanılır.")
                }

                Section {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 200)
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { camera = true } label: { Label("Fotoğraf çek", systemImage: "camera") }
                    }
                    PhotosPicker(selection: $picked, matching: .images) {
                        Label("Galeriden seç", systemImage: "photo")
                    }
                } footer: {
                    Text(CoverAI.hasKey
                         ? "Ön kapağı ekranı dolduracak şekilde çek. Barkod varsa arka kapak en kesin sonucu verir."
                         : "Barkodu çek ya da adını yaz. Kapaktan tanıma için Ayarlar'a Gemini anahtarını gir.")
                }

                Section("Ya da adını yaz") {
                    HStack {
                        TextField("Ör. Pink Floyd Animals", text: $query)
                            .focused($typing)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .onSubmit { start { await searchByName(query) } }
                        Button("Ara") {
                            typing = false
                            start { await searchByName(query) }
                        }
                        .buttonStyle(.borderless)
                        .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                if busy || !status.isEmpty {
                    Section {
                        HStack(spacing: 10) {
                            if busy { ProgressView() }
                            Text(status).foregroundStyle(.secondary)
                            Spacer()
                            if busy { Button("Durdur") { stop() }.buttonStyle(.borderless) }
                        }
                    }
                }

                if !results.isEmpty {
                    Section("Hangisi?") {
                        ForEach(results) { hit in
                            Button { start { await addAlbum(hit.id, catalogNumber: nil) } } label: { row(hit) }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Albüm ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { stop(); dismiss() } }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { image in start { await recognize(image) } }
                    .ignoresSafeArea()
            }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                picked = nil
                start {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        await recognize(image)
                    } else {
                        status = "Fotoğraf açılamadı."
                    }
                }
            }
            .onDisappear { stop() }
        }
    }

    private func row(_ hit: AlbumHit) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: hit.coverURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Theme.button
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            VStack(alignment: .leading, spacing: 2) {
                Text(hit.title).foregroundStyle(.primary).lineLimit(2)
                Text(hit.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Text([hit.year, hit.kind].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: İş akışı

    /// Önceki aramayı durdurup yenisini başlatır.
    private func start(_ job: @escaping @MainActor () async -> Void) {
        work?.cancel()
        work = Task { @MainActor in await job() }
    }

    private func stop() {
        work?.cancel()
        work = nil
        busy = false
        status = ""
    }

    private func show(_ error: Error) {
        guard !Task.isCancelled else { return }
        busy = false
        status = error.localizedDescription
    }

    @MainActor
    private func recognize(_ image: UIImage) async {
        photo = image
        results = []
        busy = true
        status = "Albüm tanınıyor…"
        // Barkod/yazı okuma telefonda, kapak tanıma Gemini'de; ikisi aynı anda çalışır.
        async let readingTask = Recognizer.read(image)
        async let guessTask: Result<CoverAI.Guess, Error>? = CoverAI.hasKey ? (await Result(asyncCatching: { try await CoverAI.identify(image) })) : nil

        // 1) Barkod: en kesin yol.
        let reading = await readingTask
        guard !Task.isCancelled else { return }
        if let code = reading.barcode {
            status = "Barkod bulundu, albüm aranıyor…"
            do {
                let hits = try await MusicBrainz.search(barcode: code)
                guard !Task.isCancelled else { return }
                if let best = hits.first {
                    if let guessFormat = hits.first?.format, !guessFormat.isEmpty {
                        format = MediaFormat(text: guessFormat)
                    }
                    await addRelease(best.id)
                    return
                }
            } catch {
                if Task.isCancelled { return }
            }
        }

        // 2) Kapak tanıma.
        var note = ""
        let outcome = await guessTask
        switch outcome {
        case .success(let guess)?:
            if let title = guess.title, !title.isEmpty {
                let artist = guess.artist ?? ""
                status = "\(artist) – \(title) bulundu, ekleniyor…"
                if let f = guess.format, !f.isEmpty { format = MediaFormat(text: f) }
                do {
                    let albums = try await MusicBrainz.searchAlbums(artist: artist, title: title)
                    guard !Task.isCancelled else { return }
                    if let top = albums.first, top.score >= 80 {
                        await addAlbum(top.id, catalogNumber: guess.catalogNumber)
                        return
                    }
                    query = [artist, title].filter { !$0.isEmpty }.joined(separator: " ")
                    results = Array(albums.prefix(12))
                    busy = false
                    status = albums.isEmpty ? "\(artist) – \(title) veritabanında bulunamadı. Adını değiştirip ara." : "Listeden seç."
                    return
                } catch {
                    show(error); return
                }
            }
            note = "Kapak tanınamadı."
        case .failure(let error)?:
            note = error.localizedDescription
        case nil:
            note = CoverAI.AIError.noKey.localizedDescription
        }
        guard !Task.isCancelled else { return }

        // 3) Kapakta okunan yazı: yalnızca öneri, seçmeden eklenmez.
        if !reading.text.isEmpty {
            query = reading.text
            await searchByName(reading.text)
            if !Task.isCancelled { status = note + (results.isEmpty ? " Adını yazıp ara." : " Listeden seç ya da adını yaz.") }
        } else {
            busy = false
            status = note + " Adını yazıp ara."
        }
    }

    /// Yazılan adla albüm arar; sonuçlar listelenir, kullanıcı seçer.
    @MainActor
    private func searchByName(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        busy = true
        results = []
        status = "Aranıyor…"
        do {
            let albums = try await MusicBrainz.searchAlbums(text: text)
            guard !Task.isCancelled else { return }
            results = Array(albums.prefix(15))
            busy = false
            status = albums.isEmpty ? "Sonuç yok. Yazımı kontrol edip tekrar dene." : ""
        } catch {
            show(error)
        }
    }

    /// Albümün seçilen biçimdeki baskısını bulup ekler.
    @MainActor
    private func addAlbum(_ groupID: String, catalogNumber: String?) async {
        busy = true
        status = "Baskı seçiliyor…"
        do {
            let releaseID = try await MusicBrainz.pickRelease(group: groupID, format: format, catalogNumber: catalogNumber)
            guard !Task.isCancelled else { return }
            await addRelease(releaseID)
        } catch {
            show(error)
        }
    }

    @MainActor
    private func addRelease(_ releaseID: String) async {
        busy = true
        status = "Bilgiler ve kapak indiriliyor…"
        do {
            let found = try await MusicBrainz.album(releaseID: releaseID)
            // Kullanıcı bu sırada vazgeçtiyse rafa ekleme.
            guard !Task.isCancelled else { return }
            let cover = found.cover ?? photo?.squareCropped()
            library.add(found.album, cover: cover)
            let id = found.album.id
            dismiss()
            library.path = [id]
        } catch {
            show(error)
        }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
