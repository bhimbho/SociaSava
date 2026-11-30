import Observation
import SwiftUI

/// One link being downloaded, shown as a tile at the top of the library.
@Observable
@MainActor
final class DownloadJob: Identifiable {
    enum State: Equatable {
        case resolving
        case choosing
        case downloading(Double)
        case finishing
        case done
        case failed(String, needsSignIn: Bool)
    }

    let id = UUID()
    let link: String
    let platform: Platform
    var title: String
    var previewURL: URL?
    var state: State = .resolving

    init(link: String, platform: Platform) {
        self.link = link
        self.platform = platform
        self.title = platform.name
    }

    var isActive: Bool {
        switch state {
        case .resolving, .choosing, .downloading, .finishing: true
        case .done, .failed: false
        }
    }

    func fail(_ error: Error) {
        let needsSignIn = (error as? ResolveFailure)?.needsSignIn ?? false
        state = .failed(error.localizedDescription, needsSignIn: needsSignIn)
    }
}

/// A carousel waiting for the user to pick which items to keep.
struct PendingChoice: Identifiable {
    let id = UUID()
    let job: DownloadJob
    let post: MediaPost
}

@Observable
@MainActor
final class AppModel {
    var link = ""
    private(set) var job: DownloadJob?
    var pendingChoice: PendingChoice?
    var accountsPlatform: Platform?
    /// Bumped when a download lands, for haptics.
    private(set) var completedCount = 0
    let library = Library()

    private var task: Task<Void, Never>?

    var canStart: Bool {
        Platform(link: link) != nil && !(job?.isActive ?? false)
    }

    func paste(_ strings: [String]) {
        let candidates = strings.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let text = candidates.first(where: { Platform(link: $0) != nil }) ?? candidates.first else { return }
        link = text
        if canStart { start() }
    }

    func start() {
        start(link: link)
    }

    func start(link rawLink: String) {
        let link = rawLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let platform = Platform(link: link), !(job?.isActive ?? false) else { return }
        let job = DownloadJob(link: link, platform: platform)
        self.job = job
        task = Task { await resolve(job) }
    }

    func retry() {
        guard let job, !job.isActive else { return }
        start(link: job.link)
    }

    func dismissJob() {
        guard let job, !job.isActive else { return }
        self.job = nil
    }

    func cancel() {
        task?.cancel()
        task = nil
        pendingChoice = nil
        job = nil
    }

    func keep(_ choice: PendingChoice, items: [MediaItem]) {
        // Move off .choosing first: dismissing the sheet while still choosing means cancel.
        choice.job.state = .downloading(0)
        pendingChoice = nil
        task = Task { await download(items, job: choice.job) }
    }

    // MARK: Pipeline

    private func resolve(_ job: DownloadJob) async {
        do {
            let post = try await Resolver.resolve(job.link)
            job.title = post.title
            job.previewURL = post.thumbnail ?? post.items.first?.previewURL
            if post.items.count > 1 {
                job.state = .choosing
                pendingChoice = PendingChoice(job: job, post: post)
                #if DEBUG
                // Testing aid: launch with `-autoKeepAll YES` to skip the picker.
                if UserDefaults.standard.bool(forKey: "autoKeepAll"), let choice = pendingChoice {
                    keep(choice, items: post.items)
                }
                #endif
            } else {
                await download(post.items, job: job)
            }
        } catch is CancellationError {
        } catch {
            job.fail(error)
        }
    }

    private func download(_ items: [MediaItem], job: DownloadJob) async {
        let folder = FileManager.default.temporaryDirectory.appending(path: "job-\(job.id.uuidString)")
        let background = UIApplication.shared.beginBackgroundTask(withName: "Download")
        defer {
            try? FileManager.default.removeItem(at: folder)
            UIApplication.shared.endBackgroundTask(background)
        }

        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            job.state = .downloading(0)
            var files: [SavedFile] = []
            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                let share = 1 / Double(items.count)
                let report: @Sendable (Double) -> Void = { fraction in
                    Task { @MainActor in
                        if case .downloading = job.state {
                            job.state = .downloading((Double(index) + fraction) * share)
                        }
                    }
                }
                files.append(try await Self.fetch(item, index: index, into: folder, progress: report))
            }

            job.state = .finishing
            try await library.add(files, from: job)
            job.state = .done
            completedCount += 1
            if link.trimmingCharacters(in: .whitespacesAndNewlines) == job.link { link = "" }
            if self.job === job { self.job = nil }
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            job.fail(error)
        }
    }

    private nonisolated static func fetch(
        _ item: MediaItem, index: Int, into folder: URL, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> SavedFile {
        let downloader = Downloader.shared
        switch item.type {
        case .image:
            guard let url = item.url else { throw DownloadError.noFile }
            let file = try await downloader.download(
                url, headers: item.headers, to: folder.appending(path: "\(index).\(item.ext)"), progress: progress)
            return SavedFile(url: try MediaFixer.photosCompatibleImage(file), kind: .image)

        case .video:
            guard let videoURL = item.videoURL else { throw DownloadError.noFile }
            guard let audioURL = item.audioURL else {
                let file = try await downloader.download(
                    videoURL, headers: item.videoHeaders,
                    to: folder.appending(path: "\(index).\(item.ext)"), progress: progress)
                try await MediaFixer.verifyPlayable(file)
                return SavedFile(url: file, kind: .video)
            }
            // Separate streams: video is most of the bytes, so weight it 80/20.
            let video = try await downloader.download(
                videoURL, headers: item.videoHeaders,
                to: folder.appending(path: "\(index)-video.\(item.ext)"), progress: { progress($0 * 0.8) })
            let audio = try await downloader.download(
                audioURL, headers: item.audioHeaders,
                to: folder.appending(path: "\(index)-audio.\(item.audioExt ?? "m4a")"),
                progress: { progress(0.8 + $0 * 0.2) })
            try await MediaFixer.verifyPlayable(video)
            let merged = folder.appending(path: "\(index).mp4")
            try await MediaFixer.merge(video: video, audio: audio, into: merged)
            return SavedFile(url: merged, kind: .video)
        }
    }
}
