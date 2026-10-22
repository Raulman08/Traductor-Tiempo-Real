/// What the current translation session is doing, shown by `ContentView`.
enum SessionState: Equatable {
    case idle
    case listening
    case error(String)
}
