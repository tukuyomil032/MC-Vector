// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Foundation
    import Network

    /// Serves a few files on this Mac over HTTP, in place of GitHub, for the checks that download.
    final class CaptureFileServer: @unchecked Sendable {
        private let files: [String: Data]
        private let queue = DispatchQueue(label: "capture-file-server")
        private var listener: NWListener?
        private var served = 0

        /// By path, such as "/a.mp4".
        init(files: [String: Data]) { self.files = files }

        /// How many files it has given out.
        var count: Int { queue.sync { served } }

        /// Returns the port, or nil when none was free.
        func start(port: UInt16? = nil) async -> UInt16? {
            let parameters = NWParameters.tcp
            parameters.requiredInterfaceType = .loopback
            parameters.allowLocalEndpointReuse = true
            guard let listener = try? NWListener(using: parameters, on: port.flatMap(NWEndpoint.Port.init) ?? .any)
            else { return nil }
            self.listener = listener
            listener.newConnectionHandler = { [weak self] in self?.answer($0) }
            return await withCheckedContinuation { continuation in
                nonisolated(unsafe) var isWaiting = true
                listener.stateUpdateHandler = { state in
                    guard isWaiting else { return }
                    switch state {
                    case .ready:
                        isWaiting = false
                        continuation.resume(returning: listener.port?.rawValue)
                    case .failed, .cancelled:
                        isWaiting = false
                        continuation.resume(returning: nil)
                    default: break
                    }
                }
                listener.start(queue: queue)
            }
        }

        func stop() {
            listener?.cancel()
            listener = nil
        }

        private func answer(_ connection: NWConnection) {
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [self] data, _, _, _ in
                let request = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
                let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                let body = files[path]
                if body != nil { served += 1 }
                let head =
                    "HTTP/1.1 \(body == nil ? "404 Not Found" : "200 OK")\r\n"
                    + "Content-Length: \(body?.count ?? 0)\r\nConnection: close\r\n\r\n"
                connection.send(
                    content: Data(head.utf8) + (body ?? Data()), isComplete: true,
                    completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }
#endif
