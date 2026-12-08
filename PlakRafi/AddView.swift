import SwiftUI
import PhotosUI

struct AddView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss

    @State private var photo: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var camera = false
    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var status = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 180)
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { camera = true } label: { Label("Fotoğraf çek", systemImage: "camera") }
                    }
                    PhotosPicker(selection: $picked, matching: .images) {
                        Label("Galeriden seç", systemImage: "photo")
                    }
                } footer: {
                    Text("En iyi sonuç için arka kapaktaki barkodu çek. Barkod yoksa ön kapağı çek.")
                }

                Section("Discogs'ta ara") {
                    TextField("Sanatçı, albüm ya da katalog no", text: $query)
                        .submitLabel(.search)
                        .onSubmit { Task { await search(text: query) } }
                    if busy { ProgressView() }
                    if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
                }

                if !results.isEmpty {
                    Section("Elindeki baskıyı seç") {
                        ForEach(results) { result in
                            Button { Task { await choose(result) } } label: { row(result) }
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
                CameraPicker { image in
                    Task { await recognize(image) }
                }
                .ignoresSafeArea()
            }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        await recognize(image)
                    } else {
                        status = "Fotoğraf açılamadı."
                    }
                }
            }
        }
    }

    private func row(_ r: SearchResult) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: r.thumb ?? "")) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.3) }
                .frame(width: 56, height: 56)
                .clipped()
            VStack(alignment: .leading) {
                Text(r.title).foregroundStyle(.primary)
                Text([r.year, r.country, r.format?.first, r.catno].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @MainActor
    private func recognize(_ image: UIImage) async {
        photo = image
        results = []
        busy = true
        status = "Fotoğraf okunuyor…"
        let reading = await Recognizer.read(image)
        query = reading.text
        if let code = reading.barcode {
            await search(barcode: code)
            if !results.isEmpty { return }
        }
        if reading.text.isEmpty {
            busy = false
            status = "Yazı ya da barkod okunamadı. Adını yazıp ara."
        } else {
            await search(text: reading.text)
        }
    }

    @MainActor
    private func search(barcode: String? = nil, text: String? = nil) async {
        busy = true
        status = "Aranıyor…"
        do {
            results = try await Discogs.search(barcode: barcode, text: text)
            status = results.isEmpty ? "Sonuç yok. Aramayı düzeltip tekrar dene." : ""
        } catch {
            status = error.localizedDescription
        }
        busy = false
    }

    @MainActor
    private func choose(_ result: SearchResult) async {
        busy = true
        status = "Albüm bilgisi alınıyor…"
        do {
            let found = try await Discogs.album(releaseID: result.id)
            library.add(found.album, photo: found.cover ?? photo)
            dismiss()
        } catch {
            status = error.localizedDescription
        }
        busy = false
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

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
