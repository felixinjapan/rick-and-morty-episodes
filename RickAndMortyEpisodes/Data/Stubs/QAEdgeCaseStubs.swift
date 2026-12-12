#if DEBUG
import Foundation
import os

// DEBUG-only QA hooks for manual edge-case testing on the simulator. Not in release builds.
//
// Launch arguments:
//   -networkDelay <seconds>   Waits before every request (live API or stubs), to see loading states.
//   -stubEdgeCases            Serves the recorded responses from StubData with edge cases mixed in,
//                             through the real LiveRickAndMortyAPI parsing. Its cache is reset on launch.
//
// Edge cases (all in the first page / the Pilot's characters, so they are easy to reach):
//   Episode 2  "Lawnmower Dog"   air_date null               -> unknown air date
//   Episode 3  "Anatomy Park"    air_date "TBA"              -> unreadable air date
//   Episode 4                    very long name
//   Episode 5                    code "Special"              -> "Other episodes" section
//   Episode 6                    no characters
//   Episode 7                    adds #99999 (missing), a duplicate and a bad URL;
//                                its first character batch fails once with 503 -> Retry bar
//   Character #35                very long name with emoji and right-to-left text
//   Character #38                portrait 404                -> placeholder
//   Character #62                portrait is not an image    -> placeholder
//   Character #92                status "Weird", empty origin
//   Page 2                       first request fails with 503 -> footer Retry
//   Page 1                       second request fails with 503 -> pull-to-refresh error banner
enum QAEdgeCaseStubs {
    static func networkDelay(from defaults: UserDefaults = .standard) -> Double {
        max(0, defaults.double(forKey: "networkDelay"))
    }

    /// Also reads the `stubEdgeCases` default, so it can be set with
    /// `xcrun simctl spawn <device> defaults write dev.felixinjapan.RickAndMortyEpisodes stubEdgeCases -bool YES`.
    static func isEnabled(
        _ arguments: [String],
        defaults: UserDefaults = .standard
    ) -> Bool {
        arguments.contains("-stubEdgeCases") || defaults.bool(forKey: "stubEdgeCases")
    }

    static let cacheDirectory = URL.temporaryDirectory.appending(path: "QA Edge Cases", directoryHint: .isDirectory)

    static func makeAPI() -> LiveRickAndMortyAPI {
        try? FileManager.default.removeItem(at: cacheDirectory)
        return LiveRickAndMortyAPI(
            baseURL: URL(string: "https://recorded.invalid/api")!,
            transport: .delayed(.edgeCases, by: networkDelay())
        )
    }
}

extension HTTPTransport {
    static func delayed(
        _ base: HTTPTransport,
        by seconds: Double
    ) -> HTTPTransport {
        guard seconds > 0 else { return base }
        return HTTPTransport { request in
            try await Task.sleep(for: .seconds(seconds))
            return try await base.send(request)
        }
    }

    static let edgeCases: HTTPTransport = {
        let counts = OSAllocatedUnfairLock(initialState: [String: Int]())
        @Sendable func count(_ key: String) -> Int {
            counts.withLock { $0[key, default: 0] += 1; return $0[key]! }
        }
        @Sendable func reply(
            _ url: URL,
            status: Int,
            body: Data = Data(#"{"error":"stub"}"#.utf8)
        ) -> (Data, URLResponse) {
            (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }

        return HTTPTransport { request in
            guard let url = request.url else { throw URLError(.badURL) }
            let path = url.pathComponents
            let page = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "page" }?.value

            if path.last == "episode", let page {
                let attempt = count("page-\(page)")
                if page == "2", attempt == 1 { return reply(url, status: 503) }
                if page == "1", attempt == 2 { return reply(url, status: 503) }
                let (data, response) = try await HTTPTransport.recorded.send(request)
                return (page == "1" ? editEpisodes(data) : data, response)
            }

            if path.dropLast().last == "avatar" {
                switch path.last {
                case "38.jpeg": return reply(url, status: 404)
                case "62.jpeg": return reply(url, status: 200, body: Data("not an image".utf8))
                default: return try await HTTPTransport.recorded.send(request)
                }
            }

            if path.dropLast().last == "character", let ids = path.last {
                if ids.split(separator: ",").contains("99999"), count("batch-99999") == 1 {
                    return reply(url, status: 503)
                }
                let (data, response) = try await HTTPTransport.recorded.send(request)
                return (editCharacters(data), response)
            }

            return try await HTTPTransport.recorded.send(request)
        }
    }()

    private static func editEpisodes(_ data: Data) -> Data {
        guard var page = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var results = page["results"] as? [[String: Any]] else { return data }
        for index in results.indices {
            switch results[index]["id"] as? Int {
            case 2: results[index]["air_date"] = NSNull()
            case 3: results[index]["air_date"] = "TBA"
            case 4: results[index]["name"] = "M. Night Shaym-Aliens! The Extended Director's Cut "
                + "With A Title Long Enough To Wrap Over Several Lines"
            case 5: results[index]["episode"] = "Special"
            case 6: results[index]["characters"] = [String]()
            case 7:
                var characters = results[index]["characters"] as? [String] ?? []
                characters += [
                    "https://rickandmortyapi.com/api/character/99999",
                    characters.first ?? "",
                    "not a url",
                ]
                results[index]["characters"] = characters
            default: break
            }
        }
        page["results"] = results
        return (try? JSONSerialization.data(withJSONObject: page)) ?? data
    }

    private static func editCharacters(_ data: Data) -> Data {
        func edit(_ character: [String: Any]) -> [String: Any] {
            var character = character
            switch character["id"] as? Int {
            case 35:
                character["name"] = "Bepisian 🛸 偏遠太空站の住人 مرحبا بالعالم with an extremely long name that keeps going"
            case 92:
                character["status"] = "Weird"
                character["origin"] = ["name": "", "url": ""]
            default: break
            }
            return character
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return data }
        let edited: Any = if let list = object as? [[String: Any]] {
            list.map(edit)
        } else if let one = object as? [String: Any] {
            edit(one)
        } else {
            object
        }
        return (try? JSONSerialization.data(withJSONObject: edited)) ?? data
    }
}
#endif
