import SwiftUI

/// Совместимая замена `@State`: в новых SDK атрибут `@State` — макрос,
/// плагин которого поставляется только с Xcode. Эта обёртка над
/// `SwiftUI.State` не требует макросов и работает со сборкой на одних
/// Command Line Tools.
@propertyWrapper
struct AvedoState<Value>: DynamicProperty {
    private var storage: State<Value>

    init(wrappedValue: Value) {
        storage = State(wrappedValue: wrappedValue)
    }

    init(initialValue: Value) {
        storage = State(initialValue: initialValue)
    }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> {
        storage.projectedValue
    }
}
