import Foundation
import ImageIO

struct PortraitLoader {
    private let repository: any PortraitRepository
    private let maxPixelSize: Int

    /// The default fits the largest portrait in the character list: 80 points, or 240 pixels on a 3x display.
    init(
        repository: any PortraitRepository,
        maxPixelSize: Int = 240
    ) {
        self.repository = repository
        self.maxPixelSize = maxPixelSize
    }

    var loadThumbnail: LoadThumbnail {
        { await thumbnail(for: $0) }
    }

    /// `nil` if the load was cancelled.
    func thumbnail(for character: CharacterDetails) async -> PortraitResult? {
        do {
            try Task.checkCancellation()
            let data = try await repository.portrait(for: character)
            try Task.checkCancellation()
            return await Self.thumbnail(from: data, maxPixelSize: maxPixelSize)
                .map(PortraitResult.image) ?? .unavailable
        } catch is CancellationError {
            return nil
        } catch {
            return .unavailable
        }
    }

    @concurrent
    private static func thumbnail(
        from data: Data,
        maxPixelSize: Int
    ) async -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
