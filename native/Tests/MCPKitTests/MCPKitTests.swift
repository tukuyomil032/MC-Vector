// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Network
import Testing

@testable import MCPKit

struct MCPKitTests {
    @Test
    func codexInitializeAcceptsExperimentalCapabilitiesAndRequiresSession() async throws {
        try await withServer { _, endpoint, token in
            let discover = try await post(
                to: endpoint,
                token: token,
                body: #"{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{}}"#
            )
            #expect(discover.status == 200)
            #expect((try rpc(discover)["error"] as? [String: Any])?["code"] as? Int == -32601)

            let codexInitialize =
                #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{"experimental":{"codex/auth-change":{}},"#
                + #""extensions":{"codex/connection-lease":{}},"elicitation":{"form":{},"url":{}}},"clientInfo":{"name":"codex-mcp-client","title":"Codex","version":"0.174.0"}}}"#
            let initialized = try await post(to: endpoint, token: token, body: codexInitialize)
            #expect(initialized.status == 200)

            let sessionID = try #require(initialized.headers["mcp-session-id"])
            let initializeResponse = try rpc(initialized)
            let result = try #require(initializeResponse["result"] as? [String: Any])
            #expect(result["protocolVersion"] as? String == "2025-06-18")
            #expect((result["capabilities"] as? [String: Any])?["tools"] != nil)
            #expect(result["instructions"] as? String == "Use tools carefully.")

            let missingSession = try await post(
                to: endpoint,
                token: token,
                body: #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#
            )
            #expect(missingSession.status == 400)

            let list = try await post(
                to: endpoint,
                token: token,
                sessionID: sessionID,
                body: #"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":{"cursor":"ignored"}}"#
            )
            #expect(list.status == 200)
            #expect((try rpc(list)["result"] as? [String: Any])?["tools"] != nil)
        }
    }

    @Test
    func claudeInitializeNegotiatesSupportedVersionAndFallsBackForUnknownVersion() async throws {
        try await withServer { _, endpoint, token in
            let claudeInitialize =
                #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{"roots":{"listChanged":true},"#
                + #""sampling":{}},"clientInfo":{"name":"claude-code","version":"1.0.0"}}}"#
            let initialized = try await post(to: endpoint, token: token, body: claudeInitialize)
            let initializeResult = try #require(try rpc(initialized)["result"] as? [String: Any])
            #expect(initializeResult["protocolVersion"] as? String == "2025-03-26")

            let unsupportedVersion =
                #"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"2099-01-01","capabilities":{},"clientInfo":{"name":"unknown-client","version":"1"}}}"#
            let fallback = try await post(to: endpoint, token: token, body: unsupportedVersion)
            let fallbackResult = try #require(try rpc(fallback)["result"] as? [String: Any])
            #expect(fallbackResult["protocolVersion"] as? String == "2025-06-18")

            let newestSupportedVersion =
                #"{"jsonrpc":"2.0","id":3,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"new-client","version":"1"}}}"#
            let newest = try await post(to: endpoint, token: token, body: newestSupportedVersion)
            let newestResult = try #require(try rpc(newest)["result"] as? [String: Any])
            #expect(newestResult["protocolVersion"] as? String == "2025-11-25")
        }
    }

    @Test
    func bearerTokenProtectsTheEndpointAndToolsListIncludesAnnotations() async throws {
        let tool = MCPTool(
            name: "echo",
            description: "Returns the provided text.",
            inputSchema: .object(["type": .string("object")]),
            annotations: MCPToolAnnotations(readOnlyHint: true, destructiveHint: false)
        ) { arguments in
            let text: String
            if case .string(let value)? = arguments["text"] {
                text = value
            } else {
                text = ""
            }
            return MCPToolResult(text: text)
        }

        try await withServer(registeredTools: [tool]) { _, endpoint, token in
            let unauthorized = try await post(
                to: endpoint,
                token: nil,
                body: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#
            )
            #expect(unauthorized.status == 401)

            let rejectedOrigin = try await exchange(
                to: endpoint,
                method: "POST",
                token: token,
                origin: "https://example.invalid",
                body: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#.utf8Data
            )
            #expect(rejectedOrigin.status == 403)

            let initialized = try await initialize(at: endpoint, token: token)
            let response = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#
            )
            let tools = try #require((try rpc(response)["result"] as? [String: Any])?["tools"] as? [[String: Any]])
            #expect(tools.count == 1)
            #expect(tools[0]["name"] as? String == "echo")
            let annotations = try #require(tools[0]["annotations"] as? [String: Any])
            #expect(annotations["readOnlyHint"] as? Bool == true)
            #expect(annotations["destructiveHint"] as? Bool == false)
        }
    }

    @Test
    func toolCallsReturnStructuredSuccessAndToolErrors() async throws {
        let echo = MCPTool(
            name: "echo",
            description: "Echo text.",
            inputSchema: .object(["type": .string("object")])
        ) { arguments in
            let text: String
            if case .string(let value)? = arguments["text"] {
                text = value
            } else {
                throw TestToolError.missingText
            }
            return MCPToolResult(
                text: "echo: \(text)",
                structuredContent: .object(["echo": .string(text)])
            )
        }
        let failing = MCPTool(
            name: "failure",
            description: "Always fails.",
            inputSchema: .object(["type": .string("object")])
        ) { _ in
            throw TestToolError.expected
        }

        try await withServer(registeredTools: [echo, failing]) { _, endpoint, token in
            let initialized = try await initialize(at: endpoint, token: token)
            let success = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body:
                    #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"echo","arguments":{"text":"hello"}}}"#
            )
            let successResult = try #require(try rpc(success)["result"] as? [String: Any])
            #expect(successResult["isError"] as? Bool == false)
            #expect((successResult["content"] as? [[String: Any]])?.first?["text"] as? String == "echo: hello")
            #expect((successResult["structuredContent"] as? [String: Any])?["echo"] as? String == "hello")

            let handlerError = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"failure","arguments":{}}}"#
            )
            let handlerErrorResult = try #require(try rpc(handlerError)["result"] as? [String: Any])
            #expect(handlerErrorResult["isError"] as? Bool == true)
            #expect(
                (handlerErrorResult["content"] as? [[String: Any]])?.first?["text"] as? String
                    == TestToolError.expected.localizedDescription)

            let unknownTool = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"missing","arguments":{}}}"#
            )
            let unknownResult = try #require(try rpc(unknownTool)["result"] as? [String: Any])
            #expect(unknownResult["isError"] as? Bool == true)
            #expect(
                (unknownResult["content"] as? [[String: Any]])?.first?["text"] as? String == "Unknown tool: missing")

            let malformedParams = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body:
                    #"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"echo","arguments":"not an object"}}"#
            )
            #expect((try rpc(malformedParams)["error"] as? [String: Any])?["code"] as? Int == -32602)
        }
    }

    @Test
    func pingUnknownMethodAndMalformedJsonFollowJsonRPC() async throws {
        try await withServer { _, endpoint, token in
            let initialized = try await initialize(at: endpoint, token: token)
            let ping = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{}}"#
            )
            #expect(try rpc(ping)["result"] as? [String: Any] != nil)

            let unknown = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"{"jsonrpc":"2.0","id":3,"method":"server/discover","params":{}}"#
            )
            #expect((try rpc(unknown)["error"] as? [String: Any])?["code"] as? Int == -32601)

            let malformed = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: "{".utf8Data
            )
            #expect((try rpc(malformed)["error"] as? [String: Any])?["code"] as? Int == -32700)

            let batch = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"[{"jsonrpc":"2.0","id":4,"method":"ping"}]"#
            )
            #expect((try rpc(batch)["error"] as? [String: Any])?["code"] as? Int == -32600)
        }
    }

    @Test
    func notificationsHaveAnEmptyAcceptedResponseAndOversizedBodyIsRejected() async throws {
        try await withServer { _, endpoint, token in
            let initialized = try await initialize(at: endpoint, token: token)
            let notification = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"{"jsonrpc":"2.0","method":"notifications/initialized","params":{}}"#
            )
            #expect(notification.status == 202)
            #expect(notification.body.isEmpty)

            let otherNotification = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"{"jsonrpc":"2.0","method":"notifications/progress","params":{"progress":0.5}}"#
            )
            #expect(otherNotification.status == 202)
            #expect(otherNotification.body.isEmpty)

            let status = try await sendOversizedRequestHeader(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                contentLength: 4_194_305,
                body: Data([0x20])
            )
            #expect(status == 413)
        }
    }

    @Test
    func getIsUnsupportedAndDeleteEndsTheSession() async throws {
        try await withServer { _, endpoint, token in
            let initialized = try await initialize(at: endpoint, token: token)
            let get = try await exchange(
                to: endpoint,
                method: "GET",
                token: token,
                sessionID: initialized.sessionID
            )
            #expect(get.status == 405)

            let deleted = try await exchange(
                to: endpoint,
                method: "DELETE",
                token: token,
                sessionID: initialized.sessionID
            )
            #expect(deleted.status == 200)

            let staleSession = try await post(
                to: endpoint,
                token: token,
                sessionID: initialized.sessionID,
                body: #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{}}"#
            )
            #expect(staleSession.status == 404)
        }
    }

    @Test
    func stopClosesTheListener() async throws {
        let server = MCPServer(name: "mcpkit-tests", version: "1.0.0")
        let endpoint = try await server.start()
        await server.stop()

        do {
            _ = try await post(
                to: endpoint,
                token: nil,
                body: #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#
            )
            Issue.record("The listener accepted a request after stop().")
        } catch {
            // A connection failure is expected after the listener has stopped.
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MCPKIT_LIVE"] == "1"))
    func liveProbe() async throws {
        let server = MCPServer(name: "mcpkit-live-probe", version: "1.0.0")
        await server.register(
            MCPTool(
                name: "echo",
                description: "Returns the provided text.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "text": .object(["type": .string("string")])
                    ]),
                    "required": .array([.string("text")]),
                ])
            ) { arguments in
                let text: String
                if case .string(let value)? = arguments["text"] {
                    text = value
                } else {
                    text = ""
                }
                return MCPToolResult(text: text, structuredContent: .object(["echo": .string(text)]))
            }
        )

        let endpoint = try await server.start()
        guard let token = await server.bearerToken else {
            await server.stop()
            throw MCPKitTestFailure.missingToken
        }
        let output =
            [
                "MCPKIT_LIVE_URL=\(endpoint)",
                "MCPKIT_LIVE_BEARER_TOKEN=\(token)",
                "The MCPKit live probe will remain available for 120 seconds.",
            ].joined(separator: "\n") + "\n"
        FileHandle.standardOutput.write(Data(output.utf8))
        // `swift test` holds a test's stdout until the run ends, so also leave the URL and
        // token where a person (or script) can read them while the server is still up.
        if let path = ProcessInfo.processInfo.environment["MCPKIT_LIVE_INFO"] {
            try output.write(toFile: path, atomically: true, encoding: .utf8)
        }
        try await Task.sleep(for: .seconds(120))
        await server.stop()
    }
}

private struct TestToolError: Error, LocalizedError, Sendable {
    enum Kind: Sendable {
        case expected
        case missingText
    }

    let kind: Kind

    static let expected = TestToolError(kind: .expected)
    static let missingText = TestToolError(kind: .missingText)

    var errorDescription: String? {
        switch kind {
        case .expected: "expected tool failure"
        case .missingText: "missing text argument"
        }
    }
}

private struct InitializedSession {
    let sessionID: String
}

private struct HTTPResult {
    let status: Int
    let headers: [String: String]
    let body: Data
}

private enum MCPKitTestFailure: Error {
    case missingToken
    case invalidJSON
}

private func withServer(
    registeredTools: [MCPTool] = [],
    operation: (MCPServer, URL, String) async throws -> Void
) async throws {
    let server = MCPServer(name: "mcpkit-tests", version: "1.0.0", instructions: "Use tools carefully.")
    for tool in registeredTools {
        await server.register(tool)
    }
    let endpoint = try await server.start()
    guard let token = await server.bearerToken else {
        await server.stop()
        throw MCPKitTestFailure.missingToken
    }

    do {
        try await operation(server, endpoint, token)
        await server.stop()
    } catch {
        await server.stop()
        throw error
    }
}

private func initialize(at endpoint: URL, token: String) async throws -> InitializedSession {
    let body =
        #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{"roots":{"listChanged":true},"#
        + #""sampling":{}},"clientInfo":{"name":"test-client","version":"1.0.0"}}}"#
    let response = try await post(to: endpoint, token: token, body: body)
    guard response.status == 200, let sessionID = response.headers["mcp-session-id"] else {
        throw MCPKitTestFailure.invalidJSON
    }
    return InitializedSession(sessionID: sessionID)
}

private func post(
    to endpoint: URL,
    token: String?,
    sessionID: String? = nil,
    body: String
) async throws -> HTTPResult {
    try await post(to: endpoint, token: token, sessionID: sessionID, body: body.utf8Data)
}

private func sendOversizedRequestHeader(
    to endpoint: URL,
    token: String,
    sessionID: String,
    contentLength: Int,
    body: Data
) async throws -> Int {
    guard let host = endpoint.host, let portValue = endpoint.port,
        let port = NWEndpoint.Port(rawValue: UInt16(portValue))
    else {
        throw MCPKitTestFailure.invalidJSON
    }

    let connection = NWConnection(
        to: .hostPort(host: NWEndpoint.Host(host), port: port),
        using: .tcp
    )
    let requestLines = [
        "POST \(endpoint.path) HTTP/1.1",
        "Host: \(host):\(portValue)",
        "Authorization: Bearer \(token)",
        "Mcp-Session-Id: \(sessionID)",
        "Accept: application/json, text/event-stream",
        "Content-Type: application/json",
        "Content-Length: \(contentLength)",
        "Connection: close",
        "",
        "",
    ]
    let request = Data(requestLines.joined(separator: "\r\n").utf8) + body

    return try await withCheckedThrowingContinuation { continuation in
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.stateUpdateHandler = nil
                connection.send(
                    content: request,
                    completion: .contentProcessed { error in
                        if let error {
                            connection.cancel()
                            continuation.resume(throwing: error)
                            return
                        }
                        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) {
                            data, _, _, error in
                            if let error {
                                connection.cancel()
                                continuation.resume(throwing: error)
                                return
                            }
                            guard let data,
                                let statusLine = String(data: data, encoding: .utf8)?.components(
                                    separatedBy: "\r\n"
                                ).first,
                                let status = Int(
                                    statusLine.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                                )
                            else {
                                connection.cancel()
                                continuation.resume(throwing: MCPKitTestFailure.invalidJSON)
                                return
                            }
                            connection.cancel()
                            continuation.resume(returning: status)
                        }
                    })
            case .failed(let error):
                connection.stateUpdateHandler = nil
                connection.cancel()
                continuation.resume(throwing: error)
            default:
                break
            }
        }
        connection.start(queue: .global(qos: .utility))
    }
}

private func post(
    to endpoint: URL,
    token: String?,
    sessionID: String? = nil,
    body: Data
) async throws -> HTTPResult {
    try await exchange(
        to: endpoint,
        method: "POST",
        token: token,
        sessionID: sessionID,
        body: body
    )
}

private func exchange(
    to endpoint: URL,
    method: String,
    token: String?,
    sessionID: String? = nil,
    origin: String? = nil,
    body: Data? = nil
) async throws -> HTTPResult {
    var request = URLRequest(url: endpoint)
    request.httpMethod = method
    request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
    if let token {
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    if let sessionID {
        request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
    }
    if let origin {
        request.setValue(origin, forHTTPHeaderField: "Origin")
    }
    request.httpBody = body

    let (data, response) = try await URLSession.shared.data(for: request)
    guard let httpResponse = response as? HTTPURLResponse else {
        throw MCPKitTestFailure.invalidJSON
    }
    let headers = Dictionary(
        httpResponse.allHeaderFields.map { (String(describing: $0.key).lowercased(), String(describing: $0.value)) },
        uniquingKeysWith: { _, latest in latest }
    )
    return HTTPResult(status: httpResponse.statusCode, headers: headers, body: data)
}

private func rpc(_ response: HTTPResult) throws -> [String: Any] {
    guard let object = try JSONSerialization.jsonObject(with: response.body) as? [String: Any] else {
        throw MCPKitTestFailure.invalidJSON
    }
    return object
}

extension String {
    fileprivate var utf8Data: Data { Data(utf8) }
}
