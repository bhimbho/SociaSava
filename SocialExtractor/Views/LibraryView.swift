import SwiftUI

/// The home screen: everything you've downloaded, with the link bar at the bottom.
struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var viewing: LibraryItem?
    @State private var showsSettings = false
    @State private var confirmsDeleteAll = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        @Bindable var model = model
        let library = model.library

        NavigationStack {
            ScrollView {
                if library.items.isEmpty && model.job == nil {
                    EmptyLibrary()
                        .containerRelativeFrame(.vertical) { height, _ in height * 0.8 }
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
                        if let job = model.job, job.isActive {
                            Section {
                                JobTile(job: job)
                            } header: {
                                SectionTitle("Downloading")
                            }
                        }
                        ForEach(sections(library.items), id: \.title) { section in
                            Section {
                                ForEach(section.items) { item in
                                    Button { viewing = item } label: {
                                        MediaTile(item: item, thumbnail: library.thumbnail(for: item))
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu { ItemActions(item: item) }
                                }
                            } header: {
                                SectionTitle(section.title)
                            }
                        }
                    }
                    .animation(.snappy, value: library.items)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.canvas)
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis") {
                        Button("Delete All…", systemImage: "trash", role: .destructive) {
                            confirmsDeleteAll = true
                        }
                    }
                    .disabled(library.items.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showsSettings = true }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                LinkBar()
            }
        }
        .fullScreenCover(item: $viewing) { item in
            MediaViewer(items: library.items, start: item)
                // The viewer draws its own black, so the library shows through while swiping down.
                .presentationBackground(.clear)
        }
        .confirmationDialog(
            library.items.count == 1 ? "Delete 1 download?" : "Delete all \(library.items.count) downloads?",
            isPresented: $confirmsDeleteAll, titleVisibility: .visible
        ) {
            Button("Delete All", role: .destructive) {
                withAnimation(.snappy) { library.deleteAll() }
            }
        } message: {
            Text("The files are removed from your library and from Files. This can't be undone.")
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView()
        }
        .sheet(item: $model.pendingChoice, onDismiss: cancelIfStillChoosing) { choice in
            ResultSheet(choice: choice)
        }
        .sheet(item: $model.accountsPlatform, onDismiss: retryAfterSignIn) { platform in
            LoginSheet(platform: platform)
        }
        .sensoryFeedback(.success, trigger: model.completedCount)
        #if DEBUG
        // Testing aids: launch with `-openFirst YES` or `-openSettings YES`.
        .task {
            if UserDefaults.standard.bool(forKey: "openFirst") { viewing = library.items.first }
            if UserDefaults.standard.bool(forKey: "openSettings") { showsSettings = true }
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            library.removeMissingFiles()
        }
    }

    private func cancelIfStillChoosing() {
        if model.job?.state == .choosing { model.cancel() }
    }

    private func retryAfterSignIn() {
        if case .failed(_, needsSignIn: true) = model.job?.state { model.retry() }
    }

    private struct DaySection {
        let title: String
        let items: [LibraryItem]
    }

    private func sections(_ items: [LibraryItem]) -> [DaySection] {
        let calendar = Calendar.current
        var sections: [DaySection] = []
        for item in items {
            let title: String
            if calendar.isDateInToday(item.createdAt) {
                title = "Today"
            } else if calendar.isDateInYesterday(item.createdAt) {
                title = "Yesterday"
            } else if calendar.isDate(item.createdAt, equalTo: .now, toGranularity: .year) {
                title = item.createdAt.formatted(.dateTime.weekday(.wide).month().day())
            } else {
                title = item.createdAt.formatted(.dateTime.month().day().year())
            }
            if sections.last?.title == title {
                sections[sections.count - 1] = DaySection(title: title, items: sections[sections.count - 1].items + [item])
            } else {
                sections.append(DaySection(title: title, items: [item]))
            }
        }
        return sections
    }
}

private struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 8)
    }
}

private struct EmptyLibrary: View {
    var body: some View {
        ContentUnavailableView {
            Label {
                Text("No Downloads")
            } icon: {
                Image(systemName: "square.and.arrow.down")
                    .foregroundStyle(.tint)
            }
        } description: {
            Text("Copy a link from Instagram, Facebook, X or TikTok, then tap Paste.")
        }
    }
}

/// Share, copy and delete actions, used by the grid's context menu and the viewer.
struct ItemActions: View {
    @Environment(AppModel.self) private var model
    let item: LibraryItem

    var body: some View {
        if let url = model.library.fileURL(for: item) {
            ShareLink(item: url)
        }
        Button("Copy Link", systemImage: "link") {
            UIPasteboard.general.string = item.link
        }
        if let original = URL(string: item.link) {
            Link(destination: original) {
                Label("Open in \(item.platform.name)", systemImage: "arrow.up.right")
            }
        }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) {
            model.library.delete(item)
        }
    }
}

#Preview("Empty") {
    LibraryView().environment(AppModel())
}
