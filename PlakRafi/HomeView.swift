import SwiftUI

struct HomeView: View {
    @EnvironmentObject var library: Library
    let width: CGFloat
    @Binding var adding: Bool
    @Binding var settings: Bool

    @AppStorage("sort") var sort = SortKey.artist
    @State var filter: MediaFormat?
    @State var query = ""

    private var visible: [Album] {
        let matching = library.albums.filter { album in
            (filter == nil || album.format == filter) &&
            (query.isEmpty || ([album.artist, album.title] + album.tracks.map(\.title))
                .joined(separator: " ").localizedCaseInsensitiveContains(query))
        }
        return sort.sorted(matching)
    }

    private var selected: Album? {
        visible.first { $0.id == library.selectedID } ?? visible.first
    }

    private var coverSize: CGFloat { max(160, min(width * 0.68, 280)) }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                chips
                if let album = selected {
                    hero(album)
                    strip
                } else {
                    Text(library.albums.isEmpty ? "Raf boş. İlk albümünü ekle." : "Bu aramada albüm yok.")
                        .foregroundStyle(.secondary)
                        .padding(.top, 80)
                }
            }
            .padding(.vertical, 12)
        }
        .background(
            LinearGradient(colors: [(selected?.spineColor ?? .clear).opacity(0.55), Theme.background],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            Button { adding = true } label: {
                Text("Albüm ekle")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 8)
        }
        .navigationTitle("Plak Rafı")
        .searchable(text: $query, prompt: "Sanatçı, albüm ya da parça ara")
        .toolbar {
            Menu {
                Picker("Sıralama", selection: $sort) {
                    ForEach(SortKey.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .accessibilityLabel("Sıralama")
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
                .background(on ? Theme.accent : Theme.panel, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func hero(_ album: Album) -> some View {
        VStack(spacing: 14) {
            NavigationLink(value: album) {
                ZStack {
                    if album.format == .vinyl {
                        record(album).offset(x: coverSize * 0.28)
                    }
                    CoverView(album: album, size: coverSize)
                        .shadow(color: .black.opacity(0.6), radius: 20, y: 16)
                }
                .offset(x: album.format == .vinyl ? -coverSize * 0.14 : 0)
            }
            .buttonStyle(.plain)

            VStack(spacing: 4) {
                Text(album.title).font(.title.bold()).multilineTextAlignment(.center)
                Text("\(album.artist) · \(album.format.rawValue)").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 22)
        }
    }

    private func record(_ album: Album) -> some View {
        ZStack {
            Circle().fill(Color(white: 0.08))
            ForEach(1..<6) { ring in
                Circle().stroke(Color(white: 0.17), lineWidth: 1).padding(CGFloat(ring) * 12)
            }
            Circle().fill(album.spineColor).frame(width: coverSize * 0.32, height: coverSize * 0.32)
        }
        .frame(width: coverSize * 0.92, height: coverSize * 0.92)
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(visible) { album in
                    let on = album.id == selected?.id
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
