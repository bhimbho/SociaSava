import Foundation

enum Platform: String, Codable, CaseIterable, Identifiable {
    case instagram, facebook, x, tiktok

    var id: String { rawValue }

    var name: String {
        switch self {
        case .instagram: "Instagram"
        case .facebook: "Facebook"
        case .x: "X"
        case .tiktok: "TikTok"
        }
    }

    /// Recognises a supported link without starting Python (used for paste and share).
    init?(link: String) {
        guard let host = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines))?.host()?.lowercased()
        else { return nil }
        let hosts: [Platform: [String]] = [
            .instagram: ["instagram.com", "instagr.am"],
            .facebook: ["facebook.com", "fb.watch", "fb.com"],
            .x: ["x.com", "twitter.com"],
            .tiktok: ["tiktok.com"],
        ]
        guard let match = hosts.first(where: { _, domains in
            domains.contains { host == $0 || host.hasSuffix("." + $0) }
        }) else { return nil }
        self = match.key
    }
}

/// What resolver.py returns for a link.
struct MediaPost: Decodable {
    let platform: Platform
    let title: String
    let thumbnail: URL?
    let items: [MediaItem]
}

struct MediaItem: Decodable {
    enum Kind: String, Decodable { case video, image }

    let type: Kind
    // video
    let videoURL: URL?
    let videoHeaders: [String: String]?
    let audioURL: URL?
    let audioHeaders: [String: String]?
    let audioExt: String?
    let duration: Double?
    // image
    let url: URL?
    let headers: [String: String]?
    // both
    let ext: String
    let thumbnail: URL?

    /// Best image to show for this item before it's downloaded.
    var previewURL: URL? { type == .image ? url : thumbnail }

    enum CodingKeys: String, CodingKey {
        case type, duration, url, headers, ext, thumbnail
        case videoURL = "video_url"
        case videoHeaders = "video_headers"
        case audioURL = "audio_url"
        case audioHeaders = "audio_headers"
        case audioExt = "audio_ext"
    }
}

struct ResolveFailure: Decodable, LocalizedError {
    let code: String
    let message: String

    var errorDescription: String? { message }
    var needsSignIn: Bool { code == "login_required" || code == "private" }
}

enum Resolver {
    static func resolve(_ link: String) async throws -> MediaPost {
        let cookies = CookieJar.shared.cookiesFileIfPresent?.path
        let json = try await PythonEngine.shared.call("resolver", "resolve_json", [link, cookies])
        let data = Data(json.utf8)
        if let envelope = try? JSONDecoder().decode(FailureEnvelope.self, from: data) {
            throw envelope.error
        }
        return try JSONDecoder().decode(MediaPost.self, from: data)
    }

    private struct FailureEnvelope: Decodable { let error: ResolveFailure }
}
