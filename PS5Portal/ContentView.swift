import SwiftUI

enum SidebarItem: Hashable {
    case console
    case settings
    case about
}

private enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var appAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

struct ContentView: View {
    let model: PortalModel
    let updater: PortalUpdater
    @Binding var selection: SidebarItem?
    @AppStorage("appearanceMode") private var appearance: AppearanceMode = .system

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Label(model.active == nil ? "Login" : "Dashboard", systemImage: "playstation.logo")
                    .tag(SidebarItem.console)
                Section {
                    Label("Settings", systemImage: "slider.horizontal.3")
                        .badge(updater.hasUpdate ? 1 : 0)
                        .tag(SidebarItem.settings)
                    Label {
                        Text("About")
                    } icon: {
                        Image(nsImage: NSApplication.shared.applicationIconImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                    }
                    .tag(SidebarItem.about)
                }
            }
            .navigationTitle("PS5 Portal")
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let active = model.active {
                    HStack(spacing: 8) {
                        if let data = model.avatar, let image = NSImage(data: data) {
                            Image(nsImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 28, height: 28)
                                .clipShape(Circle())
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        Text(model.username ?? "PS5 User")
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(model.username ?? "PS5 User")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            selection = .console
                            Task { await model.logout() }
                        } label: {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .frame(width: 24, height: 28)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Log Out")
                        .help("Log out of PS5 Portal")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .task(id: active.ip) { await model.loadProfile(ip: active.ip) }
                }
            }
            .navigationSplitViewColumnWidth(min: 185, ideal: 210, max: 280)
        } detail: {
            switch selection ?? .console {
            case .console:
                ConsoleView(model: model)
            case .settings:
                Form {
                    HStack {
                        Text("Appearance")
                        Spacer()
                        Picker("Appearance", selection: $appearance) {
                            ForEach(AppearanceMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize()
                    }
                    UpdateView(updater: updater)
                }
                .formStyle(.grouped)
                .navigationTitle("Settings")
            case .about:
                AboutView(engineVersion: model.engineVersion, updater: updater)
            }
        }
        .onChange(of: appearance, initial: true) { _, mode in
            // Clearing the AppKit override restores live system appearance updates.
            NSApplication.shared.appearance = mode.appAppearance
        }
    }
}
