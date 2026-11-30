import AVFoundation
import SwiftUI

@main
struct SocialExtractorApp: App {
    @State private var model = AppModel()

    init() {
        PythonEngine.shared.warmUp()
        // Play video sound even with the silent switch on.
        try? AVAudioSession.sharedInstance().setCategory(.playback)
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(model)
                #if DEBUG
                // Testing aid: launch with `-autoLink <url>` to start a download.
                .task {
                    if let link = UserDefaults.standard.string(forKey: "autoLink") { model.start(link: link) }
                }
                #endif
        }
    }
}
