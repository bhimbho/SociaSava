import Foundation

/// Versions shown in Settings, plus the in-app yt-dlp updater.
struct EngineInfo: Decodable {
    let ytDlp: String
    let galleryDl: String?
    let python: String
    let updated: Bool

    enum CodingKeys: String, CodingKey {
        case python, updated
        case ytDlp = "yt_dlp"
        case galleryDl = "gallery_dl"
    }

    static func load() async throws -> EngineInfo {
        let json = try await PythonEngine.shared.call("resolver", "engine_info_json")
        return try JSONDecoder().decode(EngineInfo.self, from: Data(json.utf8))
    }
}

enum EngineUpdate {
    enum Result { case upToDate(String), downloaded(String) }

    /// Downloads the latest yt-dlp. It takes effect the next time the app launches.
    static func run() async throws -> Result {
        let directory = PythonEngine.updateDirectory
        let json = try await PythonEngine.shared.call("resolver", "update_ytdlp_json", [directory.path])
        let response = try JSONDecoder().decode(Response.self, from: Data(json.utf8))
        if let error = response.error { throw error }
        guard let version = response.version else { throw EngineError.crashed }
        return response.updated == true ? .downloaded(version) : .upToDate(version)
    }

    /// Removes a downloaded update so the bundled yt-dlp is used again.
    static func reset() throws {
        let file = PythonEngine.updateDirectory.appending(path: "yt-dlp.zip")
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }

    private struct Response: Decodable {
        let version: String?
        let updated: Bool?
        let error: ResolveFailure?
    }
}
