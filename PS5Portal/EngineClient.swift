import Darwin
import Foundation

struct EngineVersion: Decodable {
    let version: String?
}

struct ConsoleStatus: Decodable {
    let version: String?
    let error: String?
    let message: String?
}

struct DiscoveredConsole: Decodable, Identifiable {
    let ip: String
    let hostname: String?
    let payload_port_open: Bool
    let likely_ps5: Bool
    let power: String?

    var id: String { ip }
}

struct DiscoveryResult: Decodable {
    let ok: Bool
    let candidates: [DiscoveredConsole]
    let error: String?
}

struct ConsoleProfile: Decodable {
    let uid: UInt32
    let username: String
}

private struct AvatarResponse: Decodable {
    let data_url: String?
}

struct EngineClient {
    let baseURL: URL
    var port: Int { baseURL.port! }

    // Check before launching so a different local service cannot answer our readiness probe.
    func portAvailable() -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var reuse: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            return false
        }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(port).bigEndian
        address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }

    func version() async throws -> EngineVersion {
        try await get("api/version")
    }

    func status(address: String) async throws -> ConsoleStatus {
        try await consoleRequest("api/ps5/status", address: address)
    }

    func profile(address: String) async throws -> ConsoleProfile {
        try await consoleRequest("api/profile/info", address: address)
    }

    func avatar(address: String, uid: UInt32) async throws -> Data? {
        let response: AvatarResponse = try await consoleRequest("api/profile/avatar/current", address: address, uid: uid)
        guard let url = response.data_url,
              let comma = url.firstIndex(of: ","),
              ["data:image/png;base64", "data:image/jpeg;base64"].contains(String(url[..<comma])) else { return nil }
        return Data(base64Encoded: String(url[url.index(after: comma)...]))
    }

    private func consoleRequest<T: Decodable>(_ path: String, address: String, uid: UInt32? = nil) async throws -> T {
        var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "addr", value: address)]
        if let uid { components.queryItems?.append(URLQueryItem(name: "uid", value: String(uid))) }
        return try await request(components.url!)
    }

    func discover() async throws -> DiscoveryResult {
        var request = URLRequest(url: baseURL.appending(path: "api/discover"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["timeout_ms": 3000, "ask_consoles": true])
        request.timeoutInterval = 20
        return try await perform(request)
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        try await request(baseURL.appending(path: path))
    }

    private func request<T: Decodable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        return try await perform(request)
    }

    private func perform<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw EngineError.badResponse
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

enum EngineError: LocalizedError {
    case missingBinary
    case badResponse
    case didNotStart

    var errorDescription: String? {
        switch self {
        case .missingBinary: "The bundled PS5Upload engine is missing."
        case .badResponse: "The engine returned an unexpected response."
        case .didNotStart: "The engine did not start."
        }
    }
}

