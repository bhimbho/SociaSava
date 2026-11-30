import AVKit
import SwiftUI

/// Full-screen, swipeable viewer for library items.
struct MediaViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selection: UUID
    @State private var confirmsDelete = false
    @State private var dragOffset: CGSize = .zero
    @State private var isZoomed = false
    private let itemIDs: Set<UUID>

    init(items: [LibraryItem], start: LibraryItem) {
        itemIDs = Set(items.map(\.id))
        _selection = State(initialValue: start.id)
    }

    /// Live from the library, so deletes show up immediately.
    private var items: [LibraryItem] {
        model.library.items.filter { itemIDs.contains($0.id) }
    }

    private var current: LibraryItem? {
        items.first { $0.id == selection }
    }

    var body: some View {
        let library = model.library

        TabView(selection: $selection) {
            ForEach(items) { item in
                MediaPage(
                    item: item, url: library.fileURL(for: item), isCurrent: item.id == selection,
                    isZoomed: $isZoomed)
                    .tag(item.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        // The media stays between the bars so the video player's own controls
        // (AirPlay, picture in picture) don't sit under them.
        .safeAreaInset(edge: .top, spacing: 0) { topBar.opacity(chromeOpacity) }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar.opacity(chromeOpacity) }
        .scaleEffect(1 - dragProgress * 0.2)
        .offset(dragOffset)
        // Applied after the offset, so the backdrop stays put and fades to reveal the library.
        .background { Color.black.opacity(1 - dragProgress).ignoresSafeArea() }
        .simultaneousGesture(swipeDownToClose)
        .preferredColorScheme(.dark)
        .confirmationDialog(deletePrompt, isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: deleteCurrent)
        }
    }

    // MARK: Swipe down to close

    /// 0 at rest, 1 once dragged far enough that the backdrop is gone.
    private var dragProgress: Double {
        min(1, max(0, dragOffset.height / 320))
    }

    private var chromeOpacity: Double {
        max(0, 1 - dragProgress * 3)
    }

    private var swipeDownToClose: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                guard !isZoomed else { return }
                // Only start for a mostly-downward drag, so paging sideways still works.
                if dragOffset == .zero {
                    let t = value.translation
                    guard t.height > 0, t.height > abs(t.width) * 1.2 else { return }
                }
                dragOffset = value.translation
            }
            .onEnded { value in
                guard dragOffset != .zero else { return }
                if value.translation.height > 110 || value.predictedEndTranslation.height > 380 {
                    dismiss()
                } else {
                    withAnimation(.snappy) { dragOffset = .zero }
                }
            }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)

            VStack(spacing: 1) {
                Text(current?.title ?? "")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let current {
                    Text("\(current.platform.name) · \(current.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)

            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 8)
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private var bottomBar: some View {
        if let current {
            HStack {
                if let url = model.library.fileURL(for: current) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share")
                }
                Spacer()
                Menu {
                    Button("Copy Link", systemImage: "link") { UIPasteboard.general.string = current.link }
                    if let original = URL(string: current.link) {
                        Link(destination: original) {
                            Label("Open in \(current.platform.name)", systemImage: "arrow.up.right")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
                Spacer()
                Button("Delete", systemImage: "trash") { confirmsDelete = true }
                    .labelStyle(.iconOnly)
            }
            .font(.title3)
            .foregroundStyle(.white)
            .frame(height: 44)
            .padding(.horizontal, 28)
            .padding(.bottom, 4)
        }
    }

    private var deletePrompt: String {
        current?.kind == .video
            ? "This video will be deleted from your library and from Files."
            : "This photo will be deleted from your library and from Files."
    }

    private func deleteCurrent() {
        guard let current, let index = items.firstIndex(of: current) else { return }
        let remaining = items
        model.library.delete(current)
        if remaining.count <= 1 {
            dismiss()
        } else {
            selection = remaining[index == remaining.count - 1 ? index - 1 : index + 1].id
        }
    }
}

private struct MediaPage: View {
    let item: LibraryItem
    let url: URL?
    let isCurrent: Bool
    @Binding var isZoomed: Bool

    var body: some View {
        switch (item.kind, url) {
        case (.video, let url?):
            VideoPage(url: url, isCurrent: isCurrent)
        case (.image, let url?):
            ZoomableImage(url: url, isZoomed: $isZoomed)
        default:
            ContentUnavailableView("File Not Available", systemImage: "exclamationmark.triangle",
                                   description: Text("It may have been moved or deleted in Files."))
        }
    }
}

private struct VideoPage: View {
    let url: URL
    let isCurrent: Bool
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .onAppear {
                if player == nil { player = AVPlayer(url: url) }
                if isCurrent { player?.play() }
            }
            .onChange(of: isCurrent) { _, current in
                if current { player?.play() } else { player?.pause() }
            }
            .onDisappear { player?.pause() }
    }
}

private struct ZoomableImage: View {
    let url: URL
    @Binding var isZoomed: Bool
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var committedScale: CGFloat = 1

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { scale = max(1, committedScale * $0.magnification) }
                            .onEnded { _ in committedScale = scale }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.snappy) {
                            scale = scale > 1 ? 1 : 2.5
                            committedScale = scale
                        }
                    }
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: scale) { _, scale in isZoomed = scale > 1 }
        .task(id: url) {
            image = await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: url.path) }.value
        }
    }
}
