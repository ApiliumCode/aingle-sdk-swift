import Foundation

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The AIngle SDK version.
public let aingleSDKVersion = "0.2.0"

/// A client for the AIngle Cortex REST API.
///
/// AIngle is the verifiable memory cortex for AI agents: a semantic graph plus
/// vector memory served over HTTP. Construct a client and call the async
/// methods below.
///
/// Example:
/// ```swift
/// let client = AIngleClient()
///
/// let id = try await client.remember(
///     entryType: "note",
///     data: ["text": "Ada prefers dark mode."],
///     tags: ["preference"],
///     importance: 0.8
/// )
///
/// let hits = try await client.recall(text: "dark mode", limit: 5)
/// for hit in hits {
///     print(hit.id, hit.relevance)
/// }
/// ```
public actor AIngleClient {
    private let baseURL: URL
    private let token: String?
    private let session: URLSession

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        return decoder
    }()

    /// Create a client.
    ///
    /// - Parameters:
    ///   - baseURL: Base URL of the Cortex server. Defaults to
    ///     `http://127.0.0.1:19090`.
    ///   - token: Optional bearer token for a namespace-protected server.
    ///   - timeout: Per-request timeout in seconds. Defaults to 30.
    public init(
        baseURL: URL = URL(string: "http://127.0.0.1:19090")!,
        token: String? = nil,
        timeout: TimeInterval = 30
    ) {
        self.baseURL = baseURL
        self.token = token

        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = timeout
        self.session = URLSession(configuration: configuration)
    }

    // MARK: - Health & stats

    /// Server health, including per-component status.
    public func health() async throws -> Health {
        try await send(method: "GET", path: "/api/v1/health")
    }

    /// Aggregate graph and server statistics.
    public func stats() async throws -> Stats {
        try await send(method: "GET", path: "/api/v1/stats")
    }

    // MARK: - Memory

    /// Store a memory entry.
    ///
    /// - Returns: The id assigned to the stored entry.
    @discardableResult
    public func remember(
        entryType: String,
        data: AIngleJSON,
        tags: [String] = [],
        importance: Double = 0,
        embedding: [Double]? = nil
    ) async throws -> String {
        let request = RememberRequest(
            entryType: entryType,
            data: data,
            tags: tags,
            importance: importance,
            embedding: embedding
        )
        let response: RememberResponse = try await send(
            method: "POST",
            path: "/api/v1/memory/remember",
            body: request
        )
        return response.id
    }

    /// Recall memory entries by text, tags, type, and importance.
    public func recall(
        text: String? = nil,
        tags: [String] = [],
        entryType: String? = nil,
        minImportance: Double? = nil,
        limit: Int? = nil
    ) async throws -> [RecallResult] {
        let request = RecallRequest(
            text: text,
            tags: tags,
            entryType: entryType,
            minImportance: minImportance,
            limit: limit
        )
        return try await send(
            method: "POST",
            path: "/api/v1/memory/recall",
            body: request
        )
    }

    /// Semantic (vector) search over memory using a precomputed embedding.
    public func search(
        embedding: [Double],
        k: Int,
        minSimilarity: Double = 0,
        entryType: String? = nil,
        tags: [String]? = nil
    ) async throws -> [RecallResult] {
        let request = VectorSearchRequest(
            embedding: embedding,
            k: k,
            minSimilarity: minSimilarity,
            entryType: entryType,
            tags: tags
        )
        return try await send(
            method: "POST",
            path: "/api/v1/memory/search",
            body: request
        )
    }

    /// Short and long term memory statistics.
    public func memoryStats() async throws -> MemoryStats {
        try await send(method: "GET", path: "/api/v1/memory/stats")
    }

    /// Delete a memory entry by id.
    public func forget(_ id: String) async throws {
        try await sendVoid(
            method: "DELETE",
            path: "/api/v1/memory/\(encodePathSegment(id))"
        )
    }

    // MARK: - Triples

    /// Create a triple in the semantic graph.
    @discardableResult
    public func createTriple(
        subject: String,
        predicate: String,
        object: AIngleValue
    ) async throws -> Triple {
        let request = CreateTriple(
            subject: subject,
            predicate: predicate,
            object: object
        )
        return try await send(
            method: "POST",
            path: "/api/v1/triples",
            body: request
        )
    }

    /// Insert multiple triples in a single request.
    @discardableResult
    public func createTriples(_ triples: [CreateTriple]) async throws -> BatchTriplesResponse {
        let request = BatchTriplesRequest(triples: triples)
        return try await send(
            method: "POST",
            path: "/api/v1/triples/batch",
            body: request
        )
    }

    /// List triples, optionally filtered by subject, predicate, or object.
    public func listTriples(
        subject: String? = nil,
        predicate: String? = nil,
        object: AIngleValue? = nil,
        limit: Int? = nil,
        offset: Int? = nil
    ) async throws -> ListTriplesResponse {
        var query: [URLQueryItem] = []
        if let subject = subject { query.append(URLQueryItem(name: "subject", value: subject)) }
        if let predicate = predicate { query.append(URLQueryItem(name: "predicate", value: predicate)) }
        if let object = object { query.append(URLQueryItem(name: "object", value: try objectQueryValue(object))) }
        if let limit = limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        if let offset = offset { query.append(URLQueryItem(name: "offset", value: String(offset))) }
        return try await send(method: "GET", path: "/api/v1/triples", query: query)
    }

    /// Fetch a single triple by id.
    public func getTriple(_ id: String) async throws -> Triple {
        try await send(
            method: "GET",
            path: "/api/v1/triples/\(encodePathSegment(id))"
        )
    }

    /// Delete a triple by id.
    public func deleteTriple(_ id: String) async throws {
        try await sendVoid(
            method: "DELETE",
            path: "/api/v1/triples/\(encodePathSegment(id))"
        )
    }

    // MARK: - Query

    /// Match triples against a pattern.
    public func query(
        subject: String? = nil,
        predicate: String? = nil,
        object: AIngleValue? = nil,
        limit: Int? = nil
    ) async throws -> QueryResponse {
        let request = QueryRequest(
            subject: subject,
            predicate: predicate,
            object: object,
            limit: limit
        )
        return try await send(
            method: "POST",
            path: "/api/v1/query",
            body: request
        )
    }

    /// Distinct subjects, optionally scoped to a predicate.
    public func subjects(
        predicate: String? = nil,
        limit: Int? = nil
    ) async throws -> SubjectsResponse {
        var query: [URLQueryItem] = []
        if let predicate = predicate { query.append(URLQueryItem(name: "predicate", value: predicate)) }
        if let limit = limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        return try await send(method: "GET", path: "/api/v1/query/subjects", query: query)
    }

    /// Distinct predicates, optionally scoped to a subject.
    public func predicates(
        subject: String? = nil,
        limit: Int? = nil
    ) async throws -> PredicatesResponse {
        var query: [URLQueryItem] = []
        if let subject = subject { query.append(URLQueryItem(name: "subject", value: subject)) }
        if let limit = limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        return try await send(method: "GET", path: "/api/v1/query/predicates", query: query)
    }

    // MARK: - Transport

    /// An empty request body sentinel, used for GET/DELETE requests.
    private struct EmptyBody: Encodable {}

    private func send<Response: Decodable, Body: Encodable>(
        method: String,
        path: String,
        query: [URLQueryItem] = [],
        body: Body
    ) async throws -> Response {
        let data = try await perform(method: method, path: path, query: query, body: body)
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw AIngleError(status: nil, message: "Failed to decode response: \(error)")
        }
    }

    private func send<Response: Decodable>(
        method: String,
        path: String,
        query: [URLQueryItem] = []
    ) async throws -> Response {
        let empty: EmptyBody? = nil
        let data = try await perform(method: method, path: path, query: query, body: empty)
        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw AIngleError(status: nil, message: "Failed to decode response: \(error)")
        }
    }

    private func sendVoid(
        method: String,
        path: String,
        query: [URLQueryItem] = []
    ) async throws {
        let empty: EmptyBody? = nil
        _ = try await perform(method: method, path: path, query: query, body: empty)
    }

    private func perform<Body: Encodable>(
        method: String,
        path: String,
        query: [URLQueryItem],
        body: Body?
    ) async throws -> Data {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            throw AIngleError(status: nil, message: "Invalid URL for path \(path).")
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw AIngleError(status: nil, message: "Could not build URL for path \(path).")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            do {
                request.httpBody = try encoder.encode(body)
            } catch {
                throw AIngleError(status: nil, message: "Failed to encode request body: \(error)")
            }
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AIngleError(status: nil, message: "Network request failed: \(error.localizedDescription)")
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIngleError(status: nil, message: "Response was not an HTTP response.")
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw AIngleError.from(status: httpResponse.statusCode, body: data)
        }
        return data
    }

    // MARK: - Helpers

    /// Serialize an ``AIngleValue`` for use as a query-string filter.
    private func objectQueryValue(_ value: AIngleValue) throws -> String {
        switch value {
        case .string(let string):
            return string
        case .int(let int):
            return String(int)
        case .double(let double):
            return String(double)
        case .bool(let bool):
            return bool ? "true" : "false"
        case .node:
            let data = try encoder.encode(value)
            return String(data: data, encoding: .utf8) ?? ""
        }
    }

    private func encodePathSegment(_ segment: String) -> String {
        segment.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? segment
    }
}
