import SwiftUI
import UIKit

enum MediaFormat: String, Codable, CaseIterable, Identifiable {
    case vinyl = "Plak", cd = "CD", cassette = "Kaset"
    var id: String { rawValue }

    init(text: String) {
        let t = text.lowercased()
        if t.contains("cassette") { self = .cassette }
        else if t.contains("cd") { self = .cd }
        else { self = .vinyl }
    }
}

struct Track: Codable, Hashable {
    var position: String
    var title: String
    var duration: String
}

struct Credit: Codable, Hashable {
    var name: String
    var role: String
}

struct Album: Codable, Identifiable, Hashable {
    var id = UUID()
    var added = Date()
    var musicBrainzID = ""
    var artist = ""
    var title = ""
    /// Albümün ilk çıkış yılı.
    var year = ""
    /// Elindeki baskının yılı.
    var released = ""
    var country = ""
    var label = ""
    var catalogNumber = ""
    var barcode = ""
    var format: MediaFormat = .vinyl
    var formatDetail = ""
    var genre = ""
    var styles: [String] = []
    var pressNotes = ""
    var notes = ""
    var condition = ""
    var tracks: [Track] = []
    var credits: [Credit] = []
    var photoName: String?
    var colorHex: Int?
    var autoFilled = false

    init() {}

    /// Eksik alanlar varsayılan değeri alır; böylece güncellemeler eski arşivi bozmaz.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        id = get(.id, UUID()); added = get(.added, Date()); musicBrainzID = get(.musicBrainzID, "")
        artist = get(.artist, ""); title = get(.title, ""); year = get(.year, ""); released = get(.released, "")
        country = get(.country, ""); label = get(.label, ""); catalogNumber = get(.catalogNumber, "")
        barcode = get(.barcode, ""); format = get(.format, MediaFormat.vinyl); formatDetail = get(.formatDetail, "")
        genre = get(.genre, ""); styles = get(.styles, [String]()); pressNotes = get(.pressNotes, "")
        notes = get(.notes, ""); condition = get(.condition, ""); tracks = get(.tracks, [Track]())
        credits = get(.credits, [Credit]()); photoName = get(.photoName, String?.none)
        colorHex = get(.colorHex, Int?.none); autoFilled = get(.autoFilled, false)
    }

    var spineColor: Color {
        if let hex = colorHex {
            return Color(red: Double((hex >> 16) & 255) / 255,
                         green: Double((hex >> 8) & 255) / 255,
                         blue: Double(hex & 255) / 255)
        }
        let seed = (artist + title).unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return Color(hue: Double(seed) / 360, saturation: 0.35, brightness: 0.42)
    }

    var discogsSearch: URL? {
        var parts = URLComponents(string: "https://www.discogs.com/search/")
        let q = [artist, title, catalogNumber].filter { !$0.isEmpty }.joined(separator: " ")
        parts?.queryItems = [URLQueryItem(name: "type", value: "release"), URLQueryItem(name: "q", value: q)]
        return parts?.url
    }
}

/// Arşiv telefonda bir JSON dosyasında, kapaklar yanında saklanır.
@MainActor
final class Library: ObservableObject {
    @Published private(set) var albums: [Album] = []
    @Published var errorMessage: String?
    /// Dikey ve yatay ekranda aynı albüm seçili kalır.
    @Published var selectedID: UUID?
    /// Açık albüm sayfaları.
    @Published var path: [UUID] = []
    /// Ana ekrandaki arama.
    @Published var searchText = ""

    private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var file: URL { folder.appendingPathComponent("arsiv.json") }
    private var canWrite = true
    private let cache = NSCache<NSString, UIImage>()
    private var demoCovers: [UUID: UIImage] = [:]

    init(demo: Bool = false) {
        if demo {
            canWrite = false
            loadDemo()
            return
        }
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            albums = try JSONDecoder().decode([Album].self, from: Data(contentsOf: file))
        } catch {
            // Okunamayan arşivin üzerine yazma.
            canWrite = false
            errorMessage = "Arşiv dosyası okunamadı."
        }
    }

    func album(_ id: UUID) -> Album? { albums.first { $0.id == id } }

    func add(_ album: Album, cover: UIImage?) {
        var album = album
        if let cover { store(cover, in: &album) }
        albums.append(album)
        selectedID = album.id
        save()
    }

    func update(_ album: Album) {
        guard let i = albums.firstIndex(where: { $0.id == album.id }) else { return }
        albums[i] = album
        save()
    }

    func setCover(_ image: UIImage, for id: UUID) {
        guard var album = album(id) else { return }
        let old = album.photoName
        store(image, in: &album)
        if let old, old != album.photoName {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
        }
        update(album)
    }

    func delete(_ id: UUID) {
        if let name = album(id)?.photoName {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        albums.removeAll { $0.id == id }
        path.removeAll { $0 == id }
        save()
    }

    /// Kapak, istenen boyuta küçültülmüş ve önbellekte tutulmuş olarak.
    func photo(for album: Album, side: CGFloat = 600) -> UIImage? {
        if let demo = demoCovers[album.id] { return demo }
        guard let name = album.photoName else { return nil }
        let bucket = side <= 80 ? 160 : side <= 200 ? 400 : 800
        let key = "\(name)#\(bucket)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let full = UIImage(contentsOfFile: folder.appendingPathComponent(name).path) else { return nil }
        let image = full.preparingThumbnail(of: CGSize(width: bucket, height: bucket)) ?? full
        cache.setObject(image, forKey: key)
        return image
    }

    private func store(_ image: UIImage, in album: inout Album) {
        album.colorHex = image.shelfColor
        guard canWrite, let data = image.jpegData(compressionQuality: 0.85) else { return }
        let name = album.id.uuidString + "-" + String(Int(Date().timeIntervalSince1970)) + ".jpg"
        if (try? data.write(to: folder.appendingPathComponent(name))) != nil {
            album.photoName = name
        }
    }

    private func save() {
        guard canWrite else { return }
        do {
            try JSONEncoder().encode(albums).write(to: file, options: .atomic)
        } catch {
            errorMessage = "Kaydedilemedi: \(error.localizedDescription)"
        }
    }

    /// Ekran görüntüsü için örnek arşiv. Hiçbir şey kaydetmez.
    private func loadDemo() {
        let samples: [(String, String, String, String, MediaFormat, Int)] = [
            ("King Crimson", "Larks' Tongues In Aspic", "1973", "KCLPX2023", .vinyl, 0xB04A3A),
            ("The Pink Floyd", "Atom Heart Mother", "1970", "1A 062-04550", .vinyl, 0x5E8C5A),
            ("Pink Floyd", "Obscured By Clouds", "1972", "888751842411", .cd, 0x6C7480),
            ("Pink Floyd", "Animals", "1977", "0C 064-98 434", .vinyl, 0x8A6A3A),
            ("Camel", "Mirage", "1974", "SML 1107", .cassette, 0x3A5C92),
            ("Can", "Tago Mago", "1971", "UAS 29211", .vinyl, 0x7A4A8A),
            ("Selda", "Selda", "1976", "AP 101", .vinyl, 0xC08A2A)
        ]
        for (n, s) in samples.enumerated() {
            var a = Album()
            a.added = Date().addingTimeInterval(Double(-n) * 86_400 * 20)
            a.artist = s.0; a.title = s.1; a.year = s.2; a.released = s.2
            a.catalogNumber = s.3; a.format = s.4; a.colorHex = s.5
            a.label = "Harvest"; a.country = "UK"; a.genre = "Rock"; a.styles = ["Prog Rock"]
            a.formatDetail = "LP, Album"
            a.tracks = [Track(position: "A1", title: "Birinci parça", duration: "5:12"),
                        Track(position: "A2", title: "İkinci parça", duration: "7:40"),
                        Track(position: "B1", title: "Üçüncü parça", duration: "11:02")]
            a.credits = [Credit(name: "Örnek Müzisyen", role: "Gitar, Vokal"),
                         Credit(name: "Örnek Prodüktör", role: "Prodüktör")]
            a.autoFilled = true
            albums.append(a)
            demoCovers[a.id] = UIImage.demoCover(Color(hex: s.5))
        }
        selectedID = albums[1].id
    }
}

extension Color {
    init(hex: Int) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

extension UIImage {
    /// Sırt rengi: kapağın ortalama rengi, beyaz yazı okunsun diye koyulaştırılmış.
    var shelfColor: Int? {
        guard let cg = cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        let top = max(Double(pixel[0]), Double(pixel[1]), Double(pixel[2]), 1)
        let k = min(1, 140 / top)
        let r = Int(Double(pixel[0]) * k), g = Int(Double(pixel[1]) * k), b = Int(Double(pixel[2]) * k)
        return (r << 16) | (g << 8) | b
    }

    /// Kare ortadan kırpılmış, en fazla 1000 piksel.
    func squareCropped() -> UIImage {
        let side = min(size.width, size.height)
        let target = min(side, 1000)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: target, height: target))
        return renderer.image { _ in
            let scale = target / side
            let w = size.width * scale, h = size.height * scale
            draw(in: CGRect(x: (target - w) / 2, y: (target - h) / 2, width: w, height: h))
        }
    }

    static func demoCover(_ color: Color) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400))
        return renderer.image { ctx in
            UIColor(color).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            UIColor(white: 1, alpha: 0.25).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 90, y: 90, width: 220, height: 220))
        }
    }
}
