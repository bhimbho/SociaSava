import SwiftUI

/// Pick which items of a carousel to download.
struct ResultSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let choice: PendingChoice
    @State private var selected: Set<Int>

    init(choice: PendingChoice) {
        self.choice = choice
        _selected = State(initialValue: Set(choice.post.items.indices))
    }

    private var items: [MediaItem] { choice.post.items }
    private var allSelected: Bool { selected.count == items.count }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(items.indices, id: \.self) { index in
                        PreviewTile(item: items[index], isSelected: selected.contains(index))
                            .onTapGesture { toggle(index) }
                            .accessibilityElement()
                            .accessibilityLabel(items[index].type == .video ? "Video \(index + 1)" : "Photo \(index + 1)")
                            .accessibilityAddTraits(selected.contains(index) ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
            }
            .background(Color.canvas)
            .navigationTitle(choice.post.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(allSelected ? "Select None" : "Select All") {
                        selected = allSelected ? [] : Set(items.indices)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    model.keep(choice, items: selected.sorted().map { items[$0] })
                } label: {
                    Text(selected.count == 1 ? "Download 1 Item" : "Download \(selected.count) Items")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .prominentStyle()
                .disabled(selected.isEmpty)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.canvas)
    }

    private func toggle(_ index: Int) {
        if selected.contains(index) { selected.remove(index) } else { selected.insert(index) }
    }
}

private struct PreviewTile: View {
    let item: MediaItem
    let isSelected: Bool

    var body: some View {
        Color.fill
            .aspectRatio(3 / 4, contentMode: .fit)
            .overlay {
                AsyncImage(url: item.previewURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: item.type == .video ? "video" : "photo")
                        .foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if item.type == .video {
                    Label(durationText, systemImage: "play.fill")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 2)
                        .padding(8)
                }
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, isSelected ? Color.accentColor : .black.opacity(0.2))
                    .shadow(color: .black.opacity(0.25), radius: 2)
                    .padding(8)
            }
            .opacity(isSelected ? 1 : 0.55)
            .clipShape(.rect(cornerRadius: 10))
            .contentShape(.rect)
            .animation(.snappy(duration: 0.2), value: isSelected)
    }

    private var durationText: String {
        guard let duration = item.duration else { return "" }
        return Duration.seconds(duration).formatted(.time(pattern: .minuteSecond))
    }
}

extension View {
    /// The app's primary button: glass on iOS 26+, filled before that.
    @ViewBuilder
    func prominentStyle() -> some View {
        if #available(iOS 26, *) {
            buttonStyle(.glassProminent).controlSize(.large)
        } else {
            buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        }
    }
}
