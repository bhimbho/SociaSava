import Foundation
import Observation
import UIKit

enum MediaKind: String, Codable {
    case video, image
}

/// One downloaded file. Carousel posts produce several items with the same `postID`.
struct LibraryItem: Codable, Identifiable, Hashable {
    let id: UUID
    let postID: UUID
    let link: String
    let platform: Platform
    let title: String
    let kind: MediaKind
    /// nil means the app's own folder (On My iPhone › SociaSava).
    let folderID: UUID?
    let filename: String
    let duration: Double?
    let createdAt: Date
}

/// A folder the user picked in Files, kept as a security-scoped bookmark.
struct SaveFolder: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    let bookmark: Data
}

/// Everything you've downloaded: the files live in a save folder, the index and
/// thumbnails live in Application Support.
@Observable
@MainActor
final class Library {
    private(set) var items: [LibraryItem] = []
    private(set) var folders: [SaveFolder] = []
    private(set) var currentFolderID: UUID?

    private let supportFolder = URL.applicationSupportDirectory.appending(path: "Library", directoryHint: .isDirectory)
    private var indexURL: URL { supportFolder.appending(path: "library.json") }
    private var thumbnailFolder: URL { supportFolder.appending(path: "Thumbnails", directoryHint: .isDirectory) }
    private var resolvedFolders: [UUID: URL] = [:]
    private var thumbnailCache = NSCache<NSUUID, UIImage>()

    static let defaultFolderURL = URL.documentsDirectory

    init() {
        if let data = try? Data(contentsOf: indexURL),
           let index = try? JSONDecoder().decode(Index.self, from: data) {
            items = index.items
            folders = index.folders
            currentFolderID = index.currentFolderID
        }
        removeMissingFiles()
    }

    // MARK: Save location

    var currentFolderName: String {
        currentFolder?.name ?? "On My iPhone › SociaSava"
    }

    var usesDefaultFolder: Bool { currentFolderID == nil }

    private var currentFolder: SaveFolder? {
        folders.first { $0.id == currentFolderID }
    }

    /// Adopts a folder picked in Files as the place new downloads go.
    func useFolder(_ url: URL) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let folder = SaveFolder(id: UUID(), name: url.lastPathComponent, bookmark: try url.bookmarkData())
        folders.append(folder)
        currentFolderID = folder.id
        save()
    }

    func useDefaultFolder() {
        currentFolderID = nil
        save()
    }

    /// The folder's URL, with security-scoped access kept open for the app's lifetime
    /// so files can be played and shared without extra bookkeeping.
    func folderURL(_ id: UUID?) -> URL? {
        guard let id else { return Self.defaultFolderURL }
        if let url = resolvedFolders[id] { return url }
        guard let folder = folders.first(where: { $0.id == id }) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: folder.bookmark, bookmarkDataIsStale: &stale) else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        resolvedFolders[id] = url
        return url
    }

    func fileURL(for item: LibraryItem) -> URL? {
        folderURL(item.folderID)?.appending(path: item.filename)
    }

    // MARK: Items

    /// Moves downloaded files into the current save folder and adds them to the library.
    func add(_ files: [SavedFile], from job: DownloadJob) async throws {
        guard let folder = folderURL(currentFolderID) else { throw LibraryError.folderUnavailable }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: thumbnailFolder, withIntermediateDirectories: true)

        let postID = UUID()
        let stamp = Date.now
        var added: [LibraryItem] = []
        for (index, file) in files.enumerated() {
            let name = uniqueFilename(
                base: Self.baseName(platform: job.platform, title: job.title, date: stamp,
                                    index: files.count > 1 ? index + 1 : nil),
                ext: file.url.pathExtension, in: folder)
            let destination = folder.appending(path: name)
            try FileManager.default.moveItem(at: file.url, to: destination)

            let kind: MediaKind = file.kind == .video ? .video : .image
            let saved = SavedFile(url: destination, kind: file.kind)
            let item = LibraryItem(
                id: UUID(), postID: postID, link: job.link, platform: job.platform, title: job.title,
                kind: kind, folderID: currentFolderID, filename: name,
                duration: kind == .video ? await MediaFixer.duration(of: destination) : nil,
                createdAt: stamp)
            if let thumbnail = await MediaFixer.thumbnail(for: saved, maxPixels: 480) {
                try? thumbnail.write(to: thumbnailURL(for: item))
            }
            added.append(item)
        }
        items.insert(contentsOf: added, at: 0)
        save()
    }

    func delete(_ item: LibraryItem) {
        if let url = fileURL(for: item) {
            try? FileManager.default.removeItem(at: url)
        }
        try? FileManager.default.removeItem(at: thumbnailURL(for: item))
        thumbnailCache.removeObject(forKey: item.id as NSUUID)
        items.removeAll { $0.id == item.id }
        save()
    }

    func deleteAll() {
        for item in items {
            if let url = fileURL(for: item) { try? FileManager.default.removeItem(at: url) }
        }
        try? FileManager.default.removeItem(at: thumbnailFolder)
        thumbnailCache.removeAllObjects()
        items = []
        save()
    }

    func thumbnail(for item: LibraryItem) -> UIImage? {
        if let cached = thumbnailCache.object(forKey: item.id as NSUUID) { return cached }
        guard let image = UIImage(contentsOfFile: thumbnailURL(for: item).path) else { return nil }
        thumbnailCache.setObject(image, forKey: item.id as NSUUID)
        return image
    }

    var totalBytes: Int64 {
        items.reduce(0) { total, item in
            let size = fileURL(for: item).flatMap {
                try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize
            } ?? 0
            return total + Int64(size)
        }
    }

    /// Drops entries whose file was deleted in the Files app.
    func removeMissingFiles() {
        let before = items.count
        items.removeAll { item in
            guard let url = fileURL(for: item) else { return false }  // folder offline: keep
            return !FileManager.default.fileExists(atPath: url.path)
        }
        if items.count != before { save() }
    }

    // MARK: Private

    private func thumbnailURL(for item: LibraryItem) -> URL {
        thumbnailFolder.appending(path: "\(item.id.uuidString).jpg")
    }

    private func save() {
        try? FileManager.default.createDirectory(at: supportFolder, withIntermediateDirectories: true)
        let index = Index(items: items, folders: folders, currentFolderID: currentFolderID)
        try? JSONEncoder().encode(index).write(to: indexURL, options: .atomic)
    }

    private func uniqueFilename(base: String, ext: String, in folder: URL) -> String {
        var name = "\(base).\(ext)"
        var counter = 2
        while FileManager.default.fileExists(atPath: folder.appending(path: name).path) {
            name = "\(base) \(counter).\(ext)"
            counter += 1
        }
        return name
    }

    /// e.g. "TikTok – Post by someone – 2026-11-30 at 14.05.09 (2)"
    private static func baseName(platform: Platform, title: String, date: Date, index: Int?) -> String {
        let cleaned = title
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t"))
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shortTitle = String(cleaned.prefix(60)).trimmingCharacters(in: .whitespaces)
        let stamp = date.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: .current, calendar: .current))
        var parts = [platform.name]
        if !shortTitle.isEmpty, shortTitle != platform.name { parts.append(shortTitle) }
        parts.append(stamp)
        let base = parts.joined(separator: " – ")
        return index.map { "\(base) (\($0))" } ?? base
    }

    private struct Index: Codable {
        var items: [LibraryItem]
        var folders: [SaveFolder]
        var currentFolderID: UUID?
    }
}

enum LibraryError: LocalizedError {
    case folderUnavailable

    var errorDescription: String? {
        "The save folder isn't available. Choose another one in Settings."
    }
}
