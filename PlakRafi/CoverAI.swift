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

        /// Başka bir modelle denemeye değecek hatalar.
        var isModelProblem: Bool {
            if case .server = self { return true }
            if case .unreadable = self { return false }
            return false
        }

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

        return try await withWorkingModel(key: key) { model in
            try await ask(model: model, key: key, parts: [
                ["text": prompt],
                ["inline_data": ["mime_type": "image/jpeg", "data": jpeg.base64EncodedString()]]
            ])
        }
    }

    /// Ayarlar'daki "Anahtarı dene": hangi modelin çalıştığını ya da hatayı söyler.
    static func test() async -> String {
        let key = KeyStore.read().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return AIError.noKey.localizedDescription }
        do {
            _ = try await withWorkingModel(key: key) { model in
                try await ask(model: model, key: key, parts: [["text": "Yalnızca {\"title\":\"ok\"} döndür."]])
            }
            let model = (UserDefaults.standard.string(forKey: modelKey) ?? "").replacingOccurrences(of: "models/", with: "")
            return "Çalışıyor (\(model))."
        } catch {
            return error.localizedDescription
        }
    }

    /// Kayıtlı modeli dener; olmazsa ücretsiz olabilecek Flash modellerini yeniden sırayla dener.
    /// Ücretsiz planda kapalı modeller 429 ya da 403 döndürür; o zaman sıradakine geçer.
    private static func withWorkingModel<T>(key: String, _ run: (String) async throws -> T) async throws -> T {
        var tried: Set<String> = []
        var lastError: Error = AIError.server(404)
        if let saved = UserDefaults.standard.string(forKey: modelKey), !saved.isEmpty {
            tried.insert(saved)
            do { return try await run(saved) } catch let e as AIError where e.isModelProblem { lastError = e }
        }
        for model in try await candidates(key: key) where !tried.contains(model) {
            tried.insert(model)
            do {
                let result = try await run(model)
                UserDefaults.standard.set(model, forKey: modelKey)
                return result
            } catch let e as AIError where e.isModelProblem {
                lastError = e
            }
            if tried.count >= 6 { break }
        }
        throw lastError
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

    private static func ask(model: String, key: String, parts: [[String: Any]]) async throws -> Guess {
        var request = URLRequest(url: URL(string: base + model + ":generateContent")!, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "contents": [["parts": parts]],
            "generationConfig": ["responseMimeType": "application/json", "temperature": 0]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data)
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

    /// Görüntü anlayan hızlı modeller, en yeni sürüm önce.
    private static func candidates(key: String) async throws -> [String] {
        var request = URLRequest(url: URL(string: base + "models?pageSize=200")!, timeoutInterval: 15)
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data)
        let all = (try JSONDecoder().decode(ModelList.self, from: data).models ?? [])
            .filter { ($0.supportedGenerationMethods ?? []).contains("generateContent") }
            .map(\.name)
        let skip = ["image", "tts", "audio", "live", "embedding", "thinking", "exp", "8b", "robotics", "computer"]
        func usable(_ name: String) -> Bool { !skip.contains { name.contains($0) } }
        func group(_ name: String) -> Int {
            if name.contains("flash") && !name.contains("lite") && !name.contains("preview") { return 0 }
            if name.contains("flash") && !name.contains("preview") { return 1 }
            if name.contains("gemini") && !name.contains("pro") && !name.contains("preview") { return 2 }
            if name.contains("flash") { return 3 }
            return 4
        }
        let list = all.filter { usable($0) && group($0) < 4 }
            .sorted { group($0) != group($1) ? group($0) < group($1) : version($0) > version($1) }
        guard !list.isEmpty else { throw AIError.server(404) }
        return list
    }

    /// "models/gemini-3.8-flash" → 3.8
    private static func version(_ name: String) -> Double {
        guard let range = name.range(of: #"\d+(\.\d+)?"#, options: .regularExpression) else { return 0 }
        return Double(name[range]) ?? 0
    }

    private static func check(_ response: URLResponse, _ data: Data) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code != 200 else { return }
        let text = String(decoding: data, as: UTF8.self)
        if text.contains("API_KEY_INVALID") || text.contains("API key not valid") || code == 401 { throw AIError.badKey }
        if code == 429 {
            // "limit: 0" bu modelin ücretsiz planda kapalı olduğunu gösterir.
            throw text.contains("limit: 0") ? AIError.server(429) : AIError.limit
        }
        throw AIError.server(code)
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

extension Result where Failure == Error {
    /// Hata fırlatan bir async işi Result'a çevirir.
    init(asyncCatching body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
