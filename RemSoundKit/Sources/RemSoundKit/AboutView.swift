import SwiftUI

/// Modal "About" panel reached from the About button in the top-right of the main view.
/// States what the app is, shows its version, and links to the app's website and the
/// official Windows app. Andre Louis's full Mac port is linked from the website and the
/// README only, never from the app (user, 2026-10-24). VoiceOver-first, like the rest of the UI.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private let websiteURL = URL(string: "https://jonathan859.com/apps/remsoundapple")!
    private let windowsRepoURL = URL(string: "https://github.com/Ednunp/RemSound")!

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
                        linkLabel(title: "RemSound for Apple website",
                                  detail: "jonathan859.com/apps/remsoundapple",
                                  systemImage: "globe")
                    }
                    .accessibilityLabel("RemSound for Apple website")
                }

                Section {
                    Link(destination: windowsRepoURL) {
                        linkLabel(title: "RemSound for Windows",
                                  detail: "Ednunp/RemSound — the official app",
                                  systemImage: "pc")
                    }
                    .accessibilityLabel("Official RemSound for Windows source code on GitHub")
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
