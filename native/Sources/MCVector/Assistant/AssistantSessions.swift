// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import MCVectorAssistant
import MCVectorCore
import Observation

/// One live conversation per server (and one for "no server yet"), kept while the app runs so
/// switching servers, or moving the assistant between its panel and window, keeps the chat.
@available(macOS 26, *)
@MainActor @Observable
final class AssistantSessions {
    /// A server's conversation, or why there is none yet.
    enum State {
        case starting
        case ready(AssistantSession)
        case failed(String)
    }

    /// The key for the conversation that is not bound to a server.
    nonisolated static let unboundKey = "unbound"

    private(set) var states: [String: State] = [:]
    let factory: AssistantSessionFactory
    private let runtime: ServerRuntime
    private let app: AppState
    private let localizer: MCVectorAssistantLocalizer

    init(app: AppState, runtime: ServerRuntime, settings: AssistantSettings) {
        self.app = app
        self.runtime = runtime
        let localizer: MCVectorAssistantLocalizer = { key, arguments in L10n.t(key, arguments) }
        self.localizer = localizer
        factory = AssistantSessionFactory(
            settings: settings,
            localizer: localizer
        )
        // The chat UI's strings come from the app's catalog (Japanese and English).
        AssistantStrings.lookup = { key, arguments in
            let text = L10n.t(key, arguments)
            return text == key ? nil : text
        }
    }

    nonisolated static func key(for serverID: String?) -> String { serverID ?? unboundKey }

    func state(for serverID: String?) -> State? { states[Self.key(for: serverID)] }

    /// Starts the conversation for `serverID` once; later calls reuse it.
    func ensureSession(for serverID: String?) {
        let key = Self.key(for: serverID)
        guard states[key] == nil else { return }
        states[key] = .starting
        let server = serverID.flatMap { id in app.servers.first { $0.id == id } }
        let control = serverID.map { RuntimeServerControl(runtime: runtime, serverID: $0) }
        Task {
            do {
                let session = try await factory.startSession(
                    serverID: serverID, serverName: server?.name, control: control)
                session.onServerCreated = { [weak self] info in
                    await self?.serverCreated(info, session: session)
                }
                states[key] = .ready(session)
            } catch let error as AssistantSessionError {
                states[key] = .failed(error.message(using: localizer))
            } catch {
                states[key] = .failed(error.localizedDescription)
            }
        }
    }

    /// Starts again after a failure (for example once the CLI is installed).
    func retry(for serverID: String?) {
        states[Self.key(for: serverID)] = nil
        ensureSession(for: serverID)
    }

    /// The "new server" conversation created a server: select it and hand the conversation over.
    private func serverCreated(_ info: CreatedServerInfo, session: AssistantSession) async -> (any ServerControl)? {
        await app.reloadServers()
        let id = info.server.id
        states[Self.unboundKey] = nil
        states[id] = .ready(session)
        app.selectServer(id)
        return RuntimeServerControl(runtime: runtime, serverID: id)
    }

    /// Ends every conversation (saves them and stops the CLIs and tool servers).
    func endAll() async {
        for case .ready(let session) in states.values {
            await session.end()
        }
        states = [:]
    }
}
