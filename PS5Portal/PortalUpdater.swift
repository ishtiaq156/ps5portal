import AppKit
import Observation

@MainActor @Observable
final class PortalUpdater {
    enum State {
        case idle, checking, current
        case available(PortalRelease)
        case downloading(PortalRelease, Double?)
        case ready(PreparedUpdate)
        case installing
        case failed(String)
    }

    private(set) var state: State = .idle
    private var operation: Task<Void, Never>?

    var canCheck: Bool {
        switch state {
        case .idle, .current, .failed: true
        default: false
        }
    }

    var hasUpdate: Bool {
        switch state {
        case .available, .downloading, .ready, .installing: true
        default: false
        }
    }

    func monitor() async {
        while !Task.isCancelled {
            await check(silent: true)
            do { try await Task.sleep(for: .seconds(6 * 60 * 60)) }
            catch { return }
        }
    }

    func check(silent: Bool = false) async {
        guard canCheck else { return }
        if !silent { state = .checking }
        guard operation == nil else { return }
        operation = Task {
            defer { operation = nil }
            do {
                var request = URLRequest(url: PortalRelease.feed, cachePolicy: .reloadIgnoringLocalCacheData)
                request.timeoutInterval = 15
                request.setValue("PS5Portal/\(PortalRelease.installedVersion)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw UpdateError.invalidRelease }
                if http.statusCode == 404 {
                    if case .checking = state { state = .failed("The release feed is unavailable.") }
                    return
                }
                guard http.statusCode == 200 else { throw UpdateError.invalidRelease }
                #if arch(arm64)
                let architecture = "arm64"
                #else
                let architecture = "x86_64"
                #endif
                let release = try PortalRelease.newest(in: data, newerThan: PortalRelease.installedVersion,
                                                       architecture: architecture)
                if let release { state = .available(release) }
                else if case .checking = state { state = .current }
            } catch {
                if case .checking = state { state = .failed(UpdateError.invalidRelease.localizedDescription) }
            }
        }
        await operation?.value
    }

    func download(_ release: PortalRelease) {
        guard case .available = state, operation == nil else { return }
        state = .downloading(release, nil)
        operation = Task {
            defer { operation = nil }
            do {
                let (signature, signatureResponse) = try await URLSession.shared.data(from: release.signatureURL)
                guard (signatureResponse as? HTTPURLResponse)?.statusCode == 200, signature.count == 64 else {
                    throw UpdateError.signature
                }
                let progress = DownloadProgress { fraction in
                    guard case .downloading = self.state else { return }
                    self.state = .downloading(release, fraction)
                }
                let (file, response) = try await URLSession.shared.download(for: URLRequest(url: release.download),
                                                                            delegate: progress)
                defer { try? FileManager.default.removeItem(at: file) }
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.download }
                try Task.checkCancellation()
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try PreparedUpdate.prepare(file, release: release, signature: signature)
                }.value
                if Task.isCancelled {
                    prepared.discard()
                    state = .available(release)
                } else {
                    state = .ready(prepared)
                }
            } catch {
                state = Task.isCancelled ? .available(release) : .failed(error.localizedDescription)
            }
        }
    }

    func cancel() {
        operation?.cancel()
    }

    func install(_ update: PreparedUpdate) {
        guard case .ready = state else { return }
        state = .installing
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try update.install() }.value
                NSApp.terminate(nil)
            } catch {
                update.discard()
                state = .failed(error.localizedDescription)
            }
        }
    }

    func stop() {
        operation?.cancel()
        if case .ready(let update) = state { update.discard() }
    }
}

private final class DownloadProgress: NSObject, URLSessionDownloadDelegate, Sendable {
    let report: @MainActor @Sendable (Double?) -> Void

    init(report: @escaping @MainActor @Sendable (Double?) -> Void) {
        self.report = report
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let fraction = totalBytesExpectedToWrite > 0
            ? min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) : nil
        Task { @MainActor in report(fraction) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
