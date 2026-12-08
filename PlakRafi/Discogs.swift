import Foundation
import UIKit
import Security

/// Discogs anahtarı iPhone Anahtar Zinciri'nde durur.
enum TokenStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "PlakRafi.discogs"
    ]

    static func read() -> String {
        var q = query
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func write(_ value: String) {
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        var q = query
        q[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }
}

struct SearchResult: Decodable, Identifiable {
    let id: Int
    let title: String
    let year: String?
    let country: String?
    let format: [String]?
    let label: [String]?
    let catno: String?
    let thumb: String?
}

enum DiscogsError: LocalizedError {
    case noToken, badToken, tooMany, server(Int)

    var errorDescription: String? {
        switch self {
        case .noToken: return "Önce Ayarlar'dan Discogs anahtarını gir."
        case .badToken: return "Discogs anahtarı kabul edilmedi."
        case .tooMany: return "Çok sık istek gitti. Bir dakika bekle."
        case .server(let code): return "Discogs hatası (\(code))."
        }
    }
}

enum Discogs {
    private struct SearchPage: Decodable { let results: [SearchResult] }

    private struct Release: Decodable {
        struct Artist: Decodable { let name: String; let role: String? }
        struct Label: Decodable { let name: String; let catno: String? }
        struct Format: Decodable { let name: String }
        struct Item: Decodable { let position: String?; let title: String; let duration: String? }
        struct Identifier: Decodable { let type: String; let value: String? }
        struct Picture: Decodable { let type: String?; let uri: String? }

        let id: Int
        let title: String
        let year: Int?
        let country: String?
        let artists: [Artist]?
        let extraartists: [Artist]?
        let labels: [Label]?
        let formats: [Format]?
        let genres: [String]?
        let styles: [String]?
        let tracklist: [Item]?
        let identifiers: [Identifier]?
        let images: [Picture]?
    }

    private static func get<T: Decodable>(_ path: String, _ items: [URLQueryItem] = []) async throws -> T {
        let token = TokenStore.read()
        guard !token.isEmpty else { throw DiscogsError.noToken }
        var parts = URLComponents(string: "https://api.discogs.com" + path)!
        if !items.isEmpty { parts.queryItems = items }
        var request = URLRequest(url: parts.url!)
        request.setValue("Discogs token=\(token)", forHTTPHeaderField: "Authorization")
        request.setValue("PlakRafi/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200: return try JSONDecoder().decode(T.self, from: data)
        case 401: throw DiscogsError.badToken
        case 429: throw DiscogsError.tooMany
        default: throw DiscogsError.server(code)
        }
    }

    static func search(barcode: String? = nil, text: String? = nil) async throws -> [SearchResult] {
        var items = [URLQueryItem(name: "type", value: "release"),
                     URLQueryItem(name: "per_page", value: "25")]
        if let barcode { items.append(URLQueryItem(name: "barcode", value: barcode)) }
        if let text { items.append(URLQueryItem(name: "q", value: text)) }
        let page: SearchPage = try await get("/database/search", items)
        return page.results
    }

    static func album(releaseID: Int) async throws -> (album: Album, cover: UIImage?) {
        let r: Release = try await get("/releases/\(releaseID)")
        // Discogs aynı adlı sanatçıları "Ad (2)" diye ayırır.
        func clean(_ s: String) -> String {
            s.replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression)
        }
        let picture = r.images?.first { $0.type == "primary" } ?? r.images?.first
        let cover = await image(picture?.uri)
        let album = Album(
            releaseID: r.id,
            artist: (r.artists ?? []).map { clean($0.name) }.joined(separator: ", "),
            title: r.title,
            year: r.year ?? 0,
            genre: r.styles?.first ?? r.genres?.first ?? "",
            format: MediaFormat(discogs: (r.formats ?? []).map(\.name)),
            label: r.labels?.first.map { clean($0.name) } ?? "",
            catalogNumber: r.labels?.first?.catno ?? "",
            country: r.country ?? "",
            barcode: r.identifiers?.first { $0.type == "Barcode" }?.value ?? "",
            tracks: (r.tracklist ?? []).map { Track(position: $0.position ?? "", title: $0.title, duration: $0.duration ?? "") },
            credits: (r.extraartists ?? []).map { Credit(name: clean($0.name), role: $0.role ?? "") }
        )
        return (album, cover)
    }

    /// Kapak resmi alınamazsa nil döner; o zaman çekilen fotoğraf kullanılır.
    private static func image(_ address: String?) async -> UIImage? {
        guard let address, let url = URL(string: address) else { return nil }
        var request = URLRequest(url: url)
        request.setValue("PlakRafi/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return UIImage(data: data)
    }
}
