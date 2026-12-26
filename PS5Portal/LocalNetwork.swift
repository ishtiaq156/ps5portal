import Network

@MainActor
final class LocalNetwork {
    enum Access {
        case available, denied, unavailable
    }

    // A local multicast route exercises macOS privacy even without a PS5.
    // Only establish the UDP path. No datagrams or discovery requests are sent.
    private let connection = NWConnection(host: "224.0.0.251", port: 9, using: .udp)
    private var result: CheckedContinuation<Access, Never>?

    func check(onChange: @escaping @MainActor (Access) -> Void) async -> Access {
        await withCheckedContinuation { continuation in
            result = continuation
            connection.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    let path = self.connection.currentPath
                    let access: Access
                    if path?.unsatisfiedReason == .localNetworkDenied {
                        access = .denied
                    } else {
                        switch state {
                        case .ready where path?.status == .satisfied: access = .available
                        case .failed, .waiting: access = .unavailable
                        default: return
                        }
                    }
                    if self.result == nil {
                        onChange(access)
                    } else {
                        self.finish(access)
                    }
                }
            }
            connection.start(queue: .main)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                self?.finish(.unavailable)
            }
        }
    }

    private func finish(_ access: Access) {
        guard let result else { return }
        self.result = nil
        // Keep the path alive for permission changes in either direction.
        result.resume(returning: access)
    }

    func stop() {
        finish(.unavailable)
        connection.stateUpdateHandler = nil
        connection.cancel()
    }
}
