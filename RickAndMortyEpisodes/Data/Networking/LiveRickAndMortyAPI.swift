import Foundation
import os

struct LiveRickAndMortyAPI: RickAndMortyAPI {
    private static let logger = Logger(category: "LiveRickAndMortyAPI")

    private let baseURL: URL
    private let transport: HTTPTransport

    init(
        baseURL: URL,
        transport: HTTPTransport
    ) {
        self.baseURL = baseURL
        self.transport = transport
    }

    func episodes(page: Int) async throws -> EpisodePage {
        guard let page = try await episodes(page: page, ifNoneMatch: nil) else { throw APIError.invalidResponse }
        return page
    }

    func episodes(
        page: Int,
        ifNoneMatch revision: String?
    ) async throws -> EpisodePage? {
        var components = URLComponents(
            url: baseURL.appending(path: "episode"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [URLQueryItem(name: "page", value: String(page))]
        guard let url = components?.url else { throw APIError.invalidResponse }

        var request = URLRequest(url: url)
        // The API marks pages cacheable for 90 days, so the default policy can answer from the
        // local HTTP cache without asking the server.
        // The app saves pages and their ETags itself.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let revision {
            request.setValue(revision, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await send(
            request, accepting: "application/json", allowingNotModified: revision != nil
        )
        if response.statusCode == 304 { return nil }
        let dto: EpisodePageDTO = try decode(data, from: url)
        return dto.toDomain(revision: response.value(forHTTPHeaderField: "ETag"))
    }

    func character(id: Int) async throws -> CharacterDetails {
        let dto: CharacterDTO = try await get(baseURL.appending(path: "character/\(id)"))
        return dto.toDomain()
    }

    func characters(ids: [Int]) async throws -> [CharacterDetails] {
        guard let first = ids.first else { return [] }
        if ids.count == 1 { return [try await character(id: first)] }
        let path = ids.map(String.init).joined(separator: ",")
        let dtos: [CharacterDTO] = try await get(baseURL.appending(path: "character/\(path)"))
        return dtos.map { $0.toDomain() }
    }

    func portrait(from url: URL) async throws -> Data {
        let (data, _) = try await send(URLRequest(url: url), accepting: "image/*")
        guard ImageValidation.isImage(data) else {
            Self.logger.error("The portrait from \(url, privacy: .public) is not an image")
            throw APIError.decoding
        }
        return data
    }

    /// Character details.
    /// The app saves them itself and decides when they expire (`CharacterCachePolicy`), so a
    /// request it makes must reach the server: the API marks responses cacheable for 90 days, which
    /// would let the local HTTP cache answer instead.
    private func get<Response: Decodable>(_ url: URL) async throws -> Response {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await send(request, accepting: "application/json")
        return try decode(data, from: url)
    }

    private func decode<Response: Decodable>(
        _ data: Data,
        from url: URL
    ) throws -> Response {
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            // The error names the field and type that didn't match, which is what's needed to
            // diagnose an API change.
            // It contains no user data: the API is public.
            Self.logger.error("""
                Decoding \(Response.self, privacy: .public) from \(url, privacy: .public) failed: \
                \(String(describing: error), privacy: .public)
                """)
            throw APIError.decoding
        }
    }

    /// A 304 counts as success only when the request asked for one with `If-None-Match`.
    private func send(
        _ request: URLRequest,
        accepting contentType: String,
        allowingNotModified: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.setValue(contentType, forHTTPHeaderField: "Accept")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw APIError.from(error)
        }

        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 304, allowingNotModified { return (data, http) }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.http(statusCode: http.statusCode)
        }
        return (data, http)
    }
}
