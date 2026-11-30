import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var signedIn: Set<Platform> = []
    @State private var signOutPlatform: Platform?
    @State private var engine: EngineInfo?
    @State private var updateMessage: String?
    @State private var isUpdating = false
    @State private var picksFolder = false
    @State private var folderError: String?
    @State private var confirmsDeleteAll = false

    var body: some View {
        let library = model.library

        NavigationStack {
            Form {
                Group {
                Section {
                    LabeledContent {
                        Text(library.currentFolderName)
                            .multilineTextAlignment(.trailing)
                    } label: {
                        Label("Folder", systemImage: "folder")
                    }
                    Button("Choose Folder…") { picksFolder = true }
                    if library.usesDefaultFolder {
                        Button("Show in Files") {
                            if let url = URL(string: "shareddocuments://" + Library.defaultFolderURL.path) {
                                openURL(url)
                            }
                        }
                    } else {
                        Button("Use On My iPhone") { library.useDefaultFolder() }
                    }
                } header: {
                    Text("Save Downloads To")
                } footer: {
                    Text(folderError ?? "New downloads go here. You can also find them in the Files app.")
                }

                Section {
                    ForEach(Platform.allCases) { platform in
                        Button {
                            if signedIn.contains(platform) {
                                signOutPlatform = platform
                            } else {
                                model.accountsPlatform = platform
                            }
                        } label: {
                            HStack {
                                Text(platform.name)
                                    .foregroundStyle(Color.primary)
                                Spacer()
                                Text(signedIn.contains(platform) ? "Signed In" : "Sign In")
                                    .foregroundStyle(signedIn.contains(platform) ? Color.secondary : Color.accentColor)
                            }
                        }
                    }
                } header: {
                    Text("Accounts")
                } footer: {
                    Text("Sign in to download posts that need an account. Your login stays on this iPhone.")
                }

                Section {
                    LabeledContent("yt-dlp", value: engine?.ytDlp ?? "—")
                    Button(action: checkForUpdates) {
                        HStack {
                            Text("Check for Updates")
                            Spacer()
                            if isUpdating { ProgressView() }
                        }
                    }
                    .disabled(isUpdating)
                } header: {
                    Text("Download Engine")
                } footer: {
                    Text(updateMessage ?? "Sites change often. Updating keeps downloads working.")
                }

                Section {
                    LabeledContent("Downloads") {
                        Text("\(library.items.count) · \(ByteCountFormatter.string(fromByteCount: library.totalBytes, countStyle: .file))")
                    }
                    Button("Delete All Downloads", role: .destructive) { confirmsDeleteAll = true }
                        .disabled(library.items.isEmpty)
                }

                Section {
                    LabeledContent("Version", value: appVersion)
                }
                }
                .listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
            .background(Color.canvas)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            signedIn = await CookieJar.shared.signedIn()
            engine = try? await EngineInfo.load()
        }
        .onChange(of: model.accountsPlatform) { _, platform in
            if platform == nil {
                Task { signedIn = await CookieJar.shared.signedIn() }
            }
        }
        .fileImporter(isPresented: $picksFolder, allowedContentTypes: [.folder]) { result in
            do {
                try library.useFolder(try result.get())
                folderError = nil
            } catch {
                folderError = "Couldn't use that folder. Try another one."
            }
        }
        .confirmationDialog(
            "Sign out of \(signOutPlatform?.name ?? "")?",
            isPresented: Binding(get: { signOutPlatform != nil }, set: { if !$0 { signOutPlatform = nil } }),
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) {
                guard let platform = signOutPlatform else { return }
                Task {
                    try? await CookieJar.shared.signOut(platform)
                    signedIn = await CookieJar.shared.signedIn()
                }
            }
        }
        .confirmationDialog("Delete all downloads?", isPresented: $confirmsDeleteAll, titleVisibility: .visible) {
            Button("Delete All", role: .destructive) { library.deleteAll() }
        } message: {
            Text("The files are removed from your library and from Files.")
        }
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private func checkForUpdates() {
        isUpdating = true
        updateMessage = nil
        Task {
            defer { isUpdating = false }
            do {
                switch try await EngineUpdate.run() {
                case .upToDate(let version):
                    updateMessage = "yt-dlp \(version) is the latest version."
                case .downloaded(let version):
                    updateMessage = "yt-dlp \(version) is ready. It's used the next time you open the app."
                }
            } catch {
                updateMessage = error.localizedDescription
            }
        }
    }
}
