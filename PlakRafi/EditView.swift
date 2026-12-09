import SwiftUI

/// Bütün bilgiler elle düzeltilebilir.
struct EditView: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) var dismiss
    @State var album: Album
    @State var tracksText = ""
    @State var creditsText = ""
    @State var stylesText = ""

    init(album: Album) {
        _album = State(initialValue: album)
        _tracksText = State(initialValue: album.tracks
            .map { [$0.position, $0.title, $0.duration].filter { !$0.isEmpty }.joined(separator: " ") }
            .joined(separator: "\n"))
        _creditsText = State(initialValue: album.credits.map { "\($0.name) — \($0.role)" }.joined(separator: "\n"))
        _stylesText = State(initialValue: album.styles.joined(separator: ", "))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Albüm") {
                    field("Sanatçı", $album.artist)
                    field("Albüm", $album.title)
                    field("İlk çıkış yılı", $album.year)
                    field("Tür", $album.genre)
                    field("Alt türler (virgülle)", $stylesText)
                }
                Section("Baskı") {
                    Picker("Biçim", selection: $album.format) {
                        ForEach(MediaFormat.allCases) { Text($0.rawValue).tag($0) }
                    }
                    field("Biçim ayrıntısı", $album.formatDetail)
                    field("Plak şirketi", $album.label)
                    field("Katalog no", $album.catalogNumber)
                    field("Bu baskının yılı", $album.released)
                    field("Ülke", $album.country)
                    field("Barkod", $album.barcode)
                    field("Baskı notu", $album.pressNotes)
                }
                Section {
                    TextEditor(text: $tracksText).frame(minHeight: 160).font(.body.monospaced())
                } header: { Text("Parçalar") } footer: { Text("Her satıra bir parça: A1 Parça adı 3:12") }
                Section {
                    TextEditor(text: $creditsText).frame(minHeight: 120)
                } header: { Text("Künye") } footer: { Text("Her satıra: Ad — Görev") }
                Section("Notlar") {
                    field("Kondisyon", $album.condition)
                    TextEditor(text: $album.notes).frame(minHeight: 80)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.disabled(album.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func field(_ name: String, _ value: Binding<String>) -> some View {
        TextField(name, text: value, axis: .vertical)
    }

    private func save() {
        var a = album
        a.styles = stylesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        a.tracks = tracksText.split(separator: "\n").compactMap { EditView.parseTrack(String($0)) }
        a.credits = creditsText.split(separator: "\n").compactMap { line in
            let parts = line.components(separatedBy: " — ")
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            return Credit(name: name, role: parts.dropFirst().joined(separator: " — ").trimmingCharacters(in: .whitespaces))
        }
        a.autoFilled = false
        library.update(a)
        dismiss()
    }

    static func parseTrack(_ line: String) -> Track? {
        var words = line.trimmingCharacters(in: .whitespaces).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return nil }
        var position = "", duration = ""
        if words.count > 1, words[0].count <= 3, words[0].range(of: #"^[A-Za-z]?\d{1,2}\.?$"#, options: .regularExpression) != nil {
            position = words.removeFirst().replacingOccurrences(of: ".", with: "")
        }
        if words.count > 1, let last = words.last, last.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil {
            duration = words.removeLast()
        }
        return Track(position: position, title: words.joined(separator: " "), duration: duration)
    }
}
