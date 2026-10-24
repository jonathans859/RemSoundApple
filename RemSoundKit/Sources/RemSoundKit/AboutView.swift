import SwiftUI

/// Modal "About" panel reached from the About button in the top-right of the main view.
/// States what the app is, shows its version, and links to the app's website, then the other
/// versions — the official Windows app and Andre Louis's full Mac port (the home for what we
/// leave out for simplicity). VoiceOver-first, like the rest of the UI.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private let websiteURL = URL(string: "https://jonathan859.com/apps/remsoundapple")!
    private let windowsRepoURL = URL(string: "https://github.com/Ednunp/RemSound")!
    /// The full Mac port — where we send people for the features this app leaves out.
    private let fullMacRepoURL = URL(string: "https://github.com/OnjLouis/RemSound-Mac")!

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("RemSound")
                            .font(.title2).bold()
                            .accessibilityAddTraits(.isHeader)
                        Text("Receive and send RemSound audio on your Apple devices.")
                            .foregroundStyle(.secondary)
                        if let version = versionText {
                            Text(version)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Link(destination: websiteURL) {
                        linkLabel(title: "Website",
                                  detail: "jonathan859.com/apps/remsoundapple",
                                  systemImage: "globe")
                    }
                    .accessibilityLabel("RemSound website")
                }

                Section {
                    Link(destination: windowsRepoURL) {
                        linkLabel(title: "RemSound for Windows",
                                  detail: "Ednunp/RemSound — the official app",
                                  systemImage: "pc")
                    }
                    .accessibilityLabel("Official RemSound for Windows source code on GitHub")

                    Link(destination: fullMacRepoURL) {
                        linkLabel(title: "RemSound for Mac by Andre Louis",
                                  detail: "Recording, DAW plugins, metronome, system audio",
                                  systemImage: "desktopcomputer")
                    }
                    .accessibilityLabel("RemSound for Mac by Andre Louis on GitHub: recording, DAW plugins, metronome and system audio")
                } header: {
                    Text("Other versions")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("About")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func linkLabel(title: String, detail: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "arrow.up.right")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private var versionText: String? {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String else { return nil }
        if let build = info?["CFBundleVersion"] as? String, build != short {
            return "Version \(short) (build \(build))"
        }
        return "Version \(short)"
    }
}
