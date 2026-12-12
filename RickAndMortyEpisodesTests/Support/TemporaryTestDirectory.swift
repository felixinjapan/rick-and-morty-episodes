import Foundation
import Testing

struct TemporaryTestDirectory: SuiteTrait, TestTrait, TestScoping {
    @TaskLocal private static var directory: URL?

    var isRecursive: Bool { true }

    static var current: URL {
        guard let directory else { preconditionFailure("The test suite needs TemporaryTestDirectory()") }
        return directory
    }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else {
            try await function()
            return
        }

        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await Self.$directory.withValue(directory) { try await function() }
    }
}
