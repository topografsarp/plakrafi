import SwiftUI

enum Theme {
    static let background = Color(red: 0.06, green: 0.06, blue: 0.065)
    static let panel = Color(red: 0.13, green: 0.13, blue: 0.14)
    static let accent = Color(red: 0.85, green: 0.63, blue: 0.36)
    static let wood = LinearGradient(colors: [Color(red: 0.66, green: 0.45, blue: 0.29),
                                              Color(red: 0.29, green: 0.18, blue: 0.11)],
                                     startPoint: .top, endPoint: .bottom)
}

enum SortKey: String, CaseIterable, Identifiable {
    case artist = "Sanatçı", title = "Albüm", year = "Yıl", genre = "Tür"
    var id: String { rawValue }

    func sorted(_ albums: [Album]) -> [Album] {
        albums.sorted { a, b in
            switch self {
            case .artist: return a.artist.localizedCompare(b.artist) == .orderedAscending
            case .title: return a.title.localizedCompare(b.title) == .orderedAscending
            case .year: return a.year < b.year
            case .genre: return a.genre.localizedCompare(b.genre) == .orderedAscending
            }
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
            if let image = library.photo(for: album) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                album.spineColor.overlay(
                    Text(album.title)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .padding(8))
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .contentShape(Rectangle())
    }
}

/// Raftan rastgele, o an seçili olandan farklı bir albüm.
func shuffled(_ albums: [Album], excluding id: UUID?) -> UUID? {
    (albums.filter { $0.id != id }.randomElement() ?? albums.first)?.id
}
