import Foundation

// MARK: - Value type (untagged union)

/// A triple's `object` value.
///
/// The Cortex API serializes this as an untagged JSON union:
/// - string  -> `"hello"`
/// - integer -> `42`
/// - float   -> `4.2`
/// - boolean -> `true`
/// - node ref (IRI) -> `{ "node": "http://example.org/thing" }`
///
/// `AIngleValue` encodes and decodes as the raw JSON value with no wrapping tag.
public enum AIngleValue: Codable, Sendable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case node(String)

    public init(from decoder: Decoder) throws {
        // A node ref is the only object-shaped form; try it first.
        if let container = try? decoder.container(keyedBy: NodeCodingKeys.self),
           let iri = try? container.decode(String.self, forKey: .node) {
            self = .node(iri)
            return
        }

        let container = try decoder.singleValueContainer()

        // Bool must be attempted before the numeric types: on some platforms a
        // JSON `true`/`false` would otherwise decode as an Int (1/0).
        if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
            return
        }
        if let int = try? container.decode(Int.self) {
            self = .int(int)
            return
        }
        if let double = try? container.decode(Double.self) {
            self = .double(double)
            return
        }
        if let string = try? container.decode(String.self) {
            self = .string(string)
            return
        }

        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "AIngleValue could not be decoded as string, int, double, bool, or node ref."
        )
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .node(let iri):
            var container = encoder.container(keyedBy: NodeCodingKeys.self)
            try container.encode(iri, forKey: .node)
        case .string(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .int(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .double(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .bool(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        }
    }

    private enum NodeCodingKeys: String, CodingKey {
        case node
    }
}

extension AIngleValue: ExpressibleByStringLiteral,
                       ExpressibleByIntegerLiteral,
                       ExpressibleByFloatLiteral,
                       ExpressibleByBooleanLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .int(value) }
    public init(floatLiteral value: Double) { self = .double(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}

// MARK: - Dynamic JSON

/// A type-erased JSON value used for the free-form `data` payload on memory
/// entries. Round-trips arbitrary JSON (null, bool, number, string, array,
/// object).
public enum AIngleJSON: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([AIngleJSON])
    case object([String: AIngleJSON])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int.self) {
            self = .int(int)
        } else if let double = try? container.decode(Double.self) {
            self = .double(double)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let array = try? container.decode([AIngleJSON].self) {
            self = .array(array)
        } else if let object = try? container.decode([String: AIngleJSON].self) {
            self = .object(object)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "AIngleJSON could not decode value."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

extension AIngleJSON: ExpressibleByNilLiteral,
                      ExpressibleByStringLiteral,
                      ExpressibleByIntegerLiteral,
                      ExpressibleByFloatLiteral,
                      ExpressibleByBooleanLiteral,
                      ExpressibleByArrayLiteral,
                      ExpressibleByDictionaryLiteral {
    public init(nilLiteral: ()) { self = .null }
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .int(value) }
    public init(floatLiteral value: Double) { self = .double(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: AIngleJSON...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, AIngleJSON)...) {
        self = .object(Dictionary(uniqueKeysWithValues: elements))
    }
}

// MARK: - Error

/// A typed error raised by ``AIngleClient``.
public struct AIngleError: Error, Sendable, Equatable, CustomStringConvertible {
    /// HTTP status code, when the failure came from a non-2xx response.
    public let status: Int?
    /// Human-readable message describing the failure.
    public let message: String

    public init(status: Int?, message: String) {
        self.status = status
        self.message = message
    }

    /// Build an error from a non-2xx HTTP response, extracting a message from
    /// the JSON body when present.
    static func from(status: Int, body: Data) -> AIngleError {
        var message = "Request failed with status \(status)."
        if let apiError = try? JSONDecoder().decode(APIErrorBody.self, from: body),
           let apiMessage = apiError.resolvedMessage {
            message = apiMessage
        } else if let text = String(data: body, encoding: .utf8),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            message = text
        }
        return AIngleError(status: status, message: message)
    }

    public var description: String {
        if let status = status {
            return "AIngleError(status: \(status), message: \(message))"
        }
        return "AIngleError(message: \(message))"
    }
}

/// Best-effort decoder for common error body shapes (`{ "message": ... }` or
/// `{ "error": ... }`).
private struct APIErrorBody: Decodable {
    let message: String?
    let error: String?

    var resolvedMessage: String? { message ?? error }
}

// MARK: - Health & stats

public struct HealthComponent: Codable, Sendable, Equatable {
    public let status: String
    public let message: String?
}

public struct HealthComponents: Codable, Sendable, Equatable {
    public let graph: HealthComponent
    public let logic: HealthComponent
}

public struct Health: Codable, Sendable, Equatable {
    public let status: String
    public let components: HealthComponents
}

public struct GraphStats: Codable, Sendable, Equatable {
    public let tripleCount: Int
    public let subjectCount: Int
    public let predicateCount: Int
    public let objectCount: Int

    enum CodingKeys: String, CodingKey {
        case tripleCount = "triple_count"
        case subjectCount = "subject_count"
        case predicateCount = "predicate_count"
        case objectCount = "object_count"
    }
}

public struct ServerStats: Codable, Sendable, Equatable {
    public let connectedClients: Int
    public let uptimeSeconds: Int
    public let version: String

    enum CodingKeys: String, CodingKey {
        case connectedClients = "connected_clients"
        case uptimeSeconds = "uptime_seconds"
        case version
    }
}

public struct Stats: Codable, Sendable, Equatable {
    public let graph: GraphStats
    public let server: ServerStats
}

// MARK: - Memory

public struct RememberRequest: Codable, Sendable, Equatable {
    public let entryType: String
    public let data: AIngleJSON
    public let tags: [String]
    public let importance: Double
    public let embedding: [Double]?

    public init(
        entryType: String,
        data: AIngleJSON,
        tags: [String] = [],
        importance: Double = 0,
        embedding: [Double]? = nil
    ) {
        self.entryType = entryType
        self.data = data
        self.tags = tags
        self.importance = importance
        self.embedding = embedding
    }

    enum CodingKeys: String, CodingKey {
        case entryType = "entry_type"
        case data
        case tags
        case importance
        case embedding
    }
}

public struct RememberResponse: Codable, Sendable, Equatable {
    public let id: String
}

public struct RecallRequest: Codable, Sendable, Equatable {
    public let text: String?
    public let tags: [String]
    public let entryType: String?
    public let minImportance: Double?
    public let limit: Int?

    public init(
        text: String? = nil,
        tags: [String] = [],
        entryType: String? = nil,
        minImportance: Double? = nil,
        limit: Int? = nil
    ) {
        self.text = text
        self.tags = tags
        self.entryType = entryType
        self.minImportance = minImportance
        self.limit = limit
    }

    enum CodingKeys: String, CodingKey {
        case text
        case tags
        case entryType = "entry_type"
        case minImportance = "min_importance"
        case limit
    }
}

public struct RecallResult: Codable, Sendable, Equatable {
    public let id: String
    public let entryType: String
    public let data: AIngleJSON
    public let tags: [String]
    public let importance: Double
    public let relevance: Double
    public let source: String
    public let createdAt: String
    public let lastAccessed: String
    public let accessCount: Int

    enum CodingKeys: String, CodingKey {
        case id
        case entryType = "entry_type"
        case data
        case tags
        case importance
        case relevance
        case source
        case createdAt = "created_at"
        case lastAccessed = "last_accessed"
        case accessCount = "access_count"
    }
}

public struct VectorSearchRequest: Codable, Sendable, Equatable {
    public let embedding: [Double]
    public let k: Int
    public let minSimilarity: Double
    public let entryType: String?
    public let tags: [String]?

    public init(
        embedding: [Double],
        k: Int,
        minSimilarity: Double = 0,
        entryType: String? = nil,
        tags: [String]? = nil
    ) {
        self.embedding = embedding
        self.k = k
        self.minSimilarity = minSimilarity
        self.entryType = entryType
        self.tags = tags
    }

    enum CodingKeys: String, CodingKey {
        case embedding
        case k
        case minSimilarity = "min_similarity"
        case entryType = "entry_type"
        case tags
    }
}

public struct MemoryStats: Codable, Sendable, Equatable {
    public let stmCount: Int
    public let stmCapacity: Int
    public let ltmEntityCount: Int
    public let ltmLinkCount: Int
    public let totalMemoryBytes: Int

    enum CodingKeys: String, CodingKey {
        case stmCount = "stm_count"
        case stmCapacity = "stm_capacity"
        case ltmEntityCount = "ltm_entity_count"
        case ltmLinkCount = "ltm_link_count"
        case totalMemoryBytes = "total_memory_bytes"
    }
}

// MARK: - Triples

public struct Triple: Codable, Sendable, Equatable {
    public let id: String?
    public let subject: String
    public let predicate: String
    public let object: AIngleValue
    public let createdAt: String?

    public init(
        id: String? = nil,
        subject: String,
        predicate: String,
        object: AIngleValue,
        createdAt: String? = nil
    ) {
        self.id = id
        self.subject = subject
        self.predicate = predicate
        self.object = object
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id
        case subject
        case predicate
        case object
        case createdAt = "created_at"
    }
}

/// A triple as sent to the create/batch endpoints (no server-assigned fields).
public struct CreateTriple: Codable, Sendable, Equatable {
    public let subject: String
    public let predicate: String
    public let object: AIngleValue

    public init(subject: String, predicate: String, object: AIngleValue) {
        self.subject = subject
        self.predicate = predicate
        self.object = object
    }
}

public struct ListTriplesResponse: Codable, Sendable, Equatable {
    public let triples: [Triple]
    public let total: Int
    public let limit: Int
    public let offset: Int
}

public struct BatchTriplesRequest: Codable, Sendable, Equatable {
    public let triples: [CreateTriple]

    public init(triples: [CreateTriple]) {
        self.triples = triples
    }
}

public struct BatchTriplesResponse: Codable, Sendable, Equatable {
    public let inserted: [Triple]
    public let total: Int
    public let duplicates: Int
}

// MARK: - Query

public struct QueryRequest: Codable, Sendable, Equatable {
    public let subject: String?
    public let predicate: String?
    public let object: AIngleValue?
    public let limit: Int?

    public init(
        subject: String? = nil,
        predicate: String? = nil,
        object: AIngleValue? = nil,
        limit: Int? = nil
    ) {
        self.subject = subject
        self.predicate = predicate
        self.object = object
        self.limit = limit
    }
}

public struct QueryResponse: Codable, Sendable, Equatable {
    public let matches: [Triple]
    public let total: Int
    public let pattern: QueryRequest
}

public struct SubjectsResponse: Codable, Sendable, Equatable {
    public let subjects: [String]
    public let total: Int
}

public struct PredicatesResponse: Codable, Sendable, Equatable {
    public let predicates: [String]
    public let total: Int
}
