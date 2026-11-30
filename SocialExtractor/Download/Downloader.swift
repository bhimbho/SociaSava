import Foundation

/// Downloads files with URLSession, reporting progress, and moves each one to a destination.
final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = Downloader()

    private struct Transfer {
        let destination: URL
        let progress: @Sendable (Double) -> Void
        let continuation: CheckedContinuation<URL, Error>
        var finished: Result<URL, Error>?
    }

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.waitsForConnectivity = true
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()
    private var transfers: [Int: Transfer] = [:]
    private let lock = NSLock()

    func download(
        _ url: URL,
        headers: [String: String]?,
        to destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        var request = URLRequest(url: url)
        for (field, value) in headers ?? [:] where field.lowercased() != "accept-encoding" {
            // URLSession handles compression itself; a manual Accept-Encoding breaks decoding.
            request.setValue(value, forHTTPHeaderField: field)
        }
        let task = session.downloadTask(with: request)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock {
                    transfers[task.taskIdentifier] = Transfer(
                        destination: destination, progress: progress, continuation: continuation)
                }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0,
              let transfer = lock.withLock({ transfers[downloadTask.taskIdentifier] })
        else { return }
        transfer.progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        // The temporary file is deleted when this returns, so move it now.
        let id = downloadTask.taskIdentifier
        guard let destination = lock.withLock({ transfers[id]?.destination }) else { return }
        let result: Result<URL, Error>
        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            result = .failure(DownloadError.http(status))
        } else {
            result = Result {
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: location, to: destination)
                return destination
            }
        }
        lock.withLock { transfers[id]?.finished = result }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let transfer = lock.withLock({ transfers.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let error {
            transfer.continuation.resume(throwing: error)
        } else {
            transfer.continuation.resume(with: transfer.finished ?? .failure(DownloadError.noFile))
        }
    }
}

enum DownloadError: LocalizedError {
    case http(Int)
    case noFile

    var errorDescription: String? {
        switch self {
        case .http(403), .http(410): "The link expired before it finished downloading. Try again."
        case .http(let code): "The download failed (error \(code))."
        case .noFile: "The download didn't produce a file."
        }
    }
}
