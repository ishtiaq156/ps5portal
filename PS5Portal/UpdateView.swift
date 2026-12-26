import SwiftUI

struct UpdateView: View {
    let updater: PortalUpdater
    @State private var notes: String?

    var body: some View {
        Section("Software Update") {
            switch updater.state {
            case .idle:
                checkButton
            case .checking:
                ProgressView("Checking for updates…").controlSize(.small)
            case .current:
                HStack {
                    Label("PS5 Portal is up to date", systemImage: "checkmark.circle")
                    Spacer()
                    checkButton
                }
            case .available(let release):
                HStack {
                    Text("Version \(release.version) is available")
                    Spacer()
                    Button("Download") { updater.download(release) }
                }
                if !release.notes.isEmpty {
                    Button("Release Notes…") { notes = release.notes }
                }
            case .downloading(_, let progress):
                HStack {
                    ProgressView(value: progress) {
                        Text("Downloading update…")
                    }
                    Button("Cancel") { updater.cancel() }
                }
            case .ready(let update):
                HStack {
                    Text("Version \(update.release.version) is ready")
                    Spacer()
                    Button("Install & Restart") { updater.install(update) }
                }
            case .installing:
                ProgressView("Preparing to restart…").controlSize(.small)
            case .failed(let message):
                HStack {
                    Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Try Again") { Task { await updater.check() } }
                }
            }
        }
        .sheet(isPresented: Binding(get: { notes != nil }, set: { if !$0 { notes = nil } })) {
            ReleaseNotesView(title: "Release Notes", notes: notes ?? "")
        }
    }

    private var checkButton: some View {
        Button("Check for Updates…") { Task { await updater.check() } }
            .fixedSize()
    }
}

struct ReleaseNotesView: View {
    let title: String
    let notes: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    let lines = notes.components(separatedBy: .newlines)
                    ForEach(lines.indices, id: \.self) { index in
                        let line = lines[index]
                        if line.hasPrefix("## ") {
                            Text(line.dropFirst(3)).font(.headline)
                        } else if line.hasPrefix("- ") {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•").accessibilityHidden(true)
                                Text(line.dropFirst(2))
                            }
                        } else if !line.isEmpty && line != "# Changelog" {
                            Text(line)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(24)
        .frame(idealWidth: 460, idealHeight: 340)
    }
}
