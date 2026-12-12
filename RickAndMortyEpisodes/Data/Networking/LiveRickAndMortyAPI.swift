import Foundation
import os

struct LiveRickAndMortyAPI: RickAndMortyAPI {
    private let logger = Logger(category: "LiveRickAndMortyAPI")

    private let baseURL: URL
    private let transport: HTTPTransport

    init(
        baseURL: URL,
        transport: HTTPTransport
    ) {
        self.baseURL = baseURL
        self.transport = transport
    }

    func episodes(
        page: Int,
        ifNoneMatch revision: String?
    ) async throws -> EpisodePage? {
        let url = baseURL
            .appending(path: "episode")
            .appending(queryItems: [URLQueryItem(name: "page", value: String(page))])
        let (data, response) = try await send(makeJSONRequest(url, ifNoneMatch: revision))
        if response.statusCode == 304 { return nil }
        let dto: EpisodePageDTO = try decode(data, from: url)
        return dto.toDomain(revision: response.value(forHTTPHeaderField: "ETag"))
    }

    func character(id: Int) async throws -> CharacterDetails {
        let dto: CharacterDTO = try await getJSON(baseURL.appending(path: "character/\(id)"))
        return dto.toDomain()
    }

    func characters(ids: [Int]) async throws -> [CharacterDetails] {
        guard let first = ids.first else { return [] }
        if ids.count == 1 { return [try await character(id: first)] }
        let path = ids.map(String.init).joined(separator: ",")
        let dtos: [CharacterDTO] = try await getJSON(baseURL.appending(path: "character/\(path)"))
        return dtos.map { $0.toDomain() }
    }

    func portrait(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        let (data, _) = try await send(request)
        guard ImageValidation.isImage(data) else {
            logger.error("The portrait from \(url, privacy: .public) is not an image")
            throw APIError.decoding
        }
        return data
    }

    private func getJSON<Response: Decodable>(_ url: URL) async throws -> Response {
        let (data, _) = try await send(makeJSONRequest(url))
        return try decode(data, from: url)
    }

    /// Skips the local HTTP cache: the API marks responses cacheable for 90 days, so it could answer
    /// without asking the server.
    /// The app saves episodes and characters itself and decides when they expire.
    private func makeJSONRequest(
        _ url: URL,
        ifNoneMatch revision: String? = nil
    ) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(revision, forHTTPHeaderField: "If-None-Match")
        return request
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
            logger.error("""
                Decoding \(Response.self, privacy: .public) from \(url, privacy: .public) failed: \
                \(String(describing: error), privacy: .public)
                """)
            throw APIError.decoding
        }
    }

    /// A 304 counts as success only when the request asked for one with `If-None-Match`.
    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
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
        let allowsNotModified = request.value(forHTTPHeaderField: "If-None-Match") != nil
        guard (200..<300).contains(http.statusCode) || (http.statusCode == 304 && allowsNotModified) else {
            throw APIError.http(statusCode: http.statusCode)
        }
        return (data, http)
    }
}
