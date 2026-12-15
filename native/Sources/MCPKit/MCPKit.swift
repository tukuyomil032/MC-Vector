// SPDX-License-Identifier: GPL-3.0-or-later
// swiftlint:disable type_body_length function_body_length
// The server's request handling stays in one actor so its state is isolated in one place.
//
// MCPKit: a small Model Context Protocol server over loopback Streamable HTTP.

import Foundation
import Network

public enum MCPKit {
    /// The protocol version used when a client requests an unsupported version.
    public static let latestProtocolVersion = "2025-06-18"
}

/// A JSON value that can cross actor boundaries and be encoded by `JSONEncoder`.
public indirect enum MCPValue: Sendable, Equatable, Codable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([MCPValue])
    case object([String: MCPValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([MCPValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: MCPValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Value is not valid JSON"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }

    public var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    public var objectValue: [String: MCPValue]? {
        guard case .object(let value) = self else { return nil }
        return value
    }

    public var arrayValue: [MCPValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }

    public var intValue: Int? {
        guard case .int(let value) = self else { return nil }
        return value
    }

    public var boolValue: Bool? {
        guard case .bool(let value) = self else { return nil }
        return value
    }

    public subscript(key: String) -> MCPValue? {
        get {
            guard case .object(let values) = self else { return nil }
            return values[key]
        }
        set {
            var values: [String: MCPValue]
            if case .object(let existing) = self {
                values = existing
            } else {
                values = [:]
            }
            values[key] = newValue
            self = .object(values)
        }
    }

    public subscript(index: Int) -> MCPValue? {
        get {
            guard case .array(let values) = self, values.indices.contains(index) else { return nil }
            return values[index]
        }
        set {
            guard case .array(var values) = self, values.indices.contains(index), let newValue else { return }
            values[index] = newValue
            self = .array(values)
        }
    }
}

public struct MCPToolAnnotations: Sendable, Codable, Equatable {
    public var readOnlyHint: Bool?
    public var destructiveHint: Bool?

    public init(readOnlyHint: Bool? = nil, destructiveHint: Bool? = nil) {
        self.readOnlyHint = readOnlyHint
        self.destructiveHint = destructiveHint
    }
}

public struct MCPToolResult: Sendable, Equatable {
    public var text: String
    public var structuredContent: MCPValue?
    public var isError: Bool

    public init(text: String, structuredContent: MCPValue? = nil, isError: Bool = false) {
        self.text = text
        self.structuredContent = structuredContent
        self.isError = isError
    }
}

public struct MCPTool: Sendable {
    public typealias Handler = @Sendable (MCPValue) async throws -> MCPToolResult

    public let name: String
    public let description: String
    public let inputSchema: MCPValue
    public let annotations: MCPToolAnnotations?
    public let handler: Handler

    public init(
        name: String,
        description: String,
        inputSchema: MCPValue,
        annotations: MCPToolAnnotations? = nil,
        handler: @escaping Handler
    ) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
        self.annotations = annotations
        self.handler = handler
    }
}

/// A small Streamable HTTP MCP server bound to IPv4 loopback only.
public actor MCPServer {
    private static let supportedProtocolVersions: Set<String> = [
        "2025-03-26",
        "2025-06-18",
        "2025-11-25",
    ]
    private static let fallbackProtocolVersion = "2025-06-18"
    private static let maximumBodyLength = 4 * 1024 * 1024

    private let name: String
    private let version: String
    private let instructions: String?
    private let queue = DispatchQueue(label: "com.mcvector.mcpkit.listener")

    private var toolsByName: [String: MCPTool] = [:]
    private var listener: NWListener?
    private var endpoint: URL?
    private var startupContinuation: CheckedContinuation<URL, Error>?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var sessions: [String: String] = [:]

    public private(set) var bearerToken: String?

    public init(name: String, version: String, instructions: String? = nil) {
        self.name = name
        self.version = version
        self.instructions = instructions
    }

    public func register(_ tool: MCPTool) {
        toolsByName[tool.name] = tool
    }

    #if DEBUG
        /// Capture tooling (debug builds): runs a registered tool's handler directly, as a
        /// `tools/call` request would, without going through the HTTP listener.
        public func callToolForCapture(named name: String, arguments: MCPValue) async throws -> MCPToolResult {
            guard let tool = toolsByName[name] else {
                return MCPToolResult(text: "Unknown tool: \(name)", isError: true)
            }
            return try await tool.handler(arguments)
        }
    #endif

    /// Starts listening on a free port at `127.0.0.1` and returns the MCP endpoint.
    @discardableResult
    public func start() async throws -> URL {
        if let endpoint { return endpoint }
        guard listener == nil else {
            throw MCPServerFailure.startAlreadyInProgress
        }

        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(
            host: .ipv4(IPv4Address("127.0.0.1")!),
            port: .any
        )

        let newListener = try NWListener(using: parameters, on: .any)
        listener = newListener
        bearerToken = Self.makeBearerToken()

        return try await withCheckedThrowingContinuation { continuation in
            startupContinuation = continuation
            newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                guard let self, let newListener else { return }
                Task { await self.listenerStateChanged(state, for: newListener) }
            }
            newListener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                Task { await self.accept(connection) }
            }
            newListener.start(queue: queue)
        }
    }

    public func stop() {
        startupContinuation?.resume(throwing: MCPServerFailure.stoppedDuringStartup)
        startupContinuation = nil

        listener?.cancel()
        listener = nil
        endpoint = nil
        bearerToken = nil
        sessions.removeAll()

        let activeConnections = Array(connections.values)
        connections.removeAll()
        for connection in activeConnections {
            connection.cancel()
        }
    }

    private func listenerStateChanged(_ state: NWListener.State, for changedListener: NWListener) {
        guard listener === changedListener else { return }
        switch state {
        case .ready:
            guard let port = changedListener.port,
                let url = URL(string: "http://127.0.0.1:\(port.rawValue)/mcp")
            else {
                startupContinuation?.resume(throwing: MCPServerFailure.listenerHasNoPort)
                startupContinuation = nil
                changedListener.cancel()
                listener = nil
                bearerToken = nil
                return
            }
            endpoint = url
            startupContinuation?.resume(returning: url)
            startupContinuation = nil
        case .failed(let error):
            startupContinuation?.resume(throwing: error)
            startupContinuation = nil
            changedListener.cancel()
            listener = nil
            endpoint = nil
            bearerToken = nil
        case .cancelled:
            startupContinuation?.resume(throwing: MCPServerFailure.stoppedDuringStartup)
            startupContinuation = nil
            listener = nil
            endpoint = nil
            bearerToken = nil
        default:
            break
        }
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        connections[key] = connection
        connection.start(queue: queue)
        Task { await self.serve(connection, key: key) }
    }

    private func serve(_ connection: NWConnection, key: ObjectIdentifier) async {
        defer { connections.removeValue(forKey: key) }
        var decoder = HTTPRequestDecoder(maximumBodyLength: Self.maximumBodyLength)
        let isLoopback = Self.isLoopbackPeer(connection.endpoint)
        var shouldClose = false

        while !shouldClose {
            let received = await Self.receive(from: connection)
            guard let data = received.data else { break }
            decoder.append(data)

            var needsMoreData = false
            while !needsMoreData && !shouldClose {
                switch decoder.nextRequest() {
                case .incomplete:
                    needsMoreData = true
                case .failure(let status, let message):
                    let response = Self.jsonHTTPResponse(
                        status: status,
                        body: Self.errorEnvelope(code: -32600, message: message, id: .null),
                        close: true
                    )
                    try? await Self.send(response.encoded(), over: connection)
                    shouldClose = true
                case .request(let request):
                    var response: HTTPResponse
                    if !isLoopback {
                        response = HTTPResponse(status: 403, body: Data(), close: true)
                    } else {
                        response = await handle(request)
                    }
                    response.close = response.close || request.shouldClose
                    try? await Self.send(response.encoded(), over: connection)
                    shouldClose = request.shouldClose || response.close
                }
            }
            if received.isComplete {
                shouldClose = true
            }
        }

        if shouldClose {
            connection.cancel()
        }
    }

    private func handle(_ request: HTTPRequest) async -> HTTPResponse {
        guard Self.isValidBearer(request.headers["authorization"], expected: bearerToken) else {
            return HTTPResponse(
                status: 401,
                headers: ["WWW-Authenticate": "Bearer"],
                body: Data(),
                close: false
            )
        }

        if let origin = request.headers["origin"], !Self.isLoopbackOrigin(origin) {
            return HTTPResponse(status: 403, body: Data(), close: false)
        }

        guard request.path == "/mcp" else {
            return HTTPResponse(status: 404, body: Data(), close: false)
        }

        switch request.method {
        case "GET":
            return HTTPResponse(
                status: 405,
                headers: ["Allow": "POST, DELETE"],
                body: Data(),
                close: false
            )
        case "DELETE":
            return deleteSession(request)
        case "POST":
            return await postMessage(request)
        default:
            return HTTPResponse(
                status: 405,
                headers: ["Allow": "POST, DELETE"],
                body: Data(),
                close: false
            )
        }
    }

    private func deleteSession(_ request: HTTPRequest) -> HTTPResponse {
        guard let sessionID = request.headers["mcp-session-id"] else {
            return HTTPResponse(status: 400, body: Data(), close: false)
        }
        guard sessions.removeValue(forKey: sessionID) != nil else {
            return HTTPResponse(status: 404, body: Data(), close: false)
        }
        return HTTPResponse(status: 200, body: Data(), close: false)
    }

    private func postMessage(_ request: HTTPRequest) async -> HTTPResponse {
        let message: MCPValue
        do {
            message = try JSONDecoder().decode(MCPValue.self, from: request.body)
        } catch {
            return Self.jsonHTTPResponse(
                status: 400,
                body: Self.errorEnvelope(code: -32700, message: "Parse error", id: .null),
                close: request.shouldClose
            )
        }

        guard case .object(let fields) = message else {
            return Self.jsonHTTPResponse(
                status: 400,
                body: Self.errorEnvelope(code: -32600, message: "Invalid Request", id: .null),
                close: request.shouldClose
            )
        }

        guard fields["jsonrpc"] == .string("2.0"),
            let method = fields["method"]?.stringValue
        else {
            return Self.jsonHTTPResponse(
                status: 200,
                body: Self.errorEnvelope(code: -32600, message: "Invalid Request", id: fields["id"] ?? .null),
                close: request.shouldClose
            )
        }

        let hasID = fields.keys.contains("id")
        let requestID = fields["id"] ?? .null
        if hasID && !Self.isValidRequestID(requestID) {
            return Self.jsonHTTPResponse(
                status: 200,
                body: Self.errorEnvelope(code: -32600, message: "Invalid Request", id: .null),
                close: request.shouldClose
            )
        }

        if !hasID {
            guard let sessionID = request.headers["mcp-session-id"] else {
                return HTTPResponse(status: 400, body: Data(), close: request.shouldClose)
            }
            guard sessions[sessionID] != nil else {
                return HTTPResponse(status: 404, body: Data(), close: request.shouldClose)
            }
            return HTTPResponse(status: 202, body: Data(), close: request.shouldClose)
        }

        let recognizedMethods: Set<String> = ["initialize", "ping", "tools/list", "tools/call"]
        guard recognizedMethods.contains(method) else {
            return Self.jsonHTTPResponse(
                status: 200,
                body: Self.errorEnvelope(code: -32601, message: "Method not found", id: requestID),
                close: request.shouldClose
            )
        }

        if method == "initialize" {
            return initialize(fields: fields, id: requestID, close: request.shouldClose)
        }

        guard let sessionID = request.headers["mcp-session-id"] else {
            return HTTPResponse(status: 400, body: Data(), close: request.shouldClose)
        }
        guard let protocolVersion = sessions[sessionID] else {
            return HTTPResponse(status: 404, body: Data(), close: request.shouldClose)
        }

        switch method {
        case "ping":
            guard Self.hasValidOptionalObjectParams(fields["params"], cursorAllowed: false) else {
                return Self.jsonHTTPResponse(
                    body: Self.errorEnvelope(code: -32602, message: "Invalid params", id: requestID),
                    sessionID: sessionID,
                    close: request.shouldClose
                )
            }
            return Self.jsonHTTPResponse(
                body: Self.resultEnvelope(.object([:]), id: requestID),
                sessionID: sessionID,
                close: request.shouldClose
            )
        case "tools/list":
            guard Self.hasValidOptionalObjectParams(fields["params"], cursorAllowed: true) else {
                return Self.jsonHTTPResponse(
                    body: Self.errorEnvelope(code: -32602, message: "Invalid params", id: requestID),
                    sessionID: sessionID,
                    close: request.shouldClose
                )
            }
            return toolsList(id: requestID, sessionID: sessionID, close: request.shouldClose)
        case "tools/call":
            guard let params = fields["params"]?.objectValue,
                let toolName = params["name"]?.stringValue,
                Self.isObjectOrMissing(params["arguments"])
            else {
                return Self.jsonHTTPResponse(
                    body: Self.errorEnvelope(code: -32602, message: "Invalid params", id: requestID),
                    sessionID: sessionID,
                    close: request.shouldClose
                )
            }
            let arguments = params["arguments"] ?? .object([:])
            return await callTool(
                named: toolName,
                arguments: arguments,
                id: requestID,
                sessionID: sessionID,
                protocolVersion: protocolVersion,
                close: request.shouldClose
            )
        default:
            return Self.jsonHTTPResponse(
                body: Self.errorEnvelope(code: -32601, message: "Method not found", id: requestID),
                sessionID: sessionID,
                close: request.shouldClose
            )
        }
    }

    private func initialize(fields: [String: MCPValue], id: MCPValue, close: Bool) -> HTTPResponse {
        guard let params = fields["params"]?.objectValue else {
            return Self.jsonHTTPResponse(
                status: 200,
                body: Self.errorEnvelope(code: -32602, message: "Invalid params", id: id),
                close: close
            )
        }

        let requestedVersion: String?
        if let rawVersion = params["protocolVersion"] {
            guard let stringVersion = rawVersion.stringValue else {
                return Self.jsonHTTPResponse(
                    status: 200,
                    body: Self.errorEnvelope(code: -32602, message: "Invalid params", id: id),
                    close: close
                )
            }
            requestedVersion = stringVersion
        } else {
            requestedVersion = nil
        }

        let negotiatedVersion: String
        if let requestedVersion, Self.supportedProtocolVersions.contains(requestedVersion) {
            negotiatedVersion = requestedVersion
        } else {
            negotiatedVersion = Self.fallbackProtocolVersion
        }

        let sessionID = UUID().uuidString.lowercased()
        sessions[sessionID] = negotiatedVersion

        var result: [String: MCPValue] = [
            "protocolVersion": .string(negotiatedVersion),
            "capabilities": .object([
                "tools": .object(["listChanged": .bool(false)])
            ]),
            "serverInfo": .object([
                "name": .string(name),
                "version": .string(version),
            ]),
        ]
        if let instructions {
            result["instructions"] = .string(instructions)
        }

        return Self.jsonHTTPResponse(
            body: Self.resultEnvelope(.object(result), id: id),
            sessionID: sessionID,
            close: close
        )
    }

    private func toolsList(id: MCPValue, sessionID: String, close: Bool) -> HTTPResponse {
        let tools = toolsByName.values
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { tool -> MCPValue in
                var fields: [String: MCPValue] = [
                    "name": .string(tool.name),
                    "description": .string(tool.description),
                    "inputSchema": tool.inputSchema,
                ]
                if let annotations = tool.annotations {
                    var annotationFields: [String: MCPValue] = [:]
                    if let readOnlyHint = annotations.readOnlyHint {
                        annotationFields["readOnlyHint"] = .bool(readOnlyHint)
                    }
                    if let destructiveHint = annotations.destructiveHint {
                        annotationFields["destructiveHint"] = .bool(destructiveHint)
                    }
                    fields["annotations"] = .object(annotationFields)
                }
                return .object(fields)
            }

        return Self.jsonHTTPResponse(
            body: Self.resultEnvelope(.object(["tools": .array(tools)]), id: id),
            sessionID: sessionID,
            close: close
        )
    }

    private func callTool(
        named name: String,
        arguments: MCPValue,
        id: MCPValue,
        sessionID: String,
        protocolVersion: String,
        close: Bool
    ) async -> HTTPResponse {
        _ = protocolVersion
        let result: MCPToolResult
        if let tool = toolsByName[name] {
            do {
                result = try await tool.handler(arguments)
            } catch {
                // The model reads this text, so give it the error's own message, not its type dump.
                result = MCPToolResult(text: error.localizedDescription, isError: true)
            }
        } else {
            result = MCPToolResult(text: "Unknown tool: \(name)", isError: true)
        }

        var resultFields: [String: MCPValue] = [
            "content": .array([
                .object([
                    "type": .string("text"),
                    "text": .string(result.text),
                ])
            ]),
            "isError": .bool(result.isError),
        ]
        if let structuredContent = result.structuredContent {
            resultFields["structuredContent"] = structuredContent
        }

        return Self.jsonHTTPResponse(
            body: Self.resultEnvelope(.object(resultFields), id: id),
            sessionID: sessionID,
            close: close
        )
    }

    private static func hasValidOptionalObjectParams(_ params: MCPValue?, cursorAllowed: Bool) -> Bool {
        guard let params else { return true }
        guard let values = params.objectValue else { return false }
        if cursorAllowed, let cursor = values["cursor"], cursor.stringValue == nil {
            return false
        }
        return true
    }

    private static func isObjectOrMissing(_ value: MCPValue?) -> Bool {
        guard let value else { return true }
        guard case .object = value else { return false }
        return true
    }

    private static func isValidRequestID(_ id: MCPValue) -> Bool {
        switch id {
        case .null, .string, .int, .double:
            return true
        case .bool, .array, .object:
            return false
        }
    }

    private static func resultEnvelope(_ result: MCPValue, id: MCPValue) -> MCPValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "result": result,
        ])
    }

    private static func errorEnvelope(code: Int, message: String, id: MCPValue) -> MCPValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object([
                "code": .int(code),
                "message": .string(message),
            ]),
        ])
    }

    private static func jsonHTTPResponse(
        status: Int = 200,
        body: MCPValue,
        sessionID: String? = nil,
        close: Bool
    ) -> HTTPResponse {
        let data = (try? JSONEncoder().encode(body)) ?? Data("{}".utf8)
        var headers = ["Content-Type": "application/json; charset=utf-8"]
        if let sessionID {
            headers["Mcp-Session-Id"] = sessionID
        }
        return HTTPResponse(status: status, headers: headers, body: data, close: close)
    }

    private static func makeBearerToken() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    private static func isValidBearer(_ authorization: String?, expected: String?) -> Bool {
        guard let authorization, let expected,
            authorization.count > 7,
            String(authorization.prefix(7)).caseInsensitiveCompare("Bearer ") == .orderedSame
        else {
            return false
        }
        let supplied = String(authorization.dropFirst(7))
        let lhs = Array(supplied.utf8)
        let rhs = Array(expected.utf8)
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for index in lhs.indices {
            difference |= lhs[index] ^ rhs[index]
        }
        return difference == 0
    }

    private static func isLoopbackPeer(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = endpoint else { return false }
        switch host {
        case .ipv4(let address):
            return address == IPv4Address("127.0.0.1")
        case .ipv6(let address):
            return address == IPv6Address("::1")
        default:
            return false
        }
    }

    private static func isLoopbackOrigin(_ origin: String) -> Bool {
        guard let components = URLComponents(string: origin),
            let scheme = components.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            components.user == nil,
            components.password == nil,
            components.path.isEmpty,
            components.query == nil,
            components.fragment == nil,
            let host = components.host?.lowercased()
        else {
            return false
        }
        if host == "localhost" {
            return true
        }
        if let address = IPv6Address(host), address == IPv6Address("::1") {
            return true
        }
        let octets = host.split(separator: ".")
        guard octets.count == 4, octets[0] == "127" else { return false }
        return octets.dropFirst().allSatisfy { octet in
            guard let value = Int(octet) else { return false }
            return (0...255).contains(value)
        }
    }

    private static func receive(from connection: NWConnection) async -> (data: Data?, isComplete: Bool) {
        await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                if error != nil {
                    continuation.resume(returning: (nil, true))
                } else {
                    continuation.resume(returning: (data, isComplete))
                }
            }
        }
    }

    private static func send(_ data: Data, over connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(
                content: data,
                completion: .contentProcessed { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: ())
                    }
                })
        }
    }
}

private enum MCPServerFailure: Error {
    case startAlreadyInProgress
    case stoppedDuringStartup
    case listenerHasNoPort
}

private struct HTTPRequest: Sendable {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
    let shouldClose: Bool
}

private struct HTTPResponse: Sendable {
    let status: Int
    var headers: [String: String] = [:]
    let body: Data
    var close = false

    func encoded() -> Data {
        var lines = ["HTTP/1.1 \(status) \(Self.reason(for: status))"]
        for key in headers.keys.sorted(by: { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }) {
            if let value = headers[key] {
                lines.append("\(key): \(value)")
            }
        }
        lines.append("Content-Length: \(body.count)")
        lines.append("Connection: \(close ? "close" : "keep-alive")")
        lines.append("")
        lines.append("")

        var data = Data(lines.joined(separator: "\r\n").utf8)
        data.append(body)
        return data
    }

    private static func reason(for status: Int) -> String {
        switch status {
        case 200: "OK"
        case 202: "Accepted"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 411: "Length Required"
        case 413: "Content Too Large"
        default: "Internal Server Error"
        }
    }
}

private struct HTTPRequestDecoder {
    private static let delimiter = Data([13, 10, 13, 10])
    private let maximumBodyLength: Int
    private let maximumHeaderLength = 64 * 1024
    private var buffer = Data()

    init(maximumBodyLength: Int) {
        self.maximumBodyLength = maximumBodyLength
    }

    mutating func append(_ data: Data) {
        buffer.append(data)
    }

    mutating func nextRequest() -> Result {
        guard let headerRange = buffer.range(of: Self.delimiter) else {
            if buffer.count > maximumHeaderLength {
                return .failure(400, "Request headers are too large")
            }
            return .incomplete
        }

        guard headerRange.lowerBound <= maximumHeaderLength else {
            return .failure(400, "Request headers are too large")
        }
        let headerData = buffer.subdata(in: 0..<headerRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return .failure(400, "Invalid request headers")
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return .failure(400, "Invalid request line") }
        let requestParts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard requestParts.count == 3 else {
            return .failure(400, "Invalid request line")
        }
        let method = String(requestParts[0]).uppercased()
        let target = String(requestParts[1])
        let httpVersion = String(requestParts[2])

        guard httpVersion == "HTTP/1.1" || httpVersion == "HTTP/1.0" else {
            return .failure(400, "Invalid request line")
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else {
                return .failure(400, "Invalid request header")
            }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty, headers[key] == nil else {
                return .failure(400, "Duplicate or empty request header")
            }
            headers[key] = value
        }

        if let transferEncoding = headers["transfer-encoding"] {
            if transferEncoding.localizedCaseInsensitiveContains("chunked") {
                return .failure(411, "Chunked request bodies are not supported")
            }
            return .failure(400, "Unsupported transfer encoding")
        }

        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsedLength = Int(rawLength), parsedLength >= 0 else {
                return .failure(400, "Invalid Content-Length")
            }
            contentLength = parsedLength
        } else if method == "POST" {
            return .failure(411, "Content-Length is required")
        } else {
            contentLength = 0
        }

        guard contentLength <= maximumBodyLength else {
            return .failure(413, "Request body is too large")
        }

        let bodyStart = headerRange.upperBound
        let bodyEnd = bodyStart + contentLength
        guard buffer.count >= bodyEnd else { return .incomplete }

        let body = buffer.subdata(in: bodyStart..<bodyEnd)
        buffer.removeSubrange(0..<bodyEnd)

        let connectionHeader = headers["connection"]?.lowercased()
        let shouldClose =
            connectionHeader == "close"
            || (httpVersion == "HTTP/1.0" && connectionHeader != "keep-alive")
        let path = String(target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")

        return .request(
            HTTPRequest(
                method: method,
                path: path,
                headers: headers,
                body: body,
                shouldClose: shouldClose
            ))
    }

    enum Result {
        case incomplete
        case request(HTTPRequest)
        case failure(Int, String)
    }

}
