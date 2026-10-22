/// What the current translation session is doing, shown by `ContentView`.
enum SessionState: Equatable {
    case idle
    case listening
    /// Conversación en curso pero sin escuchar (botón de pausa): el micrófono se libera, la
    /// conversación sigue en pantalla sin guardarse, y se puede reanudar. Detener desde aquí la
    /// termina y la guarda.
    case paused
    case error(String)
}
