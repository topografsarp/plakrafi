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
                    Text("Arka kapaktaki barkodu çekersen albüm en doğru şekilde bulunur. Barkod yoksa ön kapağı çek.")
                }

                Section("Ya da adını yaz") {
                    HStack {
                        TextField("Sanatçı ve albüm adı", text: $query)
                            .focused($typing)
                            .submitLabel(.search)
                            .autocorrectionDisabled()
                            .onSubmit { Task { await find(text: query, auto: false) } }
                        Button("Ara") {
                            typing = false
                            Task { await find(text: query, auto: false) }
                        }
                        .buttonStyle(.borderless)
                        .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { typing = true }
                }

                if busy || !status.isEmpty {
                    Section {
                        HStack(spacing: 10) {
                            if busy { ProgressView() }
                            Text(status).foregroundStyle(.secondary)
                        }
                    }
                }

                if !results.isEmpty {
                    Section("Hangisi senin elindeki?") {
                        ForEach(results) { hit in
                            Button { Task { await add(hit.id) } } label: { row(hit) }
                        }
                    }
                }
            }
            .disabled(busy)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Albüm ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
            }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { image in Task { await recognize(image) } }
                    .ignoresSafeArea()
            }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        await recognize(image)
                    } else {
                        status = "Fotoğraf açılamadı."
                    }
                    picked = nil
                }
            }
        }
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
        status = "Fotoğraf okunuyor…"
        let reading = await Recognizer.read(image)
        if let code = reading.barcode {
            status = "Barkod bulundu, albüm aranıyor…"
            if await find(barcode: code, auto: true) { return }
        }
        if reading.text.isEmpty {
            busy = false
            status = "Fotoğrafta yazı ya da barkod okunamadı. Adını yazıp ara."
            return
        }
        query = reading.text
        await find(text: reading.text, auto: true)
    }

    /// En iyi sonuç çok güçlüyse doğrudan ekler; değilse listeyi gösterir.
    @discardableResult
    @MainActor
    private func find(barcode: String? = nil, text: String? = nil, auto: Bool) async -> Bool {
        busy = true
        status = "Aranıyor…"
        do {
            let hits = try await MusicBrainz.search(barcode: barcode, text: text)
            if let best = hits.first, auto, barcode != nil || best.score >= 95 {
                await add(best.id)
                return true
            }
            results = hits
            busy = false
            status = hits.isEmpty ? "Sonuç yok. Adını yazıp tekrar dene." : ""
            return !hits.isEmpty
        } catch {
            busy = false
            status = error.localizedDescription
            return false
        }
    }

    @MainActor
    private func add(_ releaseID: String) async {
        busy = true
        status = "Bilgiler ve kapak indiriliyor…"
        do {
            let found = try await MusicBrainz.album(releaseID: releaseID)
            let cover = found.cover ?? photo?.squareCropped()
            library.add(found.album, cover: cover)
            let id = found.album.id
            dismiss()
            library.path = [id]
        } catch {
            busy = false
            status = error.localizedDescription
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
