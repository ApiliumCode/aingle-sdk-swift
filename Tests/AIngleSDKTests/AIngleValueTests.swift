import XCTest
@testable import AIngleSDK

/// Round-trip tests for the untagged ``AIngleValue`` union and related models.
final class AIngleValueTests: XCTestCase {
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private func roundTrip(_ value: AIngleValue) throws -> AIngleValue {
        let data = try encoder.encode(value)
        return try decoder.decode(AIngleValue.self, from: data)
    }

    func testStringEncodesUntagged() throws {
        let data = try encoder.encode(AIngleValue.string("hello"))
        XCTAssertEqual(String(data: data, encoding: .utf8), "\"hello\"")
        XCTAssertEqual(try roundTrip(.string("hello")), .string("hello"))
    }

    func testIntEncodesUntagged() throws {
        let data = try encoder.encode(AIngleValue.int(42))
        XCTAssertEqual(String(data: data, encoding: .utf8), "42")
        XCTAssertEqual(try roundTrip(.int(42)), .int(42))
    }

    func testDoubleRoundTrips() throws {
        XCTAssertEqual(try roundTrip(.double(4.5)), .double(4.5))
    }

    func testBoolEncodesUntagged() throws {
        let data = try encoder.encode(AIngleValue.bool(true))
        XCTAssertEqual(String(data: data, encoding: .utf8), "true")
        XCTAssertEqual(try roundTrip(.bool(true)), .bool(true))
    }

    func testNodeRefEncodesAsObject() throws {
        let data = try encoder.encode(AIngleValue.node("http://example.org/thing"))
        let json = String(data: data, encoding: .utf8) ?? ""
        XCTAssertTrue(json.contains("\"node\""))
        // Assert on a slash-free fragment: JSONEncoder may escape forward slashes
        // as "\/", so matching the full URL literally is brittle. The round-trip
        // below is the real integrity check.
        XCTAssertTrue(json.contains("example.org"))
        XCTAssertEqual(
            try roundTrip(.node("http://example.org/thing")),
            .node("http://example.org/thing")
        )
    }

    func testBoolDecodesBeforeInt() throws {
        let decoded = try decoder.decode(AIngleValue.self, from: Data("false".utf8))
        XCTAssertEqual(decoded, .bool(false))
    }

    func testTripleDecodesWithNodeObject() throws {
        let json = """
        { "subject": "s", "predicate": "p", "object": { "node": "http://x/y" }, "created_at": "now" }
        """
        let triple = try decoder.decode(Triple.self, from: Data(json.utf8))
        XCTAssertEqual(triple.subject, "s")
        XCTAssertEqual(triple.object, .node("http://x/y"))
        XCTAssertEqual(triple.createdAt, "now")
    }

    func testTripleDecodesWithScalarObject() throws {
        let json = """
        { "subject": "s", "predicate": "p", "object": 7 }
        """
        let triple = try decoder.decode(Triple.self, from: Data(json.utf8))
        XCTAssertEqual(triple.object, .int(7))
        XCTAssertNil(triple.id)
    }

    func testValueLiterals() {
        let s: AIngleValue = "text"
        let i: AIngleValue = 3
        let d: AIngleValue = 2.5
        let b: AIngleValue = true
        XCTAssertEqual(s, .string("text"))
        XCTAssertEqual(i, .int(3))
        XCTAssertEqual(d, .double(2.5))
        XCTAssertEqual(b, .bool(true))
    }
}
