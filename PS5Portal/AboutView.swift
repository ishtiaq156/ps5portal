import SwiftUI

struct AboutView: View {
    let engineVersion: String?
    let updater: PortalUpdater
    @State private var showingChangelog = false

    private var changelog: String {
        guard let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "Changelog unavailable." }
        return text
    }

    private var projectURL: URL {
        URL(string: "https://github.com/phantomptr/ps5upload")!
    }

    private var revision: String {
        engineVersion.map { "v\($0)" } ?? "HEAD"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 6) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable()
                        .frame(width: 96, height: 96)
                        .accessibilityHidden(true)
                    Text("PS5 Portal")
                        .font(.title.weight(.semibold))
                    HStack(spacing: 6) {
                        Text("Version \(PortalRelease.installedVersion)")
                            .textSelection(.enabled)
                        Button {
                            Task { await updater.check() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Check for Updates")
                        .help("Check for Updates")
                        .disabled(!updater.canCheck)
                    }
                    .foregroundStyle(.secondary)
                    UpdateView(updater: updater)
                    HStack(spacing: 16) {
                        Link("GitHub", destination: PortalRelease.repository)
                        Button("Changelog…") { showingChangelog = true }
                            .buttonStyle(.link)
                    }
                    .padding(.top, 4)
                }

                Divider().frame(maxWidth: 300)

                VStack(spacing: 8) {
                    Text("PS5Upload Engine")
                        .font(.headline)
                    Text(engineVersion.map { "Version \($0)" } ?? "Starting…")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Text("Developed by phantomptr and the PS5Upload contributors.")
                        .multilineTextAlignment(.center)
                    HStack(spacing: 16) {
                        Link("PS5Upload Source", destination: projectURL.appendingPathComponent("tree/\(revision)"))
                        Link("GPL v3 License", destination: projectURL.appendingPathComponent("blob/\(revision)/LICENSE"))
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: 420)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showingChangelog) {
            ReleaseNotesView(title: "Changelog", notes: changelog)
        }
        .navigationTitle("About")
    }
}
