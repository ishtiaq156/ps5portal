import Darwin
import Foundation
import Observation

struct KnownConsole: Codable, Identifiable {
    let ip: String
    var name: String?
    var autoLogin = false
    var id: String { ip }
    var displayName: String { name ?? "PS5" }
}

@MainActor @Observable
final class PortalModel {
    static let shared = PortalModel()
    private(set) var known: [KnownConsole] = []
    private var activeIP: String?
    var active: KnownConsole? { known.first { $0.ip == activeIP } }
    private(set) var helperVersion: String?
    private(set) var username: String?
    private(set) var avatar: Data?
    var address = "" {
        didSet {
            if address != oldValue && loginTarget == nil { consoleState = nil }
        }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: "knownConsoles"),
           let saved = try? JSONDecoder().decode([KnownConsole].self, from: data) {
            known = saved
        } else if let previous = UserDefaults.standard.string(forKey: "consoleAddress") {
            address = previous
            guard hasValidAddress else { return }
            // Earlier versions saved this preference only after a successful status check.
            known = [KnownConsole(ip: trimmedAddress, name: nil)]
            saveKnown()
        }
    }

    private func saveKnown() {
        guard let data = try? JSONEncoder().encode(known) else { return }
        UserDefaults.standard.set(data, forKey: "knownConsoles")
    }

    func rename(_ console: KnownConsole, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = known.firstIndex(where: { $0.id == console.id }) else { return }
        known[index].name = trimmed
        saveKnown()
    }

    func toggleAutoLogin(_ console: KnownConsole) {
        let enable = !known.contains { $0.id == console.id && $0.autoLogin }
        for index in known.indices {
            known[index].autoLogin = known[index].id == console.id && enable
        }
        saveKnown()
    }

    var available: [DiscoveredConsole] {
        discovered.filter { candidate in !known.contains { $0.ip == candidate.ip } }
    }

    var trimmedAddress: String {
        address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasValidAddress: Bool {
        var parsed = in_addr()
        return inet_pton(AF_INET, trimmedAddress, &parsed) == 1
    }

    private(set) var startupError: String?
    private(set) var consoleState: String?
    private(set) var loginTarget: String?
    private(set) var engineVersion: String?
    private(set) var isChecking = false
    private(set) var isScanning = false
    private(set) var discovered: [DiscoveredConsole] = []
    private(set) var scanMessage: String?
    private(set) var networkAccess: LocalNetwork.Access?
    private var pendingDiscovery = false
    var isBusy: Bool { isChecking || isScanning }
    private var accessMonitor: LocalNetwork?
    private var accessWatch: Task<Void, Never>?
    private var accessGeneration = 0

    private var process: Process?
    private let client = EngineClient(baseURL: URL(string: "http://127.0.0.1:19133/")!)

    func start() async {
        guard process == nil else { return }
        startupError = nil
        do {
            guard let binary = Bundle.main.url(forResource: "ps5upload-engine", withExtension: nil) else {
                throw EngineError.missingBinary
            }
            guard let marker = Bundle.main.url(forResource: "engine-version", withExtension: "txt") else {
                throw EngineError.missingBinary
            }
            let expected = try String(contentsOf: marker, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            ).appending(path: "PS5Portal", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            guard client.portAvailable() else {
                startupError = "The local engine port is in use. Quit other copies of PS5 Portal and try again."
                return
            }
            let engine = Process()
            engine.executableURL = binary
            engine.environment = ProcessInfo.processInfo.environment.merging([
                "PS5UPLOAD_DATA_DIR": support.path,
                "PS5UPLOAD_BIND_LOOPBACK": "1",
                "PS5UPLOAD_ENGINE_PORT": String(client.port)
            ]) { _, new in new }
            engine.standardOutput = FileHandle.nullDevice
            engine.standardError = FileHandle.nullDevice
            engine.terminationHandler = { [weak self] child in
                Task { @MainActor in
                    guard let self, self.process === child else { return }
                    self.stop()
                    self.startupError = "PS5 Portal’s engine stopped. Quit and reopen the app."
                }
            }
            try engine.run()
            process = engine
            for _ in 0..<40 {
                guard engine.isRunning, process === engine else { return }
                if let version = try? await client.version().version, version == expected, engine.isRunning {
                    engineVersion = version
                    if let preferred = known.first(where: { $0.autoLogin }) {
                        await login(ip: preferred.ip)
                    }
                    if active == nil { await scan() }
                    return
                }
                try await Task.sleep(for: .milliseconds(250))
            }
            throw EngineError.didNotStart
        } catch {
            stop()
            startupError = "PS5 Portal couldn’t start. Quit and reopen the app."
        }
    }

    func beginManualLogin() {
        loginTarget = nil
        consoleState = nil
        address = known.first?.ip ?? ""
    }

    func login(ip: String? = nil) async {
        guard !isBusy, engineVersion != nil, active == nil else { return }
        guard ip != nil || hasValidAddress else { return }
        let trimmed = ip ?? trimmedAddress
        loginTarget = ip
        consoleState = nil
        isChecking = true
        defer {
            isChecking = false
            resumeDiscoveryIfNeeded()
        }
        pendingDiscovery = false
        guard await checkAccess() else { return }
        let generation = accessGeneration
        do {
            let status = try await client.status(address: trimmed)
            guard generation == accessGeneration else { return }
            if let version = status.version, !version.isEmpty, status.error == nil {
                let match = discovered.first { $0.ip == trimmed }
                let name = match?.hostname
                let saved = known.first { $0.ip == trimmed } ?? KnownConsole(ip: trimmed, name: name)
                known.removeAll { $0.ip == trimmed }
                known.insert(saved, at: 0)
                saveKnown()
                address = trimmed
                helperVersion = version
                activeIP = saved.ip
            } else {
                consoleState = status.message ?? status.error ?? "The PS5 did not respond. Check that its helper is running."
            }
        } catch {
            guard generation == accessGeneration else { return }
            consoleState = "Couldn’t connect. Check the IP address and make sure the PS5 helper is running."
        }
    }

    func loadProfile(ip: String) async {
        guard let profile = try? await client.profile(address: ip),
              profile.uid != 0, !Task.isCancelled, activeIP == ip else { return }
        let name = profile.username.trimmingCharacters(in: .whitespacesAndNewlines)
        username = name.isEmpty ? nil : name
        let image = try? await client.avatar(address: ip, uid: profile.uid)
        guard !Task.isCancelled, activeIP == ip else { return }
        avatar = image
    }

    private func clearSession() {
        activeIP = nil
        helperVersion = nil
        username = nil
        avatar = nil
    }

    func logout() async {
        clearSession()
        await scan()
    }

    func scan() async {
        guard engineVersion != nil, !isBusy, active == nil else { return }
        isScanning = true
        scanMessage = nil
        defer {
            isScanning = false
            resumeDiscoveryIfNeeded()
        }
        discovered = []
        pendingDiscovery = true
        guard await checkAccess() else { return }
        let generation = accessGeneration
        pendingDiscovery = false
        do {
            let result = try await client.discover()
            guard generation == accessGeneration else { return }
            var seen = Set<String>()
            discovered = result.candidates.filter {
                $0.likely_ps5 && $0.ip != "127.0.0.1" && $0.ip != "::1" && seen.insert($0.ip).inserted
            }
            for index in known.indices where known[index].name == nil {
                let ip = known[index].ip
                if let name = discovered.first(where: { $0.ip == ip })?.hostname, !name.isEmpty {
                    known[index].name = name
                    saveKnown()
                }
            }
            if !result.ok {
                scanMessage = result.error ?? "The network scan could not finish."
            } else if discovered.isEmpty && known.isEmpty {
                scanMessage = "No PS5 found. Check that your PS5 is on the same network, or choose Login via IP… to enter its IP address."
            }
        } catch {
            guard generation == accessGeneration else { return }
            scanMessage = "Could not scan the local network: \(error.localizedDescription)"
        }
    }

    private func resumeDiscoveryIfNeeded() {
        guard pendingDiscovery, networkAccess == .available, !isBusy else { return }
        pendingDiscovery = false
        Task { await scan() }
    }

    private func updateAccess(_ access: LocalNetwork.Access) {
        guard networkAccess != access else { return }
        let wasAvailable = networkAccess == .available
        networkAccess = access
        if access == .available {
            resumeDiscoveryIfNeeded()
            return
        }
        if wasAvailable { pendingDiscovery = true }
        accessGeneration += 1
        clearSession()
        discovered = []
        loginTarget = nil
        scanMessage = nil
        consoleState = nil
    }

    private func checkAccess() async -> Bool {
        accessMonitor?.stop()
        let monitor = LocalNetwork()
        accessMonitor = monitor
        let access = await monitor.check { [weak self, weak monitor] access in
            guard let self, let monitor, self.accessMonitor === monitor else { return }
            self.updateAccess(access)
        }
        guard accessMonitor === monitor else { return false }
        updateAccess(access)
        if accessWatch == nil {
            // A ready UDP path may not emit a revocation event. Recheck without sending traffic.
            accessWatch = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard let self, !Task.isCancelled else { return }
                    if !self.isBusy && self.networkAccess != .denied {
                        _ = await self.checkAccess()
                    }
                }
            }
        }
        return access == .available
    }

    func stop() {
        accessGeneration += 1
        clearSession()
        engineVersion = nil
        networkAccess = nil
        accessWatch?.cancel()
        accessWatch = nil
        pendingDiscovery = false
        accessMonitor?.stop()
        accessMonitor = nil
        if process?.isRunning == true { process?.terminate() }
        process = nil
    }
}

