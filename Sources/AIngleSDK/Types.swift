import Foundation

/// Entry hash (Blake3 hash as hex string)
public typealias EntryHash = String

/// Agent public key (Ed25519 as hex string)
public typealias AgentPubKey = String

/// Entry in the AIngle DAG
public struct Entry: Codable, Sendable {
    /// Unique hash of this entry
    public let hash: EntryHash
    /// Author's public key
    public let author: AgentPubKey
    /// Parent entry hashes
    public let parents: [EntryHash]
    /// Entry payload
    public let data: AnyCodable
    /// Creation timestamp
    public let timestamp: Int64
    /// Sequence number for this author
    public let sequence: UInt32
    /// Entry signature
    public let signature: String
}

/// Node information
public struct NodeInfo: Codable, Sendable {
    /// Node ID
    public let nodeId: String
    /// Node version
    public let version: String
    /// Uptime in seconds
    public let uptime: Int64
    /// Number of entries
    public let entriesCount: Int64
    /// Number of connected peers
    public let peersCount: Int
    /// Storage backend
    public let storageBackend: String
    /// Enabled features
    public let features: [String]

    enum CodingKeys: String, CodingKey {
        case nodeId = "node_id"
        case version
        case uptime
        case entriesCount = "entries_count"
        case peersCount = "peers_count"
        case storageBackend = "storage_backend"
        case features
    }
}

/// Peer information
public struct PeerInfo: Codable, Sendable {
    /// Peer ID
    public let peerId: String
    /// Peer address
    public let address: String
    /// Connection quality (0-100)
    public let quality: Int
    /// Last seen timestamp
    public let lastSeen: Int64
    /// Peer's latest sequence number
    public let latestSeq: UInt32

    enum CodingKeys: String, CodingKey {
        case peerId = "peer_id"
        case address
        case quality
        case lastSeen = "last_seen"
        case latestSeq = "latest_seq"
    }
}

/// SDK Error
public enum AIngleError: Error, Sendable {
    case connectionFailed
    case timeout
    case notFound
    case invalidEntry
    case storageError
    case networkError
    case authError
    case requestFailed
    case decodingError
}

/// Type-erased Codable for dynamic data
public struct AnyCodable: Codable, Sendable {
    public let value: Any

    public init(_ value: Any) {
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self.value = NSNull()
        } else if let bool = try? container.decode(Bool.self) {
            self.value = bool
        } else if let int = try? container.decode(Int.self) {
            self.value = int
        } else if let double = try? container.decode(Double.self) {
            self.value = double
        } else if let string = try? container.decode(String.self) {
            self.value = string
        } else if let array = try? container.decode([AnyCodable].self) {
            self.value = array.map { $0.value }
        } else if let dictionary = try? container.decode([String: AnyCodable].self) {
            self.value = dictionary.mapValues { $0.value }
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Cannot decode value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()

        switch value {
        case is NSNull:
            try container.encodeNil()
        case let bool as Bool:
            try container.encode(bool)
        case let int as Int:
            try container.encode(int)
        case let double as Double:
            try container.encode(double)
        case let string as String:
            try container.encode(string)
        case let array as [Any]:
            try container.encode(array.map { AnyCodable($0) })
        case let dictionary as [String: Any]:
            try container.encode(dictionary.mapValues { AnyCodable($0) })
        default:
            throw EncodingError.invalidValue(value, EncodingError.Context(codingPath: container.codingPath, debugDescription: "Cannot encode value"))
        }
    }
}
