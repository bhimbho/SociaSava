import Foundation

/// Owns the embedded Python interpreter. Calls run one at a time on a background queue.
final class PythonEngine: @unchecked Sendable {
    static let shared = PythonEngine()

    private let queue = DispatchQueue(label: "PythonEngine", qos: .userInitiated)
    private var startError: String?
    private var started = false

    /// Where an in-app yt-dlp update is stored. Loaded ahead of the bundled copy on launch.
    static var updateDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Engine", directoryHint: .isDirectory)
    }

    /// Calls `module.function(args...)` and returns its JSON string result.
    func call(_ module: String, _ function: String, _ args: [String?] = []) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    try self.startIfNeeded()
                    let result = withCStrings(args) { argv in
                        se_python_call(module, function, argv, Int32(argv.count))
                    }
                    guard let result else { throw EngineError.crashed }
                    defer { free(result) }
                    continuation.resume(returning: String(cString: result))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Starts Python on the engine queue so the first link isn't slowed down by startup.
    func warmUp() {
        queue.async { try? self.startIfNeeded() }
    }

    private func startIfNeeded() throws {
        if started { return }
        if let startError { throw EngineError.unavailable(startError) }

        let resources = Bundle.main.bundleURL
        var paths = [resources.appending(path: "app").path]
        let update = Self.updateDirectory.appending(path: "yt-dlp.zip")
        if FileManager.default.fileExists(atPath: update.path) {
            paths.append(update.path)
        }
        paths.append(resources.appending(path: "app_packages").path)

        let home = resources.appending(path: "python").path
        let error = withCStrings(paths) { argv in
            se_python_start(home, argv, Int32(argv.count)).map { String(cString: $0) }
        }
        if let error {
            startError = error
            throw EngineError.unavailable(error)
        }
        started = true
    }
}

enum EngineError: LocalizedError {
    case unavailable(String)
    case crashed

    var errorDescription: String? {
        switch self {
        case .unavailable(let reason): "The download engine couldn't start. \(reason)"
        case .crashed: "Something went wrong reading this link."
        }
    }
}

/// Passes Swift strings to C as a temporary `const char *const *` array.
private func withCStrings<R>(_ strings: [String?], _ body: ([UnsafePointer<CChar>?]) -> R) -> R {
    let pointers = strings.map { $0.flatMap { strdup($0) } }
    defer { pointers.forEach { free($0) } }
    return body(pointers.map { $0.map { UnsafePointer($0) } })
}
