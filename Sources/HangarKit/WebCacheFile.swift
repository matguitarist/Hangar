import Foundation

/// What asking a site gave: its answer, that it has nothing, or no answer at all.
public enum WebAnswer<Value: Sendable>: Sendable {
    case found(Value)
    case missing
    /// The site couldn't be reached and nothing was kept from before.
    case unreachable

    public var value: Value? { if case let .found(value) = self { value } else { nil } }
}

extension WebAnswer: Equatable where Value: Equatable {}

/// Asks a wiki, saying who asks.
enum WikiRequest {
    static func data(_ url: URL) async throws -> (data: Data, status: Int, contentType: String?) {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Hangar (macOS game library)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = response as? HTTPURLResponse
        return (data, http?.statusCode ?? 0, http?.value(forHTTPHeaderField: "Content-Type"))
    }

    /// The body of a 200 answer; anything else throws.
    static func body(_ url: URL) async throws -> Data {
        let answer = try await data(url)
        guard answer.status == 200 else { throw URLError(.badServerResponse) }
        return answer.data
    }
}

/// One answer from the web kept in a JSON file: used while it's fresh, asked again after `maxAge`,
/// and used however old when the web can't be reached. "Nothing found" is cached too, as nil, for a day
/// only: a page added since, or a site that briefly said "not found", gets another chance tomorrow.
struct WebCacheFile<Value: Codable & Sendable>: Sendable {
    let url: URL
    let maxAge: TimeInterval
    var missingMaxAge: TimeInterval = 86400

    private struct Stored: Codable {
        var fetched: Date
        var value: Value?
    }

    /// The cached value while fresh, else `fetch`'s (saved), else the old one when `fetch` throws.
    /// `force` asks again however fresh the file is (Refresh Details).
    func value(now: Date, force: Bool = false, fetch: @Sendable () async throws -> Value?) async -> Value? {
        await answer(now: now, force: force, fetch: fetch).value
    }

    /// The same, telling "nothing found" from "couldn't ask".
    func answer(now: Date, force: Bool = false, fetch: @Sendable () async throws -> Value?) async -> WebAnswer<Value> {
        let cached = (try? Data(contentsOf: url)).flatMap { try? Self.decoder.decode(Stored.self, from: $0) }
        if !force, let cached, now.timeIntervalSince(cached.fetched) < (cached.value == nil ? min(maxAge, missingMaxAge) : maxAge) {
            return cached.value.map { .found($0) } ?? .missing
        }
        do {
            let value = try await fetch()
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Self.encoder.encode(Stored(fetched: now, value: value)).write(to: url, options: .atomic)
            return value.map { .found($0) } ?? .missing
        } catch {
            guard let cached else { return .unreachable }
            return cached.value.map { .found($0) } ?? .missing
        }
    }

    static var encoder: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
    static var decoder: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
