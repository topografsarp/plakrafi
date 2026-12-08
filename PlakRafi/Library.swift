import SwiftUI
import UIKit

enum MediaFormat: String, Codable, CaseIterable, Identifiable {
    case vinyl = "Plak", cd = "CD", cassette = "Kaset"
    var id: String { rawValue }

    var spineSize: CGSize {
        switch self {
        case .vinyl: return CGSize(width: 30, height: 320)
        case .cd: return CGSize(width: 34, height: 240)
        case .cassette: return CGSize(width: 42, height: 180)
        }
    }

    init(discogs names: [String]) {
        let text = names.joined(separator: " ").lowercased()
        if text.contains("cassette") { self = .cassette }
        else if text.contains("cd") { self = .cd }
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
    var releaseID: Int
    var artist: String
    var title: String
    var year: Int
    var genre: String
    var format: MediaFormat
    var label: String
    var catalogNumber: String
    var country: String
    var barcode: String
    var tracks: [Track]
    var credits: [Credit]
    var photoName: String?
    var colorHex: Int?

    var spineColor: Color {
        if let hex = colorHex {
            return Color(red: Double((hex >> 16) & 255) / 255,
                         green: Double((hex >> 8) & 255) / 255,
                         blue: Double(hex & 255) / 255)
        }
        let seed = (artist + title).unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return Color(hue: Double(seed) / 360, saturation: 0.6, brightness: 0.4)
    }
}

/// Arşiv telefonda bir JSON dosyasında, fotoğraflar yanında saklanır.
final class Library: ObservableObject {
    @Published private(set) var albums: [Album] = []
    @Published var errorMessage: String?
    /// Dikey ve yatay ekranda aynı albüm seçili kalır.
    @Published var selectedID: UUID?

    private let cache = NSCache<NSString, UIImage>()

    private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var file: URL { folder.appendingPathComponent("arsiv.json") }
    private var canWrite = true

    init() {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            albums = try JSONDecoder().decode([Album].self, from: Data(contentsOf: file))
        } catch {
            // Okunamayan arşivin üzerine yazma.
            canWrite = false
            errorMessage = "Arşiv dosyası okunamadı."
        }
    }

    func add(_ album: Album, photo: UIImage?) {
        var album = album
        album.colorHex = photo?.shelfColor
        if let data = photo?.jpegData(compressionQuality: 0.8) {
            let name = album.id.uuidString + ".jpg"
            if (try? data.write(to: folder.appendingPathComponent(name))) != nil {
                album.photoName = name
            }
        }
        albums.append(album)
        selectedID = album.id
        save()
    }

    func delete(_ album: Album) {
        if let name = album.photoName {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        albums.removeAll { $0.id == album.id }
        save()
    }

    func photo(for album: Album) -> UIImage? {
        guard let name = album.photoName else { return nil }
        if let image = cache.object(forKey: name as NSString) { return image }
        guard let image = UIImage(contentsOfFile: folder.appendingPathComponent(name).path) else { return nil }
        cache.setObject(image, forKey: name as NSString)
        return image
    }

    private func save() {
        guard canWrite else { return }
        do {
            try JSONEncoder().encode(albums).write(to: file, options: .atomic)
        } catch {
            errorMessage = "Kaydedilemedi: \(error.localizedDescription)"
        }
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
        let r = Int(Double(pixel[0]) * 0.75)
        let g = Int(Double(pixel[1]) * 0.75)
        let b = Int(Double(pixel[2]) * 0.75)
        return (r << 16) | (g << 8) | b
    }
}
