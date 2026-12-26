import SwiftUI

struct ConsoleView: View {
    @Bindable var model: PortalModel
    @Environment(\.openURL) private var openURL
    @State private var showingIPSheet = false
    @State private var renaming: KnownConsole?
    @State private var newName = ""

    private var settingsIcon: Text {
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/System Settings.app")
        icon.size = NSSize(width: 17, height: 17)
        return Text(Image(nsImage: icon)).baselineOffset(-3)
    }

    private var portalIcon: Text {
        let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
        icon.size = NSSize(width: 17, height: 17)
        return Text(Image(nsImage: icon)).baselineOffset(-3)
    }

    private var privacyIcon: Text {
        Text(Image(systemName: "hand.raised.fill")).foregroundColor(.blue)
    }

    private var networkIcon: Text {
        Text(Image(systemName: "network")).foregroundColor(.cyan)
    }

    var body: some View {
        Form {
            if model.engineVersion == nil {
                if let error = model.startupError {
                    Label(error, systemImage: "exclamationmark.triangle")
                } else {
                    ProgressView("Preparing PS5 Portal…")
                }
            }
            if let access = model.networkAccess, access != .available {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "network.slash")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(access == .denied ? "Local Network Access Is Off" : "Network Unavailable")
                            .font(.headline)
                        Text("PS5 Portal needs access to your local network to find and connect to your PS5.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 10) {
                            GridRow(alignment: .firstTextBaseline) {
                                Text("1.").foregroundStyle(.secondary)
                                Text("In \(settingsIcon) System Settings, choose \(privacyIcon) **Privacy & Security**.")
                            }
                            GridRow(alignment: .firstTextBaseline) {
                                Text("2.").foregroundStyle(.secondary)
                                Text("Select \(networkIcon) **Local Network** and turn on \(portalIcon) **PS5 Portal**.")
                            }
                        }
                        .accessibilityRepresentation {
                            Text("1. In System Settings, choose Privacy & Security. 2. Select Local Network and turn on PS5 Portal.")
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 6)
                        Button("Open System Settings") {
                            openURL(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_LocalNetwork")!)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
            } else if let active = model.active {
                Section {
                    HStack {
                        consoleLabel(active.displayName, ip: active.ip)
                        Spacer()
                        options(for: active)
                    }
                    LabeledContent("Status", value: "Connected")
                    if let version = model.helperVersion {
                        LabeledContent("PS5 Helper", value: version)
                    }
                }
            } else if model.engineVersion != nil {
                if !model.known.isEmpty {
                    Section("Known Consoles") {
                        ForEach(model.known) { console in
                            HStack {
                                consoleLabel(console.displayName, ip: console.ip)
                                Spacer(minLength: 8)
                                loginButton(ip: console.ip)
                                options(for: console)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
                Section {
                    if model.isScanning {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Searching for PS5s…")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    } else if model.available.isEmpty {
                        Text(model.scanMessage ?? "No other consoles found.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.available) { console in
                        HStack {
                            consoleLabel(console.hostname ?? "PS5", ip: console.ip)
                            Spacer(minLength: 8)
                            if console.payload_port_open {
                                loginButton(ip: console.ip)
                            } else {
                                Text(console.power == "rest" ? "Rest mode" : "Helper needed")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                } header: {
                    Text("Available Consoles")
                } footer: {
                    HStack {
                        Spacer()
                        Button("Login via IP…") {
                            model.beginManualLogin()
                            showingIPSheet = true
                        }
                            .disabled(model.isBusy)
                    }
                }
            }
        }
        .onChange(of: model.networkAccess) { _, access in
            if access != .available { renaming = nil }
        }
        .sheet(item: $renaming) { console in
            VStack(alignment: .leading, spacing: 16) {
                Text("Rename Console").font(.headline)
                TextField("Console Name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = nil }
                        .keyboardShortcut(.cancelAction)
                    Button("Save") {
                        model.rename(console, to: newName)
                        renaming = nil
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24)
            .frame(idealWidth: 340)
        }
        .sheet(isPresented: $showingIPSheet) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Log In to a PS5").font(.headline)
                TextField("IP Address", text: $model.address, prompt: Text("IP Address"))
                    .textFieldStyle(.roundedBorder)
                    .disabled(model.isChecking)
                if !model.trimmedAddress.isEmpty && !model.hasValidAddress {
                    Label("Enter an IPv4 address, such as 192.168.1.25.", systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                Text("On your PS5, go to Settings → Network → Connection Status → View Connection Status and look for IP Address.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if model.loginTarget == nil {
                    connectionFeedback
                }
                HStack {
                    Spacer()
                    Button("Cancel") { showingIPSheet = false }
                        .keyboardShortcut(.cancelAction)
                    Button("Log In") { Task { await model.login() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.isBusy || !model.hasValidAddress)
                }
            }
            .padding(24)
            .frame(idealWidth: 390)
            .onChange(of: model.networkAccess) { _, access in
                if access != .available { showingIPSheet = false }
            }
            .onChange(of: model.active?.id) { _, id in
                if id != nil { showingIPSheet = false }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(model.active == nil ? "Login" : "Dashboard")
        .toolbar {
            if model.active == nil {
                ToolbarItem {
                    Button("Find PS5s", systemImage: "arrow.clockwise") {
                        Task { await model.scan() }
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .help("Refresh available consoles")
                    .disabled(model.networkAccess == .denied || model.isBusy || model.engineVersion == nil)
                }
            }
        }
    }

    private func consoleLabel(_ name: String, ip: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).fontWeight(.medium)
                .fixedSize(horizontal: false, vertical: true)
            Text(ip).font(.caption).foregroundStyle(.secondary)
            if model.loginTarget == ip {
                connectionFeedback
            }
        }
    }

    private func loginButton(ip: String) -> some View {
        Button("Log In") { Task { await model.login(ip: ip) } }
            .disabled(model.isBusy)
            .fixedSize()
    }

    private func options(for console: KnownConsole) -> some View {
        Menu {
            Button {
                model.toggleAutoLogin(console)
            } label: {
                if console.autoLogin {
                    Text("✓ Auto Login")
                } else {
                    Text("Auto Login")
                }
            }
            Button("Rename…") {
                newName = console.displayName
                renaming = console
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Options for \(console.displayName)")
        .help("Options for \(console.displayName)")
    }

    @ViewBuilder private var connectionFeedback: some View {
        if model.isChecking {
            ProgressView("Logging in…").controlSize(.small)
        } else if let status = model.consoleState {
            Text(status)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
