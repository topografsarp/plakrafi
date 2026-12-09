import SwiftUI

struct HomeView: View {
    @EnvironmentObject var library: Library
    let width: CGFloat
    @Binding var adding: Bool
    @Binding var settings: Bool

    @AppStorage("sort") var sort = SortKey.added
    @State var filter: MediaFormat?

    private func makeList() -> [Album] {
        let query = library.searchText
        let matching = library.albums.filter { album in
            guard filter == nil || album.format == filter else { return false }
            if query.isEmpty { return true }
            let text = ([album.artist, album.title] + album.tracks.map(\.title)).joined(separator: " ")
            return text.localizedCaseInsensitiveContains(query)
        }
        return sort.sorted(matching)
    }

    private var coverSize: CGFloat { max(160, min(width * 0.64, 280)) }

    var body: some View {
        let visible = makeList()
        let selected = visible.first { $0.id == library.selectedID } ?? visible.first
        return ScrollView {
            VStack(spacing: 18) {
                chips
                if let album = selected {
                    NavigationLink(value: album.id) {
                        ArtView(album: album, size: coverSize)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)

                    VStack(spacing: 4) {
                        Text(album.title).font(.title.bold()).multilineTextAlignment(.center)
                        Text([album.artist, album.year, album.format.rawValue].filter { !$0.isEmpty }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 22)

                    strip(visible, selectedID: album.id)
                    Text("Telefonu yan çevir, raf açılsın.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(library.albums.isEmpty ? "Raf boş. İlk albümünü ekle." : "Bu aramada albüm yok.")
                        .foregroundStyle(.secondary)
                        .padding(.top, 80)
                }
            }
            .padding(.vertical, 12)
        }
        .background(
            LinearGradient(colors: [(selected?.spineColor ?? .clear).opacity(0.6), Theme.background],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            Button { adding = true } label: {
                Text("Albüm ekle")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 8)
        }
        .navigationTitle("Plak Rafı")
        .searchable(text: $library.searchText, prompt: "Sanatçı, albüm ya da parça ara")
        .toolbar {
            Button { settings = true } label: { Image(systemName: "gearshape") }
                .accessibilityLabel("Ayarlar")
        }
    }

    private var chips: some View {
        HStack(spacing: 8) {
            chip("Tümü", nil)
            ForEach(MediaFormat.allCases) { chip($0.rawValue, $0) }
            Spacer()
        }
        .padding(.horizontal, 22)
    }

    private func chip(_ name: String, _ value: MediaFormat?) -> some View {
        let on = filter == value
        return Button { filter = value } label: {
            Text(name)
                .font(.subheadline)
                .foregroundStyle(on ? Color.black : Color.white)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(on ? Theme.accent : Theme.button, in: Capsule())
        }
    }

    private func strip(_ visible: [Album], selectedID: UUID) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(visible) { album in
                    let on = album.id == selectedID
                    Button {
                        withAnimation { library.selectedID = album.id }
                    } label: {
                        CoverView(album: album, size: 56)
                            .opacity(on ? 1 : 0.55)
                            .offset(y: on ? -8 : 0)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(album.artist), \(album.title)")
                }
            }
            .padding(.horizontal, 22)
        }
        .frame(height: 76)
    }
}
