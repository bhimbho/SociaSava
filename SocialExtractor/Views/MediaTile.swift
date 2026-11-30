import SwiftUI

/// A grid cell for one downloaded file.
struct MediaTile: View {
    let item: LibraryItem
    let thumbnail: UIImage?

    var body: some View {
        TileFrame {
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFill()
            } else {
                Image(systemName: item.kind == .video ? "video" : "photo")
                    .foregroundStyle(.tertiary)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if item.kind == .video, let duration = item.duration {
                Text(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .padding(6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(item.kind == .video ? "Video" : "Photo"), \(item.title)")
        .accessibilityAddTraits(.isButton)
    }
}

/// The download in progress, in the same shape as a finished tile.
struct JobTile: View {
    @Environment(AppModel.self) private var model
    let job: DownloadJob

    var body: some View {
        TileFrame {
            AsyncImage(url: job.previewURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.clear
            }
            .opacity(0.45)
        }
        .overlay {
            VStack(spacing: 10) {
                switch job.state {
                case .downloading(let fraction):
                    ProgressRing(fraction: fraction)
                case .choosing:
                    Image(systemName: "square.stack")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                default:
                    ProgressView()
                        .frame(width: 34, height: 34)
                }
                Text(status)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .overlay(alignment: .topTrailing) {
            if job.state != .finishing {
                Button("Cancel", systemImage: "xmark", action: model.cancel)
                    .labelStyle(.iconOnly)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .contentShape(.rect)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Downloading \(job.title)")
    }

    private var status: String {
        switch job.state {
        case .resolving: "Reading link…"
        case .choosing: "Choose items"
        case .downloading(let fraction): fraction.formatted(.percent.precision(.fractionLength(0)))
        default: "Finishing…"
        }
    }
}

private struct TileFrame<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        // Portrait cells suit vertical video, which is most of what these apps post.
        Color.fill
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay { content }
            .clipped()
            .contentShape(.rect)
    }
}

private struct ProgressRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 3)
            Circle()
                .trim(from: 0, to: max(0.02, fraction))
                .stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.2), value: fraction)
        }
        .frame(width: 34, height: 34)
        .accessibilityValue(fraction.formatted(.percent.precision(.fractionLength(0))))
    }
}
