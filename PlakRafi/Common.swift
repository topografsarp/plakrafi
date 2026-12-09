import SwiftUI
import QuartzCore

enum Theme {
    static let background = Color(red: 0.055, green: 0.055, blue: 0.06)
    static let card = Color(red: 0.09, green: 0.09, blue: 0.095)
    static let button = Color(red: 0.16, green: 0.16, blue: 0.17)
    static let accent = Color(red: 0.85, green: 0.63, blue: 0.36)
    static let wood = LinearGradient(colors: [Color(red: 0.61, green: 0.42, blue: 0.26),
                                              Color(red: 0.24, green: 0.15, blue: 0.09)],
                                     startPoint: .top, endPoint: .bottom)
}

enum SortKey: String, CaseIterable, Identifiable {
    case added = "Eklenme", artist = "Sanatçı", title = "Albüm", year = "Yıl"
    var id: String { rawValue }

    func sorted(_ albums: [Album]) -> [Album] {
        albums.sorted { a, b in
            switch self {
            case .added: return a.added > b.added
            case .artist: return a.artist.localizedCompare(b.artist) == .orderedAscending
            case .title: return a.title.localizedCompare(b.title) == .orderedAscending
            case .year: return a.year < b.year
            }
        }
    }
}

enum ShelfMarker: String, CaseIterable, Identifiable {
    case date = "Tarih", letter = "Harf", year = "Yıl", none = "Yok"
    var id: String { rawValue }

    private static let months = ["OCA", "ŞUB", "MAR", "NİS", "MAY", "HAZ", "TEM", "AĞU", "EYL", "EKİ", "KAS", "ARA"]

    func key(_ a: Album) -> String {
        switch self {
        case .date:
            let c = Calendar.current.dateComponents([.month, .year], from: a.added)
            return ShelfMarker.months[(c.month ?? 1) - 1] + " " + String(String(c.year ?? 0).suffix(2))
        case .letter:
            var name = a.artist
            for prefix in ["The ", "A "] where name.hasPrefix(prefix) { name.removeFirst(prefix.count) }
            return String(name.prefix(1)).uppercased()
        case .year:
            return a.year.count == 4 ? String(a.year.prefix(3)) + "0'lar" : "?"
        case .none:
            return ""
        }
    }
}

/// Kapak resmi; yoksa albümün rengi.
struct CoverView: View {
    @EnvironmentObject var library: Library
    let album: Album
    let size: CGFloat

    var body: some View {
        Group {
            if let image = library.photo(for: album, side: size) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [album.spineColor, Color(white: 0.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(alignment: .bottomLeading) {
                        Text(album.title).font(.headline).foregroundStyle(.white).padding(10)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .contentShape(Rectangle())
    }
}

/// Kapak ve arkasından çıkan plak ya da CD.
struct ArtView: View {
    let album: Album
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            if album.format != .cassette {
                disc
                    .frame(width: size * 0.94, height: size * 0.94)
                    .offset(x: size * 0.22)
            }
            CoverView(album: album, size: size)
                .shadow(color: .black.opacity(0.55), radius: 18, y: 14)
        }
        .frame(width: album.format == .cassette ? size : size * 1.18, height: size, alignment: .leading)
    }

    @ViewBuilder private var disc: some View {
        if album.format == .cd {
            ZStack {
                Circle().fill(AngularGradient(colors: [Color(white: 0.8), Color(white: 0.55), Color(white: 0.9), Color(white: 0.6), Color(white: 0.8)], center: .center))
                Circle().fill(Theme.background).frame(width: size * 0.12, height: size * 0.12)
            }
        } else {
            ZStack {
                Circle().fill(Color(white: 0.07))
                ForEach(1..<7) { ring in
                    Circle().stroke(Color(white: 0.13), lineWidth: 1).padding(CGFloat(ring) * size * 0.045)
                }
                Circle().fill(album.spineColor).frame(width: size * 0.3, height: size * 0.3)
            }
        }
    }
}

/// Dikdörtgeni verilen dört köşeye eşleyen perspektif dönüşümü.
/// Köşe sırası: sol üst, sağ üst, sağ alt, sol alt.
func quadProjection(width w: CGFloat, height h: CGFloat, to p: [CGPoint]) -> ProjectionTransform {
    let x0 = p[0].x, y0 = p[0].y, x1 = p[1].x, y1 = p[1].y
    let x2 = p[2].x, y2 = p[2].y, x3 = p[3].x, y3 = p[3].y
    let dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3
    let dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3
    let den = dx1 * dy2 - dx2 * dy1
    let g = den == 0 ? 0 : (dx3 * dy2 - dx2 * dy3) / den
    let k = den == 0 ? 0 : (dx1 * dy3 - dx3 * dy1) / den
    let a = x1 - x0 + g * x1, b = x3 - x0 + k * x3
    let d = y1 - y0 + g * y1, e = y3 - y0 + k * y3

    var t = CATransform3DIdentity
    t.m11 = a / w; t.m12 = d / w; t.m14 = g / w
    t.m21 = b / h; t.m22 = e / h; t.m24 = k / h
    t.m41 = x0;    t.m42 = y0;    t.m44 = 1
    return ProjectionTransform(t)
}
