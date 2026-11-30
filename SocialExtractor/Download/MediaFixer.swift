import AVFoundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Makes downloaded files acceptable to Photos and creates history thumbnails.
enum MediaFixer {
    /// Combines separate video and audio streams into one MP4 without re-encoding.
    static func merge(video: URL, audio: URL, into output: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: video)
        let audioAsset = AVURLAsset(url: audio)

        guard let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first else {
            throw FixError.unreadableVideo
        }
        let duration = try await videoAsset.load(.duration)
        let videoOut = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        try videoOut?.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: videoTrack, at: .zero)
        videoOut?.preferredTransform = try await videoTrack.load(.preferredTransform)

        if let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first {
            let audioDuration = try await audioAsset.load(.duration)
            let audioOut = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            try audioOut?.insertTimeRange(
                CMTimeRange(start: .zero, duration: min(duration, audioDuration)), of: audioTrack, at: .zero)
        }

        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw FixError.exportFailed
        }
        try? FileManager.default.removeItem(at: output)
        export.outputURL = output
        export.outputFileType = .mp4
        await export.export()
        guard export.status == .completed else { throw export.error ?? FixError.exportFailed }
    }

    /// Many apps can't open WebP or AVIF when shared; convert those to JPEG.
    static func photosCompatibleImage(_ url: URL) throws -> URL {
        let ext = url.pathExtension.lowercased()
        guard !["jpg", "jpeg", "png", "heic"].contains(ext) else { return url }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw FixError.unreadableImage }
        let output = url.deletingPathExtension().appendingPathExtension("jpg")
        guard let destination = CGImageDestinationCreateWithURL(
            output as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw FixError.unreadableImage }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FixError.unreadableImage }
        try? FileManager.default.removeItem(at: url)
        return output
    }

    /// Fails if this iPhone can't show the picture (e.g. AV1 on older chips), so a
    /// sound-only file never ends up in the library.
    static func verifyPlayable(_ video: URL) async throws {
        let asset = AVURLAsset(url: video)
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              try await track.load(.isDecodable)
        else { throw FixError.unreadableVideo }
    }

    static func duration(of video: URL) async -> Double? {
        guard let time = try? await AVURLAsset(url: video).load(.duration), time.isNumeric else { return nil }
        return time.seconds
    }

    /// A small JPEG for the library grid.
    static func thumbnail(for file: SavedFile, maxPixels: Int = 240) async -> Data? {
        let image: CGImage?
        switch file.kind {
        case .image:
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ] as CFDictionary
            image = CGImageSourceCreateWithURL(file.url as CFURL, nil)
                .flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
        case .video:
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file.url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
            image = try? await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
        }
        return image.flatMap { UIImage(cgImage: $0).jpegData(compressionQuality: 0.8) }
    }

    enum FixError: LocalizedError {
        case unreadableVideo, unreadableImage, exportFailed

        var errorDescription: String? {
            switch self {
            case .unreadableVideo: "This video uses a format iPhone can't play."
            case .unreadableImage: "This image couldn't be converted for Photos."
            case .exportFailed: "Couldn't combine the video and its audio."
            }
        }
    }
}

struct SavedFile {
    enum Kind { case video, image }
    let url: URL
    let kind: Kind
}
