import SwiftUI

enum ShelfMode: String, CaseIterable, Identifiable {
    case shelf = "Raf", crate = "Kasa"
    var id: String { rawValue }
}

enum ShelfBackground: String, CaseIterable, Identifiable {
    case black = "Siyah", wood = "Ahşap", cover = "Kapak rengi"
    var id: String { rawValue }
}

struct LandscapeView: View {
    @EnvironmentObject var library: Library
    let size: CGSize
    @Binding var settings: Bool

    @AppStorage("sort") var sort = SortKey.artist
    @AppStorage("shelfMode") var mode = ShelfMode.shelf
    @AppStorage("shelfBackground") var background = ShelfBackground.black
    @AppStorage("showShuffle") var showShuffle = true

    private var albums: [Album] { sort.sorted(library.albums) }

    private var index: Int {
        albums.firstIndex { $0.id == library.selectedID } ?? 0
    }

    private var itemHeight: CGFloat { max(150, min(size.height - 140, 260)) }

    var body: some View {
        VStack(spacing: 6) {
            topBar
            Spacer(minLength: 0)
            if albums.isEmpty {
                Text("Raf boş. Telefonu dik çevirip albüm ekle.").foregroundStyle(.secondary)
            } else if mode == .shelf {
                shelf
            } else {
                crate
            }
            Spacer(minLength: 0)
            if !albums.isEmpty { caption(albums[index]) }
        }
        .padding(.vertical, 6)
        .background(backdrop.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var backdrop: some View {
        let tint = background == .cover && !albums.isEmpty ? albums[index].spineColor : Theme.background
        return LinearGradient(colors: [tint, Theme.background], startPoint: .top, endPoint: .bottom)
    }

    private var topBar: some View {
        HStack {
            Group {
                if showShuffle {
                    Button("Karıştır") {
                        withAnimation { library.selectedID = shuffled(albums, excluding: albums.isEmpty ? nil : albums[index].id) }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(width: 110, alignment: .leading)
            Spacer()
            Picker("Görünüm", selection: $mode) {
                ForEach(ShelfMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 200)
            Spacer()
            Button("Ayarlar") { settings = true }
                .buttonStyle(.bordered)
                .frame(width: 110, alignment: .trailing)
        }
        .padding(.horizontal, 16)
    }

    private func caption(_ album: Album) -> some View {
        ZStack {
            VStack(spacing: 2) {
                Text(album.title).font(.headline).lineLimit(1)
                Text(album.artist).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 120)
            HStack {
                Spacer()
                NavigationLink("Albümü aç", value: album).font(.headline)
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: Raf — seçili albüm yerinde açılıp kapağını gösterir.

    private var shelf: some View {
        let selectedID = albums[index].id
        return VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 4) {
                        ForEach(albums) { album in
                            shelfItem(album, open: album.id == selectedID)
                                .id(album.id)
                        }
                    }
                    .padding(.horizontal, size.width / 3)
                }
                .frame(height: itemHeight)
                .onAppear { proxy.scrollTo(selectedID, anchor: .center) }
                .onChange(of: library.selectedID) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
            }
            if background == .wood {
                Theme.wood.frame(height: 10)
            }
        }
    }

    @ViewBuilder
    private func shelfItem(_ album: Album, open: Bool) -> some View {
        if open {
            NavigationLink(value: album) { CoverView(album: album, size: itemHeight) }
                .buttonStyle(.plain)
        } else {
            Button {
                withAnimation { library.selectedID = album.id }
            } label: {
                Text("\(album.artist) • \(album.title)")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(width: itemHeight - 16, height: 32)
                    .rotationEffect(.degrees(90))
                    .frame(width: 32, height: itemHeight)
                    .background(album.spineColor)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Kasa — plakçıdaki gibi öne devirerek karıştırılır.

    private var crate: some View {
        let list = albums
        let current = index
        let side = itemHeight * 0.8
        let range = max(0, current - 1)...min(list.count - 1, current + 5)

        return HStack(spacing: 40) {
            Button("Öne al") { move(-1) }
                .buttonStyle(.bordered)
                .disabled(current == 0)

            ZStack(alignment: .bottom) {
                ForEach(Array(range), id: \.self) { n in
                    crateItem(list[n], depth: n - current, side: side)
                }
                RoundedRectangle(cornerRadius: 4)
                    .fill(Theme.wood)
                    .frame(width: side * 1.25, height: side * 0.28)
                    .zIndex(20)
            }
            .frame(width: side * 1.3, height: itemHeight, alignment: .bottom)
            .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                let t = value.translation
                let amount = abs(t.height) > abs(t.width) ? t.height : -t.width
                move(amount > 0 ? 1 : -1)
            })

            Button("Devir") { move(1) }
                .buttonStyle(.bordered)
                .disabled(current >= list.count - 1)
        }
    }

    private func crateItem(_ album: Album, depth: Int, side: CGFloat) -> some View {
        let flipped = depth < 0
        let back = CGFloat(max(depth, 0))
        return CoverView(album: album, size: side)
            .brightness(flipped ? -0.3 : -Double(back) * 0.09)
            .scaleEffect(1 - back * 0.035, anchor: .bottom)
            .rotation3DEffect(.degrees(flipped ? -76 : 0), axis: (x: 1, y: 0, z: 0), anchor: .bottom, perspective: 0.5)
            .offset(y: -side * 0.1 - back * 12)
            .zIndex(flipped ? 10 : -Double(depth))
            .onTapGesture { withAnimation { library.selectedID = album.id } }
    }

    private func move(_ step: Int) {
        let list = albums
        let next = min(max(index + step, 0), list.count - 1)
        withAnimation { library.selectedID = list[next].id }
    }
}
