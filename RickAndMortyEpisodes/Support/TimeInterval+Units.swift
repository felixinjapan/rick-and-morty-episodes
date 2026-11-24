import Foundation

extension TimeInterval {
    static func seconds(_ value: Double) -> TimeInterval { value }
    static func hours(_ value: Double) -> TimeInterval { value * 60 * 60 }
    static func days(_ value: Double) -> TimeInterval { value * 24 * 60 * 60 }
}
