import SwiftUI
import PhotosUI

/// Fotoğraftan albümü bulur ve kendiliğinden rafa ekler.
struct AddView: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss

    @State var photo: UIImage?
    @State var picked: PhotosPickerItem?
    @State var camera = false
    @State var query = ""
    @State var results: [ReleaseHit] = []
    @State var status = ""
    @State var busy = false
    @FocusState var typing: Bool
    /// Süren arama; yenisi başlayınca ya da ekran kapanınca durdurulur.
    @State var work: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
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
                        TextField("Sanatçı ve albüm adı", text: $query)
                            .focused($typing)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .onSubmit { start { await find(text: query, auto: false) } }
                        Button("Ara") {
                            typing = false
                            start { await find(text: query, auto: false) }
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
                    Section("Hangisi senin elindeki?") {
                        ForEach(results) { hit in
                            Button { start { await add(hit.id) } } label: { row(hit) }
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

    private func row(_ r: ReleaseHit) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(r.artist) – \(r.title)").foregroundStyle(.primary)
            Text([String(r.date.prefix(4)), r.country, r.format, r.label, r.catalogNumber].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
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
        let reading = await readingTask
        guard !Task.isCancelled else { return }
        if let code = reading.barcode {
            status = "Barkod bulundu, albüm aranıyor…"
            if await find(barcode: code, auto: true) || Task.isCancelled { return }
        }
        let outcome = await guessTask
        guard !Task.isCancelled else { return }
        var aiNote = ""
        var guess: CoverAI.Guess?
        switch outcome {
        case .success(let g)?: guess = g
        case .failure(let e)?: aiNote = e.localizedDescription
        case nil: aiNote = CoverAI.AIError.noKey.localizedDescription
        }
        if let guess, let title = guess.title, !title.isEmpty {
            status = "\(guess.artist ?? "") – \(title) aranıyor…"
            do {
                let hits = try await MusicBrainz.search(artist: guess.artist ?? "", title: title)
                guard !Task.isCancelled else { return }
                if let pick = MusicBrainz.best(hits, format: guess.format, catalogNumber: guess.catalogNumber) {
                    await add(pick.id)
                    return
                }
                query = [guess.artist ?? "", title].joined(separator: " ")
                results = hits
                if !hits.isEmpty { busy = false; status = ""; return }
            } catch {
                if Task.isCancelled { return }
            }
        }
        if guess != nil && aiNote.isEmpty { aiNote = "Kapak tanınamadı." }
        if reading.text.isEmpty {
            busy = false
            status = aiNote + " Adını yazıp ara."
            return
        }
        // Kapakta okunan yazıyla bulunanlar yalnızca öneri; seçmeden rafa eklenmez.
        query = reading.text
        await find(text: reading.text, auto: false)
        if !Task.isCancelled && !aiNote.isEmpty { status = aiNote + (results.isEmpty ? " Adını yazıp ara." : " Aşağıdakilerden birini seç ya da adını yaz.") }
    }

    /// En iyi sonuç çok güçlüyse doğrudan ekler; değilse listeyi gösterir.
    @discardableResult
    @MainActor
    private func find(barcode: String? = nil, text: String? = nil, auto: Bool) async -> Bool {
        busy = true
        status = "Aranıyor…"
        do {
            let hits = try await MusicBrainz.search(barcode: barcode, text: text)
            guard !Task.isCancelled else { return false }
            if let best = hits.first, auto, barcode != nil {
                await add(best.id)
                return true
            }
            results = hits
            busy = false
            status = hits.isEmpty ? "Sonuç yok. Adını yazıp tekrar dene." : ""
            return !hits.isEmpty
        } catch {
            if !Task.isCancelled {
                busy = false
                status = error.localizedDescription
            }
            return false
        }
    }

    @MainActor
    private func add(_ releaseID: String) async {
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
            if !Task.isCancelled {
                busy = false
                status = error.localizedDescription
            }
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
