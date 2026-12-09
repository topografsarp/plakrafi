import Foundation
import Security
import UIKit

/// Gemini anahtarı iPhone Anahtar Zinciri'nde durur.
enum KeyStore {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "PlakRafi.gemini"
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
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
}

/// Kapağın fotoğrafından albümü tanır (Google Gemini, ücretsiz katman).
enum CoverAI {
    struct Guess: Decodable {
        var artist: String?
        var title: String?
        var year: String?
        var format: String?
        var catalogNumber: String?
        var confident: Bool?
    }

    enum AIError: LocalizedError {
        case noKey, badKey, limit, server(Int), unreadable

        var errorDescription: String? {
            switch self {
            case .noKey: return "Kapaktan tanıma için Ayarlar'a Gemini anahtarını gir."
            case .badKey: return "Gemini anahtarı kabul edilmedi. Ayarlar'dan kontrol et."
            case .limit: return "Bugünkü ücretsiz tanıma sınırı doldu. Barkodu çek ya da adını yaz."
            case .server(let code): return "Kapak tanıma şu an çalışmıyor (\(code))."
            case .unreadable: return "Kapak tanınamadı."
            }
        }
    }

    static var hasKey: Bool { !KeyStore.read().isEmpty }

    private static let base = "https://generativelanguage.googleapis.com/v1beta/"
    private static let modelKey = "geminiModel"

    static func identify(_ image: UIImage) async throws -> Guess {
        let key = KeyStore.read().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw AIError.noKey }
        guard let jpeg = image.scaledForUpload().jpegData(compressionQuality: 0.7) else { throw AIError.unreadable }

        var model = UserDefaults.standard.string(forKey: modelKey) ?? ""
        if model.isEmpty { model = try await pickModel(key: key) }
        do {
            return try await ask(model: model, key: key, jpeg: jpeg)
        } catch AIError.server(404) {
            // Model adı değişmiş olabilir; listeden yeniden seç.
            model = try await pickModel(key: key)
            return try await ask(model: model, key: key, jpeg: jpeg)
        }
    }

    private static let prompt = """
    Bu fotoğraf fiziksel bir müzik albümüne ait: plak, CD ya da kaset; ön kapak, arka kapak, sırt ya da plak etiketi olabilir. \
    Kapakta yazı olmasa bile kapak tasarımından albümü tanı. Arka kapaktaki şarkı adlarını albüm adı sanma; albümün kendi adını ver. \
    artist ve title albümün orijinal dilindeki resmi adları olsun. format: "Vinyl", "CD" ya da "Cassette" (fotoğraftan anlaşılmıyorsa boş). \
    catalogNumber yalnızca fotoğrafta okunuyorsa. year: albümün ilk çıkış yılı. confident: albümden eminsen true. \
    Tanıyamazsan title boş olsun. Yalnızca JSON döndür: \
    {"artist":"","title":"","year":"","format":"","catalogNumber":"","confident":true}
    """

    private struct Reply: Decodable {
        struct Candidate: Decodable { let content: Content? }
        struct Content: Decodable { let parts: [Part]? }
        struct Part: Decodable { let text: String? }
        let candidates: [Candidate]?
    }

    private static func ask(model: String, key: String, jpeg: Data) async throws -> Guess {
        var request = URLRequest(url: URL(string: base + model + ":generateContent")!, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "contents": [["parts": [
                ["text": prompt],
                ["inline_data": ["mime_type": "image/jpeg", "data": jpeg.base64EncodedString()]]
            ]]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response)
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        let text = reply.candidates?.first?.content?.parts?.compactMap(\.text).joined() ?? ""
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let json = String(text[start...end]).data(using: .utf8),
              let guess = try? JSONDecoder().decode(Guess.self, from: json) else { throw AIError.unreadable }
        return guess
    }

    private struct ModelList: Decodable {
        struct Model: Decodable {
            let name: String
            let supportedGenerationMethods: [String]?
        }
        let models: [Model]?
    }

    /// Ücretsiz katmandaki hızlı "Flash" modellerinden en yenisini seçer.
    private static func pickModel(key: String) async throws -> String {
        var request = URLRequest(url: URL(string: base + "models?pageSize=200")!, timeoutInterval: 15)
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response)
        let all = (try JSONDecoder().decode(ModelList.self, from: data).models ?? [])
            .filter { ($0.supportedGenerationMethods ?? []).contains("generateContent") }
            .map(\.name)
        let skip = ["image", "tts", "audio", "live", "embedding", "thinking", "exp", "preview", "lite", "8b"]
        let flash = all.filter { name in
            name.contains("flash") && !skip.contains { name.contains($0) }
        }
        guard let best = flash.max(by: { version($0) < version($1) }) ?? all.first(where: { $0.contains("flash") }) else {
            throw AIError.server(404)
        }
        UserDefaults.standard.set(best, forKey: modelKey)
        return best
    }

    /// "models/gemini-3.8-flash" → 3.8
    private static func version(_ name: String) -> Double {
        guard let range = name.range(of: #"\d+(\.\d+)?"#, options: .regularExpression) else { return 0 }
        return Double(name[range]) ?? 0
    }

    private static func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch code {
        case 200: return
        case 400, 401, 403: throw AIError.badKey
        case 429: throw AIError.limit
        default: throw AIError.server(code)
        }
    }
}

extension UIImage {
    /// Göndermeden önce en fazla 768 piksele küçültür.
    func scaledForUpload() -> UIImage {
        let side = max(size.width, size.height)
        guard side > 768 else { return self }
        let k = 768 / side
        let target = CGSize(width: size.width * k, height: size.height * k)
        return UIGraphicsImageRenderer(size: target).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
