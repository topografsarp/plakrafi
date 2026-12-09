import SwiftUI

/// Yan çevrilince açılan raf: sırtlar öne bakar, kapaklar ortaya doğru derinleşir.
struct LandscapeView: View {
    @EnvironmentObject var library: Library
    let size: CGSize

    @AppStorage("sort") var sort = SortKey.added
    @AppStorage("marker") var marker = ShelfMarker.date
    @AppStorage("wood") var wood = false
    @AppStorage("dice") var dice = true

    @State var pos: Double = 0
    @State var dragStart: Double?
    @State var anim: Task<Void, Never>?
    /// Sıralı liste ve her albümün ayraç yazısı; kaydırırken yeniden hesaplanmaz.
    @State var list: [Album] = []
    @State var keys: [String] = []
    /// Açılırken öne doğru gelen kapak.
    @State var opening: Album?
    @State var openProgress: CGFloat = 0

    private func rebuild() {
        list = sort.sorted(library.albums)
        keys = list.map { marker.key($0) }
        // Albüm silinince konum listenin dışında kalmasın.
        pos = min(max(pos, 0), Double(max(list.count - 1, 0)))
    }

    // Ölçüler
    private var h: CGFloat { min(size.height * 0.74, 420) }
    private var w: CGFloat { max(26, h * 0.1) }
    private var gap: CGFloat { h * 0.36 }
    private var top: CGFloat { (size.height - h) / 2 + 24 }
    /// Göz uzaklığı: kapakların ne kadar daraldığını belirler.
    private var eye: CGFloat { h * 2.6 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            shelf
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .gesture(drag(list))
            // Düğmeler kaydırma alanının üstünde, dokunuşları kendileri alır.
            buttons(list)
            if let album = opening { flyingCover(album) }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            opening = nil
            openProgress = 0
            rebuild()
            pos = Double(list.firstIndex { $0.id == library.selectedID } ?? 0)
        }
        .onChange(of: library.albums) { _, _ in rebuild() }
        .onChange(of: sort) { _, _ in
            let id = library.selectedID
            rebuild()
            pos = Double(list.firstIndex { $0.id == id } ?? 0)
        }
        .onChange(of: marker) { _, _ in rebuild() }
    }

    private var shelf: some View {
        ZStack(alignment: .topLeading) {
            Theme.background
            if list.isEmpty {
                Text("Raf boş. Telefonu dik çevirip albüm ekle.")
                    .foregroundStyle(.secondary)
                    .frame(width: size.width, height: size.height)
            } else {
                if wood {
                    Rectangle().fill(Theme.wood)
                        .frame(width: size.width, height: 12)
                        .offset(y: top + h)
                }
                ForEach(visibleRange(list.count), id: \.self) { n in
                    record(list[n], d: Double(n) - pos)
                        .zIndex(1000 - abs(Double(n) - pos))
                }
                markers(list).zIndex(2000)
            }
        }
    }

    private func visibleRange(_ count: Int) -> [Int] {
        let half = Double(size.width / 2 / gap) + 2
        let lo = max(0, Int((pos - half).rounded(.down)))
        let hi = min(count - 1, Int((pos + half).rounded(.up)))
        return lo <= hi ? Array(lo...hi) : []
    }

    // MARK: Bir albüm: kapak yüzü + sırt

    private func record(_ album: Album, d: Double) -> some View {
        let cx = size.width / 2
        let x = cx + CGFloat(d) * gap
        return ZStack(alignment: .topLeading) {
            if abs(d) > 0.03 { face(album, x: x, cx: cx, d: d) }
            spine(album)
                .position(x: x, y: top + h / 2)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func face(_ album: Album, x: CGFloat, cx: CGFloat, d: Double) -> some View {
        let k = eye / (eye + h)              // arka kenarın ölçeği
        let cy = size.height / 2
        let nearX = d < 0 ? x + w / 2 : x - w / 2
        let farX = cx + (nearX - cx) * k
        let farTop = cy + (top - cy) * k
        let farBottom = cy + (top + h - cy) * k
        let corners: [CGPoint] = d < 0
            ? [CGPoint(x: nearX, y: top), CGPoint(x: farX, y: farTop),
               CGPoint(x: farX, y: farBottom), CGPoint(x: nearX, y: top + h)]
            : [CGPoint(x: farX, y: farTop), CGPoint(x: nearX, y: top),
               CGPoint(x: nearX, y: top + h), CGPoint(x: farX, y: farBottom)]
        return CoverView(album: album, size: h)
            .brightness(-0.08)
            .frame(width: h, height: h, alignment: .topLeading)
            .projectionEffect(quadProjection(width: h, height: h, to: corners))
            .allowsHitTesting(false)
    }

    private func spine(_ album: Album) -> some View {
        let fs = max(11, w * 0.6)
        let cat = album.catalogNumber.count > 14 ? "…" + album.catalogNumber.suffix(12) : album.catalogNumber
        return HStack(spacing: 6) {
            (Text(album.artist).bold() + Text("  •  " + album.title))
                .font(.system(size: fs))
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(cat)
                .font(.system(size: fs * 0.82, design: .monospaced))
                .opacity(0.75)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(width: h, height: w)
        .background(album.spineColor)
        .rotationEffect(.degrees(90))
        .frame(width: w, height: h)
        .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.15)).frame(width: 1) }
    }

    @ViewBuilder
    private func markers(_ list: [Album]) -> some View {
        if marker != .none {
            let range = visibleRange(list.count)
            ForEach(range, id: \.self) { n in
                let key = n < keys.count ? keys[n] : ""
                if !key.isEmpty, n == 0 || keys[n - 1] != key {
                    let x = size.width / 2 + CGFloat(Double(n) - pos) * gap
                    if abs(x - size.width / 2) < size.width / 2 - 110 {
                        Text(key)
                            .font(.system(size: 17, weight: .bold, design: .monospaced))
                            .fixedSize()
                            .position(x: x + 30, y: top - 24)
                    }
                }
            }
        }
    }

    // MARK: Düğmeler

    private func buttons(_ list: [Album]) -> some View {
        HStack {
            Button {
                shuffle(list)
            } label: {
                Image(systemName: "dice").font(.system(size: 22))
                    .frame(width: 52, height: 52)
                    .background(Theme.button, in: Circle())
            }
            .accessibilityLabel("Rastgele albüm")
            .opacity(dice && list.count > 1 ? 1 : 0)
            .disabled(!(dice && list.count > 1))

            Spacer()

            Menu {
                Picker("Sıralama", selection: $sort) {
                    ForEach(SortKey.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Ayraç", selection: $marker) {
                    ForEach(ShelfMarker.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Ahşap raf tahtası", isOn: $wood)
                Toggle("Zar düğmesi", isOn: $dice)
            } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 20))
                    .frame(width: 52, height: 52)
                    .background(Theme.button, in: Circle())
            }
            .accessibilityLabel("Raf ayarları")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 36)
        .padding(.top, 14)
        .frame(width: size.width)
    }

    // MARK: Hareket

    private func drag(_ list: [Album]) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil { anim?.cancel(); dragStart = pos }
                let p = (dragStart ?? pos) - Double(value.translation.width / gap)
                pos = min(max(p, -0.4), Double(list.count) - 0.6)
            }
            .onEnded { value in
                let start = dragStart ?? pos
                dragStart = nil
                guard !list.isEmpty else { return }
                if abs(value.translation.width) < 6 && abs(value.translation.height) < 6 {
                    // Dokunma: ortadakini aç, başkasıysa ona git.
                    let n = Int((start + Double((value.location.x - size.width / 2) / gap)).rounded())
                    guard n >= 0, n < list.count, value.location.y > top - 30 else { return }
                    if n == Int(start.rounded()) { open(list[n]) } else { move(to: Double(n), list) }
                    return
                }
                let fling = Double(value.predictedEndTranslation.width / gap)
                move(to: (start - fling).rounded(), list)
            }
    }

    private func move(to target: Double, _ list: [Album], then: (() -> Void)? = nil) {
        let t = min(max(target, 0), Double(list.count - 1))
        anim?.cancel()
        anim = Task { @MainActor in
            while !Task.isCancelled {
                let d = t - pos
                if abs(d) < 0.003 { pos = t; break }
                pos += d * 0.18
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
            if Task.isCancelled { return }
            let i = Int(t)
            if i < list.count { library.selectedID = list[i].id }
            then?()
        }
    }

    private func shuffle(_ list: [Album]) {
        guard list.count > 1 else { return }
        var n = Int.random(in: 0..<list.count)
        while n == Int(pos.rounded()) { n = Int.random(in: 0..<list.count) }
        let album = list[n]
        move(to: Double(n), list) {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                open(album)
            }
        }
    }

    /// Kapak raftan dönerek ekranın ortasına doğru büyür.
    private func flyingCover(_ album: Album) -> some View {
        let side = min(size.height * 0.82, size.width * 0.5)
        return ZStack {
            Color.black.opacity(0.75 * openProgress)
            CoverView(album: album, size: side)
                .shadow(color: .black.opacity(0.6), radius: 30, y: 20)
                .rotation3DEffect(.degrees(Double(1 - openProgress) * 82), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .scaleEffect(0.3 + 0.7 * openProgress)
                .offset(y: (top + h / 2 - size.height / 2) * (1 - openProgress))
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    private func open(_ album: Album) {
        guard opening == nil else { return }
        opening = album
        openProgress = 0
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { openProgress = 1 }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            library.selectedID = album.id
            library.path.append(album.id)
            try? await Task.sleep(nanoseconds: 700_000_000)
            opening = nil
            openProgress = 0
        }
    }

}
