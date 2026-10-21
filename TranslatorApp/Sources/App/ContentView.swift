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
    @State private var glossaryStore = GlossaryStore()
    @State private var showGlossary = false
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

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()

            // Vuelta a la estructura confirmada en dispositivo real antes del rediseño (ver
            // `git show 9bce23b:.../ContentView.swift`): `VStack` sin ningún `.frame(maxWidth:/
            // maxHeight: .infinity)` ni `.safeAreaInset`, solo `Spacer(minLength:)` repartiendo
            // el hueco. Las versiones con `ScrollView`+`.safeAreaInset`+frame explícito a
            // pantalla completa se probaron todas y ninguna llenaba la pantalla en real device
            // (quedaba una franja negra arriba/abajo, inmune a los cuatro intentos) — este
            // `VStack` con `Spacer` es el único patrón confirmado que sí la llena. El coste es
            // que el contenido ya no se desplaza si es muy largo; por eso `historyView` tiene su
            // propio `ScrollView` acotado en vez de dejar crecer toda la pantalla sin límite.
            VStack(spacing: 0) {
                header
                Spacer(minLength: 12)
                cardsArea
                Spacer(minLength: 12)
                micArea
            }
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
        .sheet(isPresented: $showGlossary) {
            GlossaryView(store: glossaryStore)
        }
    }

    // MARK: - Cabecera

    private var header: some View {
        HStack {
            statusChip
            Spacer()
            HStack(spacing: 14) {
                languageChip
                if viewModel.state != .listening && viewModel.hasConversationOnScreen {
                    clearConversationButton
                        .transition(.opacity)
                }
                glossaryButton
                savedConversationsButton
            }
            .animation(.spring(response: 0.3, dampingFraction: 1.0), value: viewModel.hasConversationOnScreen)
            // Vibración al limpiar. Va en el contenedor y no en el botón, porque el botón
            // desaparece en el mismo instante en que se pulsa.
            .sensoryFeedback(.impact(weight: .light), trigger: viewModel.hasConversationOnScreen) { old, new in
                old && !new
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    /// Solo aparece con la sesión parada y algo en pantalla. No pide confirmación: lo que borra
    /// ya está guardado en "Conversaciones guardadas".
    private var clearConversationButton: some View {
        Button {
            viewModel.clearConversation()
        } label: {
            Image(systemName: "eraser")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(palette.muted)
        }
        .accessibilityLabel("Limpiar pantalla")
        .accessibilityHint("Quita la última conversación de la pantalla. Sigue disponible en Conversaciones guardadas.")
    }

    private var glossaryButton: some View {
        Button {
            showGlossary = true
        } label: {
            Image(systemName: "character.book.closed")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(palette.muted)
        }
        .accessibilityLabel("Glosario")
        .accessibilityHint("Palabras y nombres que el traductor debe reconocer mejor.")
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

    private var cardsArea: some View {
        VStack(spacing: 12) {
            englishCard
            spanishCard
        }
        .padding(.horizontal, 16)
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
                    // Límite defensivo: sin esto, una frase muy larga podría crecer sin tope y
                    // empujar el resto de la pantalla — ver nota en `body` sobre por qué ya no
                    // hay ningún `ScrollView`/`.frame(maxHeight: .infinity)` que absorba eso.
                    .lineLimit(4)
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
                        .lineLimit(4)
                }
                if viewModel.isTranslating {
                    TypingDots(color: Palette.accent)
                }
            }
        }
    }

    /// Traducciones anteriores de esta sesión, de más a menos reciente, sin límite de líneas por
    /// frase — para leerlas enteras basta con bajar. `ScrollView` acotado a una altura fija (no
    /// toda la pantalla, como se probó antes y no funcionaba en real device): esto es lo único
    /// de la tarjeta que puede crecer sin límite (hasta 5 frases, cada una potencialmente larga),
    /// así que es lo único con su propio scroll — el resto de la pantalla usa `Spacer`, igual
    /// que la versión confirmada en dispositivo real antes del rediseño. El desvanecido por
    /// antigüedad es sutil a propósito (antes era casi ilegible a partir de la 3ª entrada) para
    /// que las frases más atrás se puedan seguir leyendo.
    private var historyView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(viewModel.previousExchanges.enumerated()), id: \.element.id) { index, exchange in
                    Text(exchange.spanish)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.outMuted)
                        .opacity(1 - (Double(index) * 0.08))
                }
            }
        }
        .frame(maxHeight: 130)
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
                latencyRow("Retraso (última frase)", viewModel.latency.lastPerceivedDelay)
                latencyRow("Retraso medio", viewModel.latency.averagePerceivedDelay)
                latencyRow("Peor retraso", viewModel.latency.worstPerceivedDelay)
                Divider().padding(.vertical, 4)
                ForEach(PipelineStage.allCases, id: \.self) { stage in
                    latencyRow(stage.label, viewModel.latency.lastDurations[stage])
                }
            }
            .padding(.top, 8)
        } label: {
            // El retraso percibido va en la propia etiqueta: es la cifra que importa y se ve
            // sin abrir el desplegable.
            Text(latencyLabel)
                .font(.caption)
                .foregroundStyle(palette.muted)
        }
        .padding(.horizontal, 20)
        .tint(palette.muted)
    }

    private var latencyLabel: String {
        guard let delay = viewModel.latency.lastPerceivedDelay else { return "Detalles técnicos" }
        return "Detalles técnicos · retraso \(Self.formatSeconds(delay))"
    }

    private func latencyRow(_ title: String, _ duration: Duration?) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(duration.map(Self.formatSeconds) ?? "—")
        }
        .font(.caption.monospaced())
        .foregroundStyle(palette.muted)
    }

    /// "1,8 s" — un decimal basta para ver si una mejora baja el retraso o no.
    private static func formatSeconds(_ duration: Duration) -> String {
        let seconds = Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
        return seconds.formatted(.number.precision(.fractionLength(1))) + " s"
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
    /// Con región explícita: con "en" a secas, en iOS 27.0.1 el framework rechazaba el idioma de
    /// origen ("Failed to validate requested source locale of en", `TranslationErrorDomain`
    /// Code=18) y no traducía nada. Ver docs/MEJORAS.md §6 "Traducción rota".
    private static let source = Locale.Language(identifier: "en-US")
    private static let target = Locale.Language(identifier: "es-ES")

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .translationTask(source: Self.source, target: Self.target) { session in
                // Diagnóstico en la consola de Xcode: si no sale `installed`, el problema es de
                // idiomas descargados (Ajustes → Apps → Traducir → Idiomas descargados), no de código.
                let status = await LanguageAvailability().status(from: Self.source, to: Self.target)
                print("[Traductor] Disponibilidad en-US → es-ES: \(status)")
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
