import SwiftUI

/// The floating bar at the bottom: a link field, Paste when it's empty, Download
/// when it isn't, plus a one-line notice when something went wrong.
struct LinkBar: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var model = model

        VStack(alignment: .leading, spacing: 10) {
            if let job = model.job, case .failed(let message, let needsSignIn) = job.state {
                Notice(message: message, actionTitle: needsSignIn ? "Sign In" : "Retry") {
                    if needsSignIn { model.accountsPlatform = job.platform } else { model.retry() }
                } dismiss: {
                    model.dismissJob()
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if showsUnsupportedHint {
                Text("Only Instagram, Facebook, X and TikTok links work.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }

            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Paste a link", text: $model.link)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($focused)
                        .onSubmit(download)
                    if !model.link.isEmpty {
                        Button("Clear", systemImage: "xmark.circle.fill") { model.link = "" }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 50)
                .floatingSurface(in: .capsule)

                if model.link.isEmpty {
                    PasteButton(payloadType: String.self) { strings in
                        Task { @MainActor in model.paste(strings) }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                } else {
                    DownloadButton(enabled: model.canStart, action: download)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .animation(.snappy, value: model.job?.state)
        .animation(.snappy, value: model.link.isEmpty)
    }

    private var showsUnsupportedHint: Bool {
        let text = model.link.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.contains(".") && Platform(link: text) == nil
    }

    private func download() {
        focused = false
        model.start()
    }
}

private struct DownloadButton: View {
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, *) {
            Button(action: action) {
                Image(systemName: "arrow.down")
                    .font(.body.weight(.semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .disabled(!enabled)
            .accessibilityLabel("Download")
        } else {
            Button(action: action) {
                Image(systemName: "arrow.down")
                    .font(.body.weight(.semibold))
                    .frame(width: 50, height: 50)
                    .foregroundStyle(.white)
                    .background(enabled ? Color.accentColor : Color(.systemGray3), in: .circle)
            }
            .disabled(!enabled)
            .accessibilityLabel("Download")
        }
    }
}

private struct Notice: View {
    let message: String
    let actionTitle: String
    let action: () -> Void
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(message)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(actionTitle, action: action)
                .font(.subheadline.weight(.semibold))
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .floatingSurface(in: .rect(cornerRadius: 20))
    }
}

extension View {
    /// Liquid Glass on iOS 26+, a material with a soft shadow before that.
    @ViewBuilder
    func floatingSurface(in shape: some Shape) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        }
    }
}
