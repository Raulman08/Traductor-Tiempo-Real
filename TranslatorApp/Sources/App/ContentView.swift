import AVFoundation
import SwiftUI
import UIKit
@preconcurrency import Translation

/// Pantalla principal: dos tarjetas (inglés/español), con la de español en color invertido
/// respecto al tema para que la traducción destaque. Paleta y animaciones (anillos del botón,
/// cursor parpadeante, puntos de "traduciendo") replican el mockup de diseño
/// (`voice-translator-mobile-interface`) — ver `Palette` más abajo para los valores exactos.
/// Transiciones de estado con springs críticamente amortiguados (sin rebote: esto no es un
/// gesto con momentum, es una respuesta de la app) — ver docs/DECISIONS.md si se toca el motivo.
struct ContentView: View {
    @State private var conversationStore: ConversationStore
    @State private var viewModel: SessionViewModel
    @State private var showLatencyDetail = false
    @State private var justCopied = false
    @State private var showSavedConversations = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var palette: Palette { Palette.current(for: colorScheme) }

    init() {
        // `viewModel` necesita el mismo `conversationStore` para poder guardar la sesión al
        // parar — se construyen juntos aquí en vez de dar un valor por defecto a `viewModel`,
        // que no podría capturar una instancia que todavía no existe.
        let store = ConversationStore()
        _conversationStore = State(initialValue: store)
        _viewModel = State(initialValue: SessionViewModel(conversationStore: store))
    }

    // DIAGNÓSTICO TEMPORAL — ver docs/ARCHITECTURE.md §Diagnóstico del hueco negro. Con esto en
    // `true`, `body` ignora toda la pantalla real y pinta solo un rectángulo rojo a pantalla
    // completa. Si el hueco negro arriba/abajo sigue apareciendo incluso así, confirma que el
    // problema NO está en este archivo (ni en ningún `.frame`/`ScrollView`/`safeAreaInset` de
    // aquí) sino en algo de más bajo nivel (Info.plist, launch screen, configuración de
    // XcodeGen). Volver a `false` (y borrar este bloque) en cuanto se tenga el diagnóstico.
    private let diagnosticMode = true

    var body: some View {
        if diagnosticMode {
            return AnyView(Color.red.ignoresSafeArea())
        }
        return AnyView(realBody)
    }

    private var realBody: some View {
        ZStack {
            palette.background.ignoresSafeArea()

            // `cardsArea` (el `ScrollView`) es el contenido raíz y header/micArea se "anclan"
            // arriba/abajo con `.safeAreaInset`, en vez de los tres metidos en un `VStack` con
            // `.frame(maxHeight: .infinity)` en cardsArea. Ese `VStack` anidando un `ScrollView`
            // flexible no se expandía de forma fiable (confirmado en dispositivo real: la
            // tarjeta de español se cortaba a media altura y quedaba un hueco sin usar antes del
            // botón) — `.safeAreaInset` existe justo para "cabecera/pie fijos + contenido que se
            // desplaza en medio" y no depende de ese reparto de espacio ambiguo.
            //
            // El `.frame(maxWidth:/maxHeight: .infinity)` final es necesario: confirmado en
            // dispositivo real que, sin él, el conjunto `cardsArea` + sus dos `.safeAreaInset`
            // se queda con el tamaño ideal de su contenido (cabecera + tarjetas + botón), no con
            // el de toda la pantalla — el `ZStack` lo centraba entonces en un hueco más pequeño
            // que su propio fondo, dejando negro de verdad (no el fondo oscuro de la app)
            // arriba y abajo.
            cardsArea
                .safeAreaInset(edge: .top, spacing: 0) { header }
                .safeAreaInset(edge: .bottom, spacing: 0) { micArea }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(TranslationSessionHost())
        .task {
            // Pide el permiso de micrófono en cuanto se abre la pantalla, no al pulsar
            // "Iniciar": si el aviso del sistema todavía está pendiente cuando arranca
            // `AVAudioEngine`, la captura empieza "a medias" y la primera sesión no escucha
            // nada aunque no haya ningún error visible.
            let granted = await AVAudioApplication.requestRecordPermission()
            if !granted {
                viewModel.reportMicrophonePermissionDenied()
            }
        }
        .sheet(isPresented: $showSavedConversations) {
            SavedConversationsView(store: conversationStore)
        }
    }

    // MARK: - Cabecera

    private var header: some View {
        HStack {
            statusChip
            Spacer()
            HStack(spacing: 14) {
                languageChip
                savedConversationsButton
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    private var savedConversationsButton: some View {
        Button {
            showSavedConversations = true
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(palette.muted)
        }
        .accessibilityLabel("Conversaciones guardadas")
    }

    private var statusChip: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
            Text(statusText)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(statusColor)
                .contentTransition(.opacity)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(palette.chip, in: Capsule())
        .animation(.spring(response: 0.3, dampingFraction: 1.0), value: statusText)
    }

    private var languageChip: some View {
        HStack(spacing: 8) {
            Text("EN").font(.system(size: 13, weight: .semibold)).tracking(0.4)
            Text("→").opacity(0.6)
            Text("ES").font(.system(size: 13, weight: .semibold)).tracking(0.4)
        }
        .foregroundStyle(palette.muted)
    }

    private var statusText: String {
        switch viewModel.state {
        case .idle: "Detenido"
        case .listening: viewModel.isTranslating ? "Traduciendo…" : "Escuchando…"
        case .error: "Necesita atención"
        }
    }

    private var statusColor: Color {
        switch viewModel.state {
        case .idle: palette.muted
        case .listening: viewModel.isTranslating ? .orange : Palette.accent
        case .error: .red
        }
    }

    // MARK: - Tarjetas

    // `ScrollView` en vez de un `VStack` con `.frame(maxHeight: .infinity)`: con contenido
    // largo (transcripción larga, varias frases en el historial) ya no hay forma de que el
    // contenido empuje la cabecera o el botón de micro fuera de la pantalla — lo que no cabe se
    // desplaza, nunca desborda. Sin `.frame(maxHeight: .infinity)` aquí: ahora es `body` quien
    // ancla header/micArea con `.safeAreaInset`, así que este `ScrollView` recibe directamente
    // el tamaño completo que le da el `ZStack`, sin pasar por el reparto de espacio de un
    // `VStack` que no se expandía de forma fiable.
    private var cardsArea: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 12) {
                englishCard
                spanishCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 4)
        }
    }

    private var englishCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ENGLISH")
                .font(.system(size: 12, weight: .semibold))
                .tracking(1)
                .foregroundStyle(palette.muted)
            englishBody
        }
        // El padding va ANTES del `.frame(maxWidth:.infinity)`: si fuera al revés, el
        // contenido se expande primero a todo el ancho disponible y el padding se suma por
        // fuera, desbordando el espacio real que le dio `cardsArea` — la tarjeta acababa más
        // ancha/alta de lo permitido y empujaba el resto de la pantalla fuera de los bordes.
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(palette.inCard, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .animation(.spring(response: 0.3, dampingFraction: 1.0), value: viewModel.transcript)
    }

    @ViewBuilder
    private var englishBody: some View {
        if viewModel.transcript.isEmpty {
            Text("Pulsa el micrófono para empezar a hablar.")
                .font(.system(size: 19))
                .foregroundStyle(palette.muted)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(viewModel.transcript)
                    .font(.system(size: 19))
                    .foregroundStyle(palette.inInk)
                if viewModel.state == .listening {
                    BlinkingCaret(color: Palette.accent)
                }
            }
        }
    }

    private var spanishCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 8) {
                    Circle().fill(Palette.accent).frame(width: 6, height: 6)
                    Text("ESPAÑOL")
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(1)
                        .foregroundStyle(palette.outMuted)
                }
                Spacer()
                if showCopyButton {
                    copyButton
                }
            }
            translationBody
            if !viewModel.previousExchanges.isEmpty {
                Divider().overlay(palette.outChip)
                historyView
            }
        }
        // Sin `maxHeight: .infinity` aquí: dentro de un `ScrollView` no hay una altura fija que
        // "rellenar" — la tarjeta debe medir lo que pida su contenido (incluido el historial
        // completo) y dejar que sea el `ScrollView` quien se desplace, no esta tarjeta quien se
        // estire sin límite.
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(palette.outCard, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: palette.outShadow, radius: palette.outShadowRadius, y: palette.outShadowY)
        .animation(.spring(response: 0.35, dampingFraction: 1.0), value: viewModel.translation)
        .animation(.spring(response: 0.35, dampingFraction: 1.0), value: viewModel.state)
    }

    private var showCopyButton: Bool {
        guard case .error = viewModel.state else {
            return !viewModel.translation.isEmpty
        }
        return false
    }

    private var copyButton: some View {
        Button {
            UIPasteboard.general.string = viewModel.translation
            justCopied = true
            Task {
                try? await Task.sleep(for: .milliseconds(1400))
                justCopied = false
            }
        } label: {
            Text(justCopied ? "Copiado" : "Copiar")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.outInk)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.outChip, in: Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .contentTransition(.opacity)
        .animation(.spring(response: 0.3, dampingFraction: 1.0), value: justCopied)
    }

    @ViewBuilder
    private var translationBody: some View {
        if case .error(let message) = viewModel.state {
            Text(message)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.red)
        } else if viewModel.translation.isEmpty && !viewModel.isTranslating {
            Text("La traducción aparecerá aquí.")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(palette.outMuted)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !viewModel.translation.isEmpty {
                    Text(viewModel.translation)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(palette.outInk)
                }
                if viewModel.isTranslating {
                    TypingDots(color: Palette.accent)
                }
            }
        }
    }

    /// Traducciones anteriores de esta sesión, de más a menos reciente, sin límite de líneas —
    /// la tarjeta ahora vive dentro de un `ScrollView`, así que una frase larga simplemente
    /// ocupa más alto en vez de truncarse; para volver a verla entera basta con bajar. El
    /// desvanecido por antigüedad es sutil a propósito (antes era casi ilegible a partir de la
    /// 3ª entrada) para que las frases más atrás se puedan seguir leyendo.
    private var historyView: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(viewModel.previousExchanges.enumerated()), id: \.element.id) { index, exchange in
                Text(exchange.spanish)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.outMuted)
                    .opacity(1 - (Double(index) * 0.08))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 1.0), value: viewModel.previousExchanges)
    }

    // MARK: - Botón de micrófono

    private var micArea: some View {
        VStack(spacing: 14) {
            ZStack {
                if viewModel.state == .listening && !reduceMotion {
                    PulsingRings(color: Palette.accent, diameter: 88, duration: 2, maxScale: 1.9)
                }
                micButton
            }
            .frame(width: 88, height: 88)

            Text(micLabel)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(micLabelColor)
                .contentTransition(.opacity)
                .animation(.spring(response: 0.3, dampingFraction: 1.0), value: micLabel)

            latencyDisclosure
        }
        .padding(.top, 34)
        .padding(.bottom, 24)
    }

    private var micButton: some View {
        Button(action: viewModel.toggle) {
            ZStack {
                Circle()
                    .fill(micButtonBackground)
                    .frame(width: 88, height: 88)
                    .shadow(color: micGlowColor, radius: micGlowRadius, y: micGlowY)
                if viewModel.state == .listening {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(micButtonInk)
                        .frame(width: 26, height: 26)
                } else {
                    // SF Symbol en vez de copiar el SVG a mano del mockup: Apple ya envía este
                    // mismo glifo (cápsula + arco) de forma nativa y accesible.
                    Image(systemName: "mic")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(micButtonInk)
                }
            }
        }
        .buttonStyle(PressableButtonStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: viewModel.state)
        .animation(.spring(response: 0.3, dampingFraction: 1.0), value: viewModel.state)
        .accessibilityLabel(viewModel.state == .listening ? "Detener" : "Iniciar traducción")
        .accessibilityHint(
            viewModel.state == .listening
                ? "Detiene la escucha y la traducción"
                : "Empieza a escuchar y traducir en voz alta"
        )
    }

    private var micLabel: String {
        viewModel.state == .listening ? "Detener" : "Iniciar"
    }

    private var micLabelColor: Color {
        viewModel.state == .listening ? Palette.accent : palette.ink
    }

    private var micButtonBackground: Color {
        viewModel.state == .listening ? Palette.accent : palette.idleButton
    }

    private var micButtonInk: Color {
        viewModel.state == .listening ? Color(hex: 0x06210f) : palette.idleButtonInk
    }

    private var micGlowColor: Color {
        viewModel.state == .listening ? Palette.accent.opacity(0.45) : .black.opacity(0.25)
    }

    private var micGlowRadius: CGFloat { viewModel.state == .listening ? 18 : 12 }
    private var micGlowY: CGFloat { viewModel.state == .listening ? 6 : 5 }

    // MARK: - Latencia (info de depuración, oculta por defecto)

    private var latencyDisclosure: some View {
        DisclosureGroup(isExpanded: $showLatencyDetail) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(PipelineStage.allCases, id: \.self) { stage in
                    HStack {
                        Text(stage.rawValue.capitalized)
                        Spacer()
                        Text(latencyText(for: stage))
                    }
                    .font(.caption.monospaced())
                    .foregroundStyle(palette.muted)
                }
            }
            .padding(.top, 8)
        } label: {
            Text("Detalles técnicos")
                .font(.caption)
                .foregroundStyle(palette.muted)
        }
        .padding(.horizontal, 20)
        .tint(palette.muted)
    }

    private func latencyText(for stage: PipelineStage) -> String {
        guard let duration = viewModel.latency.lastDurations[stage] else { return "—" }
        return duration.formatted()
    }
}

/// Paleta exacta del mockup de diseño (`voice-translator-mobile-interface`): la tarjeta
/// de español usa SIEMPRE la luminosidad opuesta a la del resto de la pantalla (clara sobre
/// fondo oscuro, oscura sobre fondo claro) para que la traducción destaque como contenido
/// protagonista — no es un accidente de diseño, hay que preservarlo si se retoca cualquier color.
private struct Palette {
    let background: Color
    let ink: Color
    let muted: Color
    let chip: Color
    let inCard: Color
    let inInk: Color
    let outCard: Color
    let outInk: Color
    let outMuted: Color
    let outChip: Color
    let outShadow: Color
    let outShadowRadius: CGFloat
    let outShadowY: CGFloat
    let idleButton: Color
    let idleButtonInk: Color

    static let accent = Color(hex: 0x34d17a)

    static func current(for scheme: ColorScheme) -> Palette {
        scheme == .light ? .light : .dark
    }

    static let dark = Palette(
        background: Color(hex: 0x0e0f10),
        ink: Color(hex: 0xf3f4f1),
        muted: Color(hex: 0x7d817c),
        chip: Color(hex: 0x1a1c1d),
        inCard: Color(hex: 0x18191b),
        inInk: Color(hex: 0xe6e8e4),
        outCard: Color(hex: 0xf3f4f0),
        outInk: Color(hex: 0x0e0f10),
        outMuted: Color(hex: 0x6f746e),
        outChip: Color(hex: 0xe2e4df),
        outShadow: .clear,
        outShadowRadius: 0,
        outShadowY: 0,
        idleButton: Color(hex: 0xf3f4f1),
        idleButtonInk: Color(hex: 0x0e0f10)
    )

    static let light = Palette(
        background: Color(hex: 0xfafaf8),
        ink: Color(hex: 0x121313),
        muted: Color(hex: 0x8a8d88),
        chip: Color(hex: 0xefefec),
        inCard: Color(hex: 0xf0f1ed),
        inInk: Color(hex: 0x262826),
        outCard: Color(hex: 0x141515),
        outInk: Color(hex: 0xf6f7f4),
        outMuted: Color(hex: 0x8f948d),
        outChip: Color(hex: 0x262828),
        outShadow: .black.opacity(0.18),
        outShadowRadius: 30,
        outShadowY: 12,
        idleButton: Color(hex: 0x141515),
        idleButtonInk: Color(hex: 0xfafaf8)
    )
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255
        )
    }
}

/// Dos círculos rellenos que crecen desde el tamaño del botón hasta `maxScale` mientras se
/// desvanecen, desfasados entre sí — igual que el mockup (`@keyframes vt-ring`). Marco fijo
/// (`diameter`) y solo `scaleEffect`/`opacity` cambian por fotograma: cambiar el `.frame()` en
/// cada tick hace que el contenedor se reajuste sin parar y la pantalla alrededor "rebote" — ver
/// PROJECT_STATUS.md §3.
private struct PulsingRings: View {
    let color: Color
    let diameter: CGFloat
    let duration: Double
    let maxScale: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            ZStack {
                ForEach(0..<2, id: \.self) { index in
                    let phase = phase(at: context.date, index: index)
                    Circle()
                        .fill(color)
                        .frame(width: diameter, height: diameter)
                        .scaleEffect(1 + phase * (maxScale - 1))
                        .opacity(0.55 * (1 - phase))
                }
            }
        }
    }

    private func phase(at date: Date, index: Int) -> Double {
        let offset = duration / 2 * Double(index)
        let t = (date.timeIntervalSinceReferenceDate + offset) / duration
        return t - t.rounded(.down)
    }
}

/// Cursor parpadeante tras la transcripción en vivo (`@keyframes vt-blink` del mockup).
private struct BlinkingCaret: View {
    let color: Color

    var body: some View {
        TimelineView(.animation) { context in
            Rectangle()
                .fill(color)
                .frame(width: 2, height: 18)
                .opacity(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : 0)
        }
    }
}

/// Los tres puntos "escribiendo" mientras se espera la traducción de la frase ya capturada
/// (`@keyframes vt-type` del mockup): suben y se iluminan en cascada, con marco fijo por punto.
private struct TypingDots: View {
    let color: Color

    var body: some View {
        TimelineView(.animation) { context in
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { index in
                    let phase = bouncePhase(at: context.date, index: index)
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)
                        .opacity(0.25 + 0.75 * phase)
                        .offset(y: -3 * phase)
                }
            }
        }
    }

    private func bouncePhase(at date: Date, index: Int) -> Double {
        let period = 1.2
        let delay = Double(index) * 0.15
        let raw = (date.timeIntervalSinceReferenceDate - delay) / period
        let t = raw - raw.rounded(.down)
        if t < 0.4 { return t / 0.4 }
        if t < 0.8 { return 1 - (t - 0.4) / 0.4 }
        return 0
    }
}

/// Feedback instantáneo al tocar (no al soltar): la escala cambia en cuanto `isPressed` pasa a
/// `true`, con un spring crítico (sin rebote) — ver docs/apple-design sobre por qué la
/// respuesta al tacto no puede esperar al gesto completo.
private struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 1.0), value: configuration.isPressed)
    }
}

#Preview {
    ContentView()
}

/// Vista invisible montada una sola vez, durante toda la vida de `ContentView`, para obtener la
/// `TranslationSession` que `OnDeviceEngine` necesita — es la única forma documentada de
/// conseguir una (ver docs/ENGINES.md y docs/DECISIONS.md). Drena `TranslationBridge.shared`
/// mientras esta vista exista, que es siempre que la app está en pantalla.
private struct TranslationSessionHost: View {
    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .translationTask(
                source: Locale.Language(identifier: "en"),
                target: Locale.Language(identifier: "es")
            ) { session in
                try? await session.prepareTranslation()
                for await request in TranslationBridge.shared.requests() {
                    do {
                        let response = try await session.translate(request.text)
                        request.continuation.resume(returning: response.targetText)
                    } catch {
                        request.continuation.resume(throwing: error)
                    }
                }
            }
    }
}
