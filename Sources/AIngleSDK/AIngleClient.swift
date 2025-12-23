import Foundation

/// Configuration for AIngle client.
public struct AIngleClientConfig {
    /// Node URL
    public var nodeURL: URL
    /// WebSocket URL
    public var wsURL: URL
    /// Request timeout
    public var timeout: TimeInterval
    /// Enable debug logging
    public var debug: Bool

    public init(
        nodeURL: URL = URL(string: "http://localhost:8080")!,
        wsURL: URL = URL(string: "ws://localhost:8081")!,
        timeout: TimeInterval = 30,
        debug: Bool = false
    ) {
        self.nodeURL = nodeURL
        self.wsURL = wsURL
        self.timeout = timeout
        self.debug = debug
    }
}

/// AIngle Client for interacting with AIngle nodes.
///
/// Example:
/// ```swift
/// let client = AIngleClient()
///
/// // Create an entry
/// let hash = try await client.createEntry(["sensor": "temp", "value": 23.5])
///
/// // Retrieve an entry
/// let entry = try await client.getEntry(hash: hash)
/// ```
public actor AIngleClient {
    private let config: AIngleClientConfig
    private let session: URLSession
    private var wsTask: URLSessionWebSocketTask?

    public init(config: AIngleClientConfig = AIngleClientConfig()) {
        self.config = config

        let sessionConfig = URLSessionConfiguration.default
        sessionConfig.timeoutIntervalForRequest = config.timeout
        self.session = URLSession(configuration: sessionConfig)
    }

    /// Create a new entry in the DAG.
    /// - Parameter data: Entry payload (will be JSON encoded)
    /// - Returns: Hash of the created entry
    public func createEntry(_ data: Encodable) async throws -> EntryHash {
        let url = config.nodeURL.appendingPathComponent("/api/v1/entries")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload = ["data": data]
        request.httpBody = try JSONEncoder().encode(AnyEncodable(payload))

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw AIngleError.requestFailed
        }

        let result = try JSONDecoder().decode(CreateEntryResponse.self, from: data)
        return result.hash
    }

    /// Retrieve an entry by hash.
    /// - Parameter hash: Entry hash
    /// - Returns: Entry if found, nil otherwise
    public func getEntry(hash: EntryHash) async throws -> Entry? {
        let url = config.nodeURL.appendingPathComponent("/api/v1/entries/\(hash)")

        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIngleError.requestFailed
        }

        if httpResponse.statusCode == 404 {
            return nil
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw AIngleError.requestFailed
        }

        return try JSONDecoder().decode(Entry.self, from: data)
    }

    /// Get node information.
    /// - Returns: Node information
    public func getNodeInfo() async throws -> NodeInfo {
        let url = config.nodeURL.appendingPathComponent("/api/v1/info")

        var request = URLRequest(url: url)
        request.httpMethod = "GET"

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw AIngleError.requestFailed
        }

        return try JSONDecoder().decode(NodeInfo.self, from: data)
    }

    /// Subscribe to real-time updates.
    /// - Returns: AsyncStream of entries
    public func subscribe() -> AsyncStream<Entry> {
        AsyncStream { continuation in
            let task = session.webSocketTask(with: config.wsURL)
            self.wsTask = task
            task.resume()

            func receive() {
                task.receive { result in
                    switch result {
                    case .success(let message):
                        switch message {
                        case .string(let text):
                            if let data = text.data(using: .utf8),
                               let entry = try? JSONDecoder().decode(Entry.self, from: data) {
                                continuation.yield(entry)
                            }
                        case .data(let data):
                            if let entry = try? JSONDecoder().decode(Entry.self, from: data) {
                                continuation.yield(entry)
                            }
                        @unknown default:
                            break
                        }
                        receive()
                    case .failure:
                        continuation.finish()
                    }
                }
            }

            receive()

            continuation.onTermination = { _ in
                task.cancel(with: .goingAway, reason: nil)
            }
        }
    }

    /// Close the client.
    public func close() {
        wsTask?.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
    }
}

// MARK: - Private Types

private struct CreateEntryResponse: Decodable {
    let hash: EntryHash
}

private struct AnyEncodable: Encodable {
    private let encode: (Encoder) throws -> Void

    init<T: Encodable>(_ wrapped: T) {
        self.encode = wrapped.encode
    }

    func encode(to encoder: Encoder) throws {
        try encode(encoder)
    }
}
