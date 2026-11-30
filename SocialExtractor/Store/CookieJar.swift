import Foundation
import WebKit

/// Keeps the login cookies from the in-app sign-in screens and writes them to a
/// Netscape cookies.txt that yt-dlp and gallery-dl read.
final class CookieJar: @unchecked Sendable {
    static let shared = CookieJar()

    let fileURL = URL.applicationSupportDirectory.appending(path: "cookies.txt")

    var cookiesFileIfPresent: URL? {
        FileManager.default.fileExists(atPath: fileURL.path) ? fileURL : nil
    }

    /// The cookie that only exists while you're signed in, per platform.
    private static let sessionCookies: [Platform: (domain: String, name: String)] = [
        .instagram: ("instagram.com", "sessionid"),
        .facebook: ("facebook.com", "c_user"),
        .x: ("x.com", "auth_token"),
        .tiktok: ("tiktok.com", "sessionid"),
    ]

    static func loginURL(for platform: Platform) -> URL {
        switch platform {
        case .instagram: URL(string: "https://www.instagram.com/accounts/login/")!
        case .facebook: URL(string: "https://m.facebook.com/login/")!
        case .x: URL(string: "https://x.com/i/flow/login")!
        case .tiktok: URL(string: "https://www.tiktok.com/login")!
        }
    }

    @MainActor
    func signedIn() async -> Set<Platform> {
        let cookies = await store.allCookies()
        return Set(Platform.allCases.filter { platform in
            guard let session = Self.sessionCookies[platform] else { return false }
            return cookies.contains { $0.name == session.name && Self.matches($0, session.domain) }
        })
    }

    /// Writes cookies for supported sites to cookies.txt (or removes the file if there are none).
    @MainActor
    func export() async throws {
        let cookies = await store.allCookies().filter { cookie in
            Self.sessionCookies.values.contains { Self.matches(cookie, $0.domain) }
        }
        guard !cookies.isEmpty else {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        var lines = ["# Netscape HTTP Cookie File"]
        for cookie in cookies {
            let expires = Int(cookie.expiresDate?.timeIntervalSince1970 ?? 0)
            lines.append([
                cookie.domain,
                cookie.domain.hasPrefix(".") ? "TRUE" : "FALSE",
                cookie.path,
                cookie.isSecure ? "TRUE" : "FALSE",
                String(expires),
                cookie.name,
                cookie.value,
            ].joined(separator: "\t"))
        }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (lines.joined(separator: "\n") + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }

    @MainActor
    func signOut(_ platform: Platform) async throws {
        guard let domain = Self.sessionCookies[platform]?.domain else { return }
        for cookie in await store.allCookies() where Self.matches(cookie, domain) {
            await store.deleteCookie(cookie)
        }
        try await export()
    }

    @MainActor
    private var store: WKHTTPCookieStore { WKWebsiteDataStore.default().httpCookieStore }

    private static func matches(_ cookie: HTTPCookie, _ domain: String) -> Bool {
        let host = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
        return host == domain || host.hasSuffix("." + domain)
    }
}
