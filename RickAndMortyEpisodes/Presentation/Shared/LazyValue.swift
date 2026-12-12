/// Builds a value on first use and keeps it.
/// `State(initialValue:)` evaluates its argument on every `View.init`; with this in `@State`, that
/// only creates a closure, not a view model.
@MainActor
final class LazyValue<Value> {
    private(set) lazy var value = make()
    private let make: () -> Value

    init(_ make: @escaping () -> Value) {
        self.make = make
    }
}
