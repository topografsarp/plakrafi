import Foundation
import UIKit

/// Albüm bilgisi ve kapaklar MusicBrainz ile Cover Art Archive'dan gelir.
/// İkisi de ücretsizdir ve hesap istemez.
enum LookupError: LocalizedError {
    case notFound, server(Int)

    var errorDescription: String? {
        switch self {
        case .notFound: return "Albüm bulunamadı."
        case .server: return "Albüm veritabanına ulaşılamadı. İnternet bağlantını kontrol edip tekrar dene."
        }
    }
}

/// Bir albüm (bütün baskıları birlikte).
struct AlbumHit: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let year: String
    let kind: String
    let score: Int
    let rank: Int

    var coverURL: URL? { URL(string: "https://coverartarchive.org/release-group/\(id)/front-250") }
}

struct ReleaseHit: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let date: String
    let country: String
    let format: String
    let label: String
    let catalogNumber: String
    let score: Int
}

enum MusicBrainz {
    /// MusicBrainz, kendini tanıtan uygulamalara daha az sınır koyar.
    private static let agent = "PlakRafi/1.1 ( https://github.com/topografsarp/plakrafi )"
    @MainActor private static var lastCall = Date.distantPast

    /// MusicBrainz saniyede bir istek ister. Meşgul derse sessizce birkaç kez yeniden dener.
    @MainActor
    private static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var lastError: Error = LookupError.server(503)
        for attempt in 0..<5 {
            let wait = 1.0 - Date().timeIntervalSince(lastCall)
            if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            try Task.checkCancellation()
            lastCall = Date()
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 200 { return data }
                if code == 404 { throw LookupError.notFound }
                lastError = LookupError.server(code)
                guard code == 503 || code == 429 || code >= 500 else { throw lastError }
            } catch let error as URLError where error.code != .cancelled {
                lastError = error
            }
            // 0,5 sn, 1 sn, 2 sn, 3 sn bekleyip tekrar dene.
            try await Task.sleep(nanoseconds: UInt64([0.5, 1, 2, 3, 3][attempt] * 1_000_000_000))
        }
        throw lastError
    }

    // MARK: Arama

    private struct SearchPage: Decodable { let releases: [SearchRelease]? }

    private struct SearchRelease: Decodable {
        let id: String
        let score: Int?
        let title: String
        let date: String?
        let country: String?
        let artistCredit: [ArtistCredit]?
        let labelInfo: [LabelInfo]?
        let media: [Medium]?
        let status: String?

        enum CodingKeys: String, CodingKey {
            case id, score, title, date, country, media, status
            case artistCredit = "artist-credit"
            case labelInfo = "label-info"
        }
    }

    struct ArtistCredit: Decodable {
        let name: String?
        let joinphrase: String?
    }

    struct LabelInfo: Decodable {
        struct Label: Decodable { let name: String? }
        let catalogNumber: String?
        let label: Label?

        enum CodingKeys: String, CodingKey {
            case label
            case catalogNumber = "catalog-number"
        }
    }

    struct Medium: Decodable {
        let format: String?
        let tracks: [MBTrack]?
    }

    struct MBTrack: Decodable {
        let number: String?
        let title: String?
        let length: Int?
        let recording: Recording?
    }

    struct Recording: Decodable {
        let relations: [Relation]?
    }

    struct Relation: Decodable {
        struct Person: Decodable { let name: String? }
        let type: String?
        let attributes: [String]?
        let artist: Person?
    }

    struct Tag: Decodable {
        let name: String
        let count: Int?
    }

    static func credit(_ list: [ArtistCredit]?) -> String {
        (list ?? []).map { ($0.name ?? "") + ($0.joinphrase ?? "") }.joined()
    }

    // MARK: Albüm (release group) araması

    private struct GroupPage: Decodable {
        struct Group: Decodable {
            let id: String
            let score: Int?
            let title: String
            let primaryType: String?
            let secondaryTypes: [String]?
            let firstReleaseDate: String?
            let artistCredit: [ArtistCredit]?

            enum CodingKeys: String, CodingKey {
                case id, score, title
                case primaryType = "primary-type"
                case secondaryTypes = "secondary-types"
                case firstReleaseDate = "first-release-date"
                case artistCredit = "artist-credit"
            }
        }
        let releaseGroups: [Group]?

        enum CodingKeys: String, CodingKey { case releaseGroups = "release-groups" }
    }

    private static func sanitize(_ text: String) -> String {
        text.replacingOccurrences(of: #"[:\"\\/!(){}\[\]^~*?+&|-]"#, with: " ", options: .regularExpression)
            .split(separator: " ").joined(separator: " ")
    }

    private static func quoted(_ s: String) -> String { "\"" + sanitize(s) + "\"" }

    /// "pink floyd animals" gibi serbest yazıyla albüm arar; sanatçı ve albüm adına birlikte bakar.
    @MainActor
    static func searchAlbums(text: String) async throws -> [AlbumHit] {
        let q = sanitize(text)
        guard !q.isEmpty else { return [] }
        let words = q.lowercased().split(separator: " ").map(String.init)
        // Önce bütün kelimeler sanatçı ya da albüm adında geçsin; sonuç yoksa gevşek arama.
        let strict = words.map { "(artist:\($0) OR releasegroup:\($0))" }.joined(separator: " AND ")
        var hits = try await groups(query: strict, wanted: q)
        if hits.isEmpty { hits = try await groups(query: q, wanted: q) }
        return hits
    }

    /// Kapak tanımadan gelen sanatçı ve albüm adıyla, alan alan arar.
    @MainActor
    static func searchAlbums(artist: String, title: String) async throws -> [AlbumHit] {
        var q = "releasegroup:" + quoted(title)
        if !artist.isEmpty { q += " AND artist:" + quoted(artist) }
        var hits = try await groups(query: q, wanted: artist + " " + title)
        if hits.isEmpty { hits = try await searchAlbums(text: artist + " " + title) }
        return hits
    }

    @MainActor
    private static func groups(query: String, wanted: String) async throws -> [AlbumHit] {
        var parts = URLComponents(string: "https://musicbrainz.org/ws/2/release-group")!
        parts.queryItems = [URLQueryItem(name: "query", value: query),
                            URLQueryItem(name: "fmt", value: "json"),
                            URLQueryItem(name: "limit", value: "40")]
        let page = try JSONDecoder().decode(GroupPage.self, from: try await get(parts.url!))
        let want = Set(wanted.lowercased().split(separator: " ").map(String.init))
        func tokens(_ s: String) -> Set<String> { Set(sanitize(s).lowercased().split(separator: " ").map(String.init)) }

        let hits = (page.releaseGroups ?? []).map { g -> AlbumHit in
            let artist = credit(g.artistCredit)
            var rank = g.score ?? 0
            if g.primaryType == "Album" { rank += 30 } else if g.primaryType == "EP" { rank += 10 }
            if !(g.secondaryTypes ?? []).isEmpty { rank -= 45 }       // canlı, derleme, remix…
            let a = tokens(artist), t = tokens(g.title)
            if !a.isEmpty && a.isSubset(of: want) { rank += 40 }      // sanatçı adı tam yazılmış
            if !t.isEmpty && t.isSubset(of: want) { rank += 25 }      // albüm adı tam yazılmış
            if !want.isEmpty && want.isSubset(of: a.union(t)) { rank += 25 }
            let kind = ([g.primaryType ?? ""] + (g.secondaryTypes ?? [])).filter { !$0.isEmpty }.joined(separator: ", ")
            return AlbumHit(id: g.id, title: g.title, artist: artist,
                            year: String((g.firstReleaseDate ?? "").prefix(4)), kind: kind,
                            score: g.score ?? 0, rank: rank)
        }
        return hits.sorted { $0.rank > $1.rank }
    }

    /// Albümün baskıları arasından elindekine en uyanı seçer: katalog no, biçim, resmi baskı, en eski.
    @MainActor
    static func pickRelease(group: String, format: MediaFormat, catalogNumber: String?) async throws -> String {
        let url = URL(string: "https://musicbrainz.org/ws/2/release?release-group=\(group)&inc=labels+media&fmt=json&limit=100")!
        let releases = try JSONDecoder().decode(SearchPage.self, from: try await get(url)).releases ?? []
        guard !releases.isEmpty else { throw LookupError.notFound }
        let wantCat = (catalogNumber ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
        let wantFormat: String
        switch format {
        case .vinyl: wantFormat = "vinyl"
        case .cd: wantFormat = "cd"
        case .cassette: wantFormat = "cassette"
        }
        func rank(_ r: SearchRelease) -> Int {
            var n = 0
            let cats = (r.labelInfo ?? []).compactMap(\.catalogNumber).map { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
            if !wantCat.isEmpty && cats.contains(wantCat) { n += 200 }
            let formats = (r.media ?? []).compactMap(\.format).joined(separator: " ").lowercased()
            if formats.contains(wantFormat) { n += 60 }
            if r.status == "Official" { n += 40 }
            if !(r.date ?? "").isEmpty { n += 5 }
            return n
        }
        let best = releases.sorted {
            let a = rank($0), b = rank($1)
            return a != b ? a > b : ($0.date ?? "9999") < ($1.date ?? "9999")
        }.first!
        return best.id
    }

    /// Sanatçı ve albüm adıyla, alan alan arar (kapak tanımadan gelen tahmin için).
    @MainActor
    static func search(artist: String, title: String) async throws -> [ReleaseHit] {
        func quoted(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: " ").replacingOccurrences(of: "\"", with: " ") + "\""
        }
        var query = "release:" + quoted(title)
        if !artist.isEmpty { query += " AND artist:" + quoted(artist) }
        return try await search(rawQuery: query)
    }

    /// Kapak tanımanın tahminine en uyan baskıyı seçer: katalog no, biçim, sonra skor.
    static func best(_ hits: [ReleaseHit], format: String?, catalogNumber: String?) -> ReleaseHit? {
        let wantFormat = (format ?? "").lowercased()
        let wantCat = (catalogNumber ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
        func rank(_ h: ReleaseHit) -> Int {
            var r = h.score
            let cat = h.catalogNumber.lowercased().filter { $0.isLetter || $0.isNumber }
            if !wantCat.isEmpty, !cat.isEmpty, cat == wantCat { r += 200 }
            let f = h.format.lowercased()
            if !wantFormat.isEmpty {
                if (wantFormat.contains("vinyl") && f.contains("vinyl")) ||
                   (wantFormat.contains("cd") && f.contains("cd")) ||
                   (wantFormat.contains("cassette") && f.contains("cassette")) { r += 50 }
            }
            return r
        }
        return hits.filter { $0.score >= 60 }.max { rank($0) < rank($1) }
    }

    @MainActor
    static func search(barcode: String? = nil, text: String? = nil) async throws -> [ReleaseHit] {
        let query: String
        if let barcode {
            let short = barcode.hasPrefix("0") ? String(barcode.dropFirst()) : "0" + barcode
            query = "barcode:\(barcode) OR barcode:\(short)"
        } else {
            let cleaned = (text ?? "").replacingOccurrences(of: #"[:\"\\/!(){}\[\]^~*?+-]"#, with: " ", options: .regularExpression)
            query = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return try await search(rawQuery: query)
    }

    @MainActor
    private static func search(rawQuery query: String) async throws -> [ReleaseHit] {
        guard !query.isEmpty else { return [] }
        var parts = URLComponents(string: "https://musicbrainz.org/ws/2/release")!
        parts.queryItems = [URLQueryItem(name: "query", value: query),
                            URLQueryItem(name: "fmt", value: "json"),
                            URLQueryItem(name: "limit", value: "25")]
        let page = try JSONDecoder().decode(SearchPage.self, from: try await get(parts.url!))
        return (page.releases ?? []).map { r in
            let formats = (r.media ?? []).compactMap(\.format)
            return ReleaseHit(id: r.id, title: r.title, artist: credit(r.artistCredit),
                              date: r.date ?? "", country: r.country ?? "",
                              format: Array(Set(formats)).sorted().joined(separator: ", "),
                              label: r.labelInfo?.first?.label?.name ?? "",
                              catalogNumber: r.labelInfo?.first?.catalogNumber ?? "",
                              score: r.score ?? 0)
        }
    }

    // MARK: Ayrıntı

    private struct Release: Decodable {
        struct Group: Decodable {
            let id: String
            let firstReleaseDate: String?
            let primaryType: String?
            let genres: [Tag]?
            let tags: [Tag]?

            enum CodingKeys: String, CodingKey {
                case id, genres, tags
                case firstReleaseDate = "first-release-date"
                case primaryType = "primary-type"
            }
        }

        let id: String
        let title: String
        let date: String?
        let country: String?
        let barcode: String?
        let disambiguation: String?
        let packaging: String?
        let artistCredit: [ArtistCredit]?
        let labelInfo: [LabelInfo]?
        let media: [Medium]?
        let releaseGroup: Group?
        let genres: [Tag]?
        let tags: [Tag]?
        let relations: [Relation]?

        enum CodingKeys: String, CodingKey {
            case id, title, date, country, barcode, disambiguation, packaging, media, genres, tags, relations
            case artistCredit = "artist-credit"
            case labelInfo = "label-info"
            case releaseGroup = "release-group"
        }
    }

    /// Bulunan albüm ve kapağı. Kapak bulunamazsa nil.
    @MainActor
    static func album(releaseID: String) async throws -> (album: Album, cover: UIImage?) {
        let inc = "artist-credits+labels+recordings+release-groups+genres+tags+artist-rels+recording-level-rels"
        let url = URL(string: "https://musicbrainz.org/ws/2/release/\(releaseID)?inc=\(inc)&fmt=json")!
        let r = try JSONDecoder().decode(Release.self, from: try await get(url))

        var a = Album()
        a.musicBrainzID = r.id
        a.title = r.title
        a.artist = credit(r.artistCredit)
        a.released = String((r.date ?? "").prefix(4))
        a.year = String((r.releaseGroup?.firstReleaseDate ?? r.date ?? "").prefix(4))
        a.country = r.country ?? ""
        a.barcode = r.barcode ?? ""
        a.label = r.labelInfo?.first?.label?.name ?? ""
        a.catalogNumber = Array(Set((r.labelInfo ?? []).compactMap(\.catalogNumber))).sorted().joined(separator: ", ")

        let formats = (r.media ?? []).compactMap(\.format)
        a.format = MediaFormat(text: formats.joined(separator: " "))
        var detail: [String] = []
        if let first = formats.first { detail.append(formats.count > 1 ? "\(formats.count)× \(first)" : first) }
        if let type = r.releaseGroup?.primaryType { detail.append(type) }
        if let packaging = r.packaging, packaging != "None" { detail.append(packaging) }
        a.formatDetail = detail.joined(separator: ", ")
        a.pressNotes = r.disambiguation ?? ""

        let tags = [r.genres, r.releaseGroup?.genres, r.tags, r.releaseGroup?.tags]
            .compactMap { $0 }.first { !$0.isEmpty } ?? []
        let names = tags.sorted { ($0.count ?? 0) > ($1.count ?? 0) }.map { $0.name.capitalized }
        a.genre = names.first ?? ""
        a.styles = Array(names.dropFirst().prefix(2))

        var credits = Credits()
        for relation in r.relations ?? [] { credits.add(relation) }
        for medium in r.media ?? [] {
            for track in medium.tracks ?? [] {
                a.tracks.append(Track(position: track.number ?? "", title: track.title ?? "",
                                      duration: duration(track.length)))
                for relation in track.recording?.relations ?? [] { credits.add(relation) }
            }
        }
        a.credits = credits.list
        a.autoFilled = true

        let cover = await coverImage(releaseID: r.id, groupID: r.releaseGroup?.id)
        return (a, cover)
    }

    static func coverImage(releaseID: String, groupID: String?) async -> UIImage? {
        var paths = ["release/\(releaseID)"]
        if let groupID { paths.append("release-group/\(groupID)") }
        for path in paths {
            guard let url = URL(string: "https://coverartarchive.org/\(path)/front-500") else { continue }
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
            if let result = try? await URLSession.shared.data(for: request),
               (result.1 as? HTTPURLResponse)?.statusCode == 200,
               let image = UIImage(data: result.0) {
                return image
            }
        }
        return nil
    }

    private static func duration(_ ms: Int?) -> String {
        guard let ms, ms > 0 else { return "" }
        let s = ms / 1000
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// Aynı kişinin görevlerini tek satırda toplar.
    private struct Credits {
        private var order: [String] = []
        private var roles: [String: [String]] = [:]

        mutating func add(_ r: Relation) {
            guard let name = r.artist?.name, !name.isEmpty, let type = r.type else { return }
            var found: [String]
            switch type {
            case "instrument":
                found = (r.attributes ?? []).filter { !Credits.qualifiers.contains($0.lowercased()) }.map(Credits.translate)
                if found.isEmpty { found = ["Enstrüman"] }
            case "vocal":
                let kind = (r.attributes ?? []).filter { !Credits.qualifiers.contains($0.lowercased()) }
                found = kind.isEmpty ? ["Vokal"] : kind.map(Credits.translate)
            default:
                found = [Credits.translate(type)]
            }
            if roles[name] == nil { order.append(name); roles[name] = [] }
            for role in found where !(roles[name]!.contains(role)) { roles[name]!.append(role) }
        }

        var list: [Credit] {
            order.map { Credit(name: $0, role: (roles[$0] ?? []).joined(separator: ", ")) }
        }

        static let qualifiers: Set<String> = ["additional", "guest", "solo", "co", "assistant", "executive", "associate", "task"]

        static let words: [String: String] = [
            "producer": "Prodüktör", "engineer": "Kayıt mühendisi", "recording": "Kayıt",
            "mix": "Miks", "mastering": "Mastering", "design/illustration": "Kapak tasarımı",
            "design": "Tasarım", "illustration": "İllüstrasyon", "photography": "Fotoğraf",
            "art direction": "Sanat yönetmeni", "arranger": "Aranjör", "orchestrator": "Orkestrasyon",
            "conductor": "Şef", "performer": "Yorumcu", "composer": "Besteci", "lyricist": "Söz yazarı",
            "guitar": "Gitar", "electric guitar": "Elektro gitar", "acoustic guitar": "Akustik gitar",
            "bass guitar": "Bas gitar", "bass": "Bas", "drums (drum set)": "Davul", "drums": "Davul",
            "percussion": "Perküsyon", "keyboard": "Klavye", "piano": "Piyano", "organ": "Org",
            "synthesizer": "Synthesizer", "mellotron": "Mellotron", "saxophone": "Saksafon",
            "trumpet": "Trompet", "violin": "Keman", "cello": "Çello", "flute": "Flüt",
            "lead vocals": "Vokal", "background vocals": "Geri vokal", "harmonica": "Mızıka",
            "bağlama": "Bağlama", "saz": "Saz", "strings": "Yaylılar", "horn": "Korno"
        ]

        static func translate(_ word: String) -> String {
            words[word.lowercased()] ?? word.prefix(1).uppercased() + word.dropFirst()
        }
    }
}
