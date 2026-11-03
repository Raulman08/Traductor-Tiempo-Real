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
    @State private var showSavedConversations = false
    @State private var glossaryStore = AppModel.shared.glossaryStore
    @State private var showGlossary = false
    @State private var studyStore = AppModel.shared.studyStore
    @State private var showStudy = false
    /// Modo conversación con dos iPhones (pantalla aparte, `TwoPhoneView`).
    @State private var showTwoPhone = false
    /// "Traducir con la cámara" (pantalla aparte, `CameraTranslateView`).
    @State private var showCamera = false
    /// El dedo está sobre el botón "Responder" (para no llamar a `beginReply()` en cada
    /// movimiento del gesto).
    @State private var isHoldingReply = false
    /// Menú lateral a pantalla completa (se abre con ⋯ o deslizando desde el borde derecho).
    @State private var isMenuOpen = false
    /// "Detectar idioma": se aplica al pulsar Iniciar (ver `SessionViewModel.isAutoDetectSession`).
    @AppStorage(EngineConfiguration.autoDetectLanguageKey) private var autoDetectLanguage = false
    /// "Solo subtítulos": la traducción solo se lee (ver `SessionViewModel.isSubtitlesOnly`).
    @AppStorage(EngineConfiguration.subtitlesOnlyKey) private var subtitlesOnly = false
    /// Idioma de la otra persona (`ConversationLanguage`); vacío = inglés.
    @AppStorage(ConversationLanguage.storageKey) private var foreignLanguageID = ""
    /// Idioma del usuario (`ConversationLanguage.mine`); vacío = español.
    @AppStorage(ConversationLanguage.mineStorageKey) private var myLanguageID = ""
    @State private var showLanguagePicker = false
    /// "Idioma principal" del menú lateral (el del usuario).
    @State private var showMainLanguagePicker = false
    /// Desplazamiento del dedo mientras se arrastra el menú (abriéndolo desde el borde o
    /// cerrándolo); 0 cuando no se arrastra.
    @State private var menuDrag: CGFloat = 0
    /// Frase que se está corrigiendo a mano (hoja `EditExchangeView`).
    @State private var editingExchange: ConversationExchange?
    /// Frase de la que se va a guardar solo una parte para el Repaso.
    @State private var partialStudyExchange: ConversationExchange?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var palette: Palette { Palette.current(for: colorScheme) }

    private var myLanguage: ConversationLanguage {
        myLanguageID.isEmpty ? .spanish : ConversationLanguage(identifier: myLanguageID)
    }

    private var foreignLanguage: ConversationLanguage {
        foreignLanguageID.isEmpty ? .english : ConversationLanguage(identifier: foreignLanguageID)
    }

    init() {
        // Los mismos para todas las pantallas (ver `AppModel`).
        _conversationStore = State(initialValue: AppModel.shared.conversationStore)
        _viewModel = State(initialValue: AppModel.shared.viewModel)
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()

            // Cabecera arriba, chat ocupando todo el hueco (el `ScrollView` se expande solo) y
            // botón abajo. Nota: la "franja negra" que obligó a evitar `ScrollView` a pantalla
            // completa no era de SwiftUI sino de la falta de `UILaunchScreen` (ver
            // docs/DEBUG_LOG.md), así que este patrón estándar ya es seguro.
            VStack(spacing: 0) {
                header
                // Vista aparte: así cada palabra reconocida solo redibuja el chat, no la cabecera,
                // el menú ni los botones (mejora de rendimiento, 22/10/2026).
                ChatView(
                    viewModel: viewModel,
                    studyStore: studyStore,
                    palette: palette,
                    editingExchange: $editingExchange,
                    partialStudyExchange: $partialStudyExchange
                )
                micArea
            }

            sideMenuLayer
        }
        // Una sesión de traducción por sentido (inglés → español para la otra persona, español →
        // inglés para "Responder hablando" y el modo de dos iPhones).
        // `.id`: al cambiar el idioma se crean de nuevo, con su par de idiomas nuevo.
        .background(TranslationSessionHost(direction: .otherToMine).id(foreignLanguageID + "|" + myLanguageID))
        .background(TranslationSessionHost(direction: .mineToOther).id(foreignLanguageID + "|" + myLanguageID))
        .task {
            // Elige las voces (lento) en segundo plano ya al abrir, no al pulsar Iniciar: si no,
            // el botón se queda en blanco un momento antes de ponerse verde.
            Task.detached(priority: .utility) {
                OnDeviceEngine.prewarmVoices()
            }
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
            SavedConversationsView(store: conversationStore, studyStore: studyStore)
        }
        .sheet(isPresented: $showMainLanguagePicker) {
            NavigationStack {
                LanguagePickerView(role: .mine)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Listo") { showMainLanguagePicker = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showLanguagePicker) {
            LanguagesView()
        }
        .sheet(isPresented: $showGlossary) {
            GlossaryView(store: glossaryStore)
        }
        .sheet(isPresented: $showStudy) {
            StudyView(store: studyStore)
        }
        .fullScreenCover(isPresented: $showTwoPhone) {
            TwoPhoneView(conversationStore: conversationStore)
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraTranslateView()
        }
        .sheet(item: $partialStudyExchange) { exchange in
            PartialStudySaveView(exchange: exchange, store: studyStore)
        }
        .sheet(item: $editingExchange) { exchange in
            EditExchangeView(exchange: exchange) { original, translation in
                viewModel.updateExchange(exchange.id, original: original, translation: translation)
            }
        }
        // Confirmación al guardar una frase para repasar (el menú se cierra solo).
        .sensoryFeedback(.success, trigger: studyStore.cards.count) { old, new in
            new > old
        }
    }

    // MARK: - Cabecera

    private var header: some View {
        HStack {
            statusChip
            Spacer()
            HStack(spacing: 14) {
                // Recordatorio de que no va a sonar nada (si no, parecería que la voz falla).
                if subtitlesOnly {
                    Image(systemName: "captions.bubble")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.muted)
                        .accessibilityLabel("Solo subtítulos: la traducción no suena")
                }
                languageChip
                if viewModel.canClearConversation {
                    clearConversationButton
                        .transition(.opacity)
                }
                moreMenu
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

    /// Botón ⋯: abre el menú lateral con las pantallas secundarias. Antes eran tres iconos
    /// sueltos en la cabecera (demasiado llena) y después un menú flotante; el usuario prefirió
    /// probar un menú entero (22/10/2026; el flotante está en la rama
    /// `backup/menu-flotante-2026-10-22`). El punto naranja avisa de frases para repasar hoy.
    private var moreMenu: some View {
        Button {
            setMenuOpen(true)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(palette.muted)
                .overlay(alignment: .topTrailing) {
                    if studyStore.dueCount > 0 {
                        Circle()
                            .fill(.orange)
                            .frame(width: 7, height: 7)
                            .offset(x: 2, y: -1)
                    }
                }
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Menú")
    }

    // MARK: - Menú lateral

    /// Ancho del panel: casi toda la pantalla, sin pasar de 340 pt.
    private static func menuWidth(for screenWidth: CGFloat) -> CGFloat {
        min(340, screenWidth * 0.84)
    }

    /// Fondo oscurecido + panel que entra desde la derecha, y una franja invisible en el borde
    /// derecho para abrirlo deslizando el dedo. El panel sigue al dedo (`menuDrag`) y al soltar
    /// se abre o se cierra según lo lejos o rápido que se haya arrastrado.
    private var sideMenuLayer: some View {
        GeometryReader { geometry in
            let width = Self.menuWidth(for: geometry.size.width)
            let hidden = width + 24
            // Abierto: 0 (más lo que se arrastre hacia la derecha). Cerrado: fuera de pantalla
            // (menos lo que se arrastre desde el borde hacia la izquierda).
            let offset = isMenuOpen ? max(0, menuDrag) : max(0, hidden + menuDrag)
            let progress = 1 - offset / hidden

            ZStack(alignment: .trailing) {
                Color.black
                    .opacity(0.45 * progress)
                    .ignoresSafeArea()
                    .allowsHitTesting(isMenuOpen)
                    .onTapGesture { setMenuOpen(false) }

                sideMenuPanel
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    .background(palette.background.ignoresSafeArea())
                    .shadow(color: .black.opacity(0.25 * progress), radius: 24, x: -6)
                    .offset(x: offset)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                guard isMenuOpen else { return }
                                menuDrag = max(0, value.translation.width)
                            }
                            .onEnded { value in
                                guard isMenuOpen else { return }
                                let shouldClose = value.translation.width > width * 0.3
                                    || value.predictedEndTranslation.width > width * 0.6
                                setMenuOpen(!shouldClose)
                            }
                    )
                    .accessibilityAddTraits(.isModal)
                    .accessibilityHidden(!isMenuOpen)

                // Franja de 22 pt en el borde derecho para abrir deslizando hacia la izquierda.
                if !isMenuOpen {
                    Color.clear
                        .frame(width: 22)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 8)
                                .onChanged { value in
                                    menuDrag = min(0, value.translation.width)
                                }
                                .onEnded { value in
                                    let shouldOpen = -value.translation.width > width * 0.3
                                        || -value.predictedEndTranslation.width > width * 0.6
                                    setMenuOpen(shouldOpen)
                                }
                        )
                }
            }
        }
    }

    private func setMenuOpen(_ open: Bool) {
        withAnimation(.spring(response: 0.35, dampingFraction: 1.0)) {
            isMenuOpen = open
            menuDrag = 0
        }
    }

    /// Cierra el menú y abre la pantalla elegida (la hoja aparece mientras el panel se va).
    private func openFromMenu(_ action: () -> Void) {
        setMenuOpen(false)
        action()
    }

    private var sideMenuPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Menú")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(palette.ink)
                Spacer()
                Button {
                    setMenuOpen(false)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.muted)
                        .frame(width: 34, height: 34)
                        .background(palette.chip, in: Circle())
                }
                .accessibilityLabel("Cerrar menú")
            }
            .padding(.horizontal, 22)
            .padding(.top, 20)
            .padding(.bottom, 24)

            VStack(spacing: 10) {
                // El idioma en que se basa la app: a él se traduce lo que dicen, en él explica el
                // Repaso y responde la IA. Antes solo estaba como "Tú hablas" dentro de Idiomas
                // y parecía algo de la conversación (01/11/2026).
                menuRow(
                    icon: "person.crop.circle.badge.checkmark",
                    title: String(localized: "Idioma principal"),
                    subtitle: String(localized: "\(myLanguage.displayName): te traduce, explica y enseña en él")
                ) {
                    openFromMenu {
                        if viewModel.isInSession {
                            viewModel.reportLanguageChangeNeedsStop()
                        } else {
                            showMainLanguagePicker = true
                        }
                    }
                }
                menuRow(
                    icon: "clock.arrow.circlepath",
                    title: String(localized: "Conversaciones guardadas"),
                    subtitle: conversationsSubtitle
                ) {
                    openFromMenu { showSavedConversations = true }
                }
                menuRow(
                    icon: "graduationcap",
                    title: String(localized: "Repaso"),
                    subtitle: studySubtitle,
                    badge: studyStore.dueCount == 0 ? nil : "\(studyStore.dueCount)"
                ) {
                    openFromMenu { openStudy() }
                }
                menuRow(
                    icon: "camera.viewfinder",
                    title: String(localized: "Traducir con la cámara"),
                    subtitle: String(localized: "Carteles, menús, etiquetas: la traducción encima del texto")
                ) {
                    openFromMenu { openCamera() }
                }
                menuRow(
                    icon: "iphone.radiowaves.left.and.right",
                    title: String(localized: "Dos iPhones"),
                    subtitle: String(localized: "Conversación con otro iPhone cercano")
                ) {
                    openFromMenu { openTwoPhone() }
                }
                if EngineConfiguration.isAutoDetectAvailable {
                    // Interruptor: no cierra el menú, solo cambia el texto.
                    menuRow(
                        icon: "globe",
                        title: String(localized: "Detectar idioma"),
                        subtitle: autoDetectLanguage
                            ? String(localized: "Activado: habla en \(myLanguage.name) sin pulsar nada")
                            : String(localized: "Desactivado: para responder, mantén Responder"),
                        badge: autoDetectLanguage ? "ON" : nil
                    ) {
                        autoDetectLanguage.toggle()
                        if viewModel.isInSession {
                            viewModel.reportSettingAppliesNextSession()
                        }
                    }
                }
                // Interruptor, como "Detectar idioma", pero se aplica al momento.
                menuRow(
                    icon: "captions.bubble",
                    title: String(localized: "Solo subtítulos"),
                    subtitle: subtitlesOnly
                        ? String(localized: "Activado: solo texto, sin voz (Responder sí suena)")
                        : String(localized: "Desactivado: la traducción se oye"),
                    badge: subtitlesOnly ? "ON" : nil
                ) {
                    subtitlesOnly.toggle()
                }
                menuRow(
                    icon: "character.book.closed",
                    title: String(localized: "Glosario"),
                    subtitle: glossaryStore.terms.isEmpty
                        ? String(localized: "Nombres y palabras difíciles")
                        : String(localized: "\(glossaryStore.terms.count) palabras")
                ) {
                    openFromMenu { showGlossary = true }
                }
            }
            .padding(.horizontal, 14)

            Spacer()

            Text("Traductor · \(foreignLanguage.name) ⇄ \(myLanguage.name) en el iPhone, sin conexión")
                .font(.system(size: 12))
                .foregroundStyle(palette.muted)
                .padding(.horizontal, 22)
                .padding(.bottom, 16)
        }
    }

    private func menuRow(
        icon: String,
        title: String,
        subtitle: String,
        badge: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .frame(width: 42, height: 42)
                    .background(palette.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.muted)
                }
                Spacer(minLength: 8)
                if let badge {
                    Text(badge)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.orange, in: Capsule())
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.muted)
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityElement(children: .combine)
    }

    private var conversationsSubtitle: String {
        switch conversationStore.conversations.count {
        case 0: String(localized: "Todavía no hay ninguna")
        case 1: String(localized: "1 conversación")
        case let count: String(localized: "\(count) conversaciones")
        }
    }

    private var studySubtitle: String {
        let due = studyStore.dueCount
        if studyStore.cards.isEmpty { return String(localized: "Aprende idiomas con tus frases") }
        return due == 0 ? String(localized: "\(studyStore.cards.count) frases · nada para hoy") : String(localized: "\(due) para repasar hoy")
    }

    /// El modo de dos iPhones usa su propio micrófono y audio: si hay una conversación normal en
    /// marcha (o en pausa), se termina y se guarda antes.
    private func openTwoPhone() {
        if viewModel.isInSession {
            viewModel.toggle()
        }
        showTwoPhone = true
    }

    /// El repaso usa el micrófono para escuchar cómo dices cada frase: si hay una sesión de
    /// traducción en marcha se detiene antes (y se guarda, como al pulsar Detener).
    /// La cámara no usa el micrófono, pero la conversación se para (como al abrir el Repaso):
    /// mientras se apunta al cartel no tiene sentido seguir traduciendo voz.
    private func openCamera() {
        if viewModel.state == .listening {
            viewModel.toggle()
        }
        showCamera = true
    }

    private func openStudy() {
        if viewModel.state == .listening {
            viewModel.toggle()
        }
        showStudy = true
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

    /// "EN → ES": tocándolo se elige el idioma de la otra persona.
    private var languageChip: some View {
        Button(action: openLanguagePicker) {
            HStack(spacing: 8) {
                Text(foreignLanguage.shortName).font(.system(size: 13, weight: .semibold)).tracking(0.4)
                Text("→").opacity(0.6)
                Text(myLanguage.shortName).font(.system(size: 13, weight: .semibold)).tracking(0.4)
            }
            .foregroundStyle(palette.muted)
        }
        .accessibilityLabel("Idiomas: la otra persona \(foreignLanguage.displayName), tú \(myLanguage.displayName)")
        .accessibilityHint("Toca para cambiarlo")
    }

    private func openLanguagePicker() {
        if viewModel.isInSession {
            viewModel.reportLanguageChangeNeedsStop()
        } else {
            showLanguagePicker = true
        }
    }

    private var statusText: String {
        switch viewModel.state {
        case .idle: String(localized: "Detenido")
        case .listening: viewModel.isTranslating ? String(localized: "Traduciendo…") : String(localized: "Escuchando…")
        case .paused: String(localized: "En pausa")
        case .error: String(localized: "Necesita atención")
        }
    }

    private var statusColor: Color {
        switch viewModel.state {
        case .idle: palette.muted
        case .listening: viewModel.isTranslating ? .orange : Palette.accent
        case .paused: .yellow
        case .error: .red
        }
    }

    // MARK: - Botón de micrófono

    private var micArea: some View {
        VStack(spacing: 14) {
            // Pausa a la izquierda del botón principal, más pequeña; a la derecha un hueco del
            // mismo ancho para que el botón principal siga centrado.
            HStack(spacing: 28) {
                pauseButton
                    .opacity(viewModel.isInSession ? 1 : 0)
                    .disabled(!viewModel.isInSession)
                ZStack {
                    // Solo mientras se oye a alguien (puerta de voz): en silencio no se anima, lo
                    // que ahorra GPU y además indica "te estoy oyendo".
                    if viewModel.state == .listening && viewModel.isVoiceDetected && !reduceMotion {
                        PulsingRings(color: Palette.accent, diameter: 88, duration: 2, maxScale: 1.9)
                            .transition(.opacity)
                    }
                    micButton
                }
                .frame(width: 88, height: 88)
                Color.clear.frame(width: 54, height: 54)
            }
            .animation(.spring(response: 0.3, dampingFraction: 1.0), value: viewModel.isInSession)

            Text(micLabel)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(micLabelColor)
                .contentTransition(.opacity)
                .animation(.spring(response: 0.3, dampingFraction: 1.0), value: micLabel)

            // Con "Detectar idioma" se responde hablando sin más: el botón sobra.
            if !isAutoDetectOn {
                replyButton
            }

            latencyDisclosure
        }
        .padding(.top, 16)
        .padding(.bottom, 24)
    }

    /// "Responder hablando": mantener pulsado, hablar en español, soltar → suena en inglés por
    /// el altavoz. Gesto de arrastre con distancia mínima 0 para detectar "pulsar" y "soltar"
    /// por separado (un `Button` solo avisa al soltar).
    private var replyButton: some View {
        let isSpeaking = viewModel.replyPhase == .speaking
        return HStack(spacing: 8) {
            Image(systemName: isSpeaking ? "waveform" : "mic.fill")
            Text(replyButtonLabel)
                .contentTransition(.opacity)
        }
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(isSpeaking ? Color(hex: 0x06210f) : palette.ink)
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(isSpeaking ? Palette.accent : palette.chip, in: Capsule())
        .scaleEffect(isSpeaking ? 1.05 : 1)
        .opacity(viewModel.replyPhase == .translating ? 0.5 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 1.0), value: viewModel.replyPhase)
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isHoldingReply else { return }
                    isHoldingReply = true
                    viewModel.beginReply()
                }
                .onEnded { _ in
                    isHoldingReply = false
                    viewModel.endReply()
                }
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: isHoldingReply)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Responder en \(foreignLanguage.name)")
        .accessibilityHint("Mantén pulsado, habla en \(myLanguage.name) y suelta: sonará en \(foreignLanguage.name) por el altavoz.")
    }

    /// En conversación manda cómo empezó (el ajuste solo se aplica al pulsar Iniciar); sin
    /// conversación, el ajuste del menú.
    private var isAutoDetectOn: Bool {
        viewModel.isInSession
            ? viewModel.isAutoDetectSession
            : autoDetectLanguage && EngineConfiguration.isAutoDetectAvailable
    }

    private var replyButtonLabel: String {
        switch viewModel.replyPhase {
        case .idle: String(localized: "Mantén para responder")
        case .speaking: String(localized: "Suelta para traducir")
        case .translating: String(localized: "Traduciendo tu respuesta…")
        }
    }

    /// Pausar sin terminar la conversación (petición del usuario, 22/10/2026): deja de escuchar
    /// y libera el micrófono, la conversación sigue en pantalla y se reanuda con el mismo botón.
    /// Detener (el botón grande) la termina y la guarda, también desde la pausa.
    private var pauseButton: some View {
        let isPaused = viewModel.state == .paused
        return Button {
            viewModel.togglePause()
        } label: {
            Image(systemName: isPaused ? "play.fill" : "pause.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(isPaused ? Color(hex: 0x06210f) : palette.ink)
                .frame(width: 54, height: 54)
                .background(isPaused ? Palette.accent : palette.chip, in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableButtonStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: isPaused)
        .accessibilityLabel(isPaused ? String(localized: "Reanudar") : String(localized: "Pausar"))
        .accessibilityHint(isPaused ? String(localized: "Sigue escuchando la misma conversación") : String(localized: "Deja de escuchar sin terminar la conversación"))
    }

    private var micButton: some View {
        Button(action: viewModel.toggle) {
            ZStack {
                Circle()
                    .fill(micButtonBackground)
                    .frame(width: 88, height: 88)
                    .shadow(color: micGlowColor, radius: micGlowRadius, y: micGlowY)
                if viewModel.isInSession {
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
        .accessibilityLabel(viewModel.isInSession ? String(localized: "Detener") : String(localized: "Iniciar traducción"))
        .accessibilityHint(
            viewModel.isInSession
                ? String(localized: "Detiene la escucha y la traducción")
                : String(localized: "Empieza a escuchar y traducir en voz alta")
        )
    }

    private var micLabel: String {
        viewModel.isInSession ? String(localized: "Detener") : String(localized: "Iniciar")
    }

    private var micLabelColor: Color {
        viewModel.isInSession ? Palette.accent : palette.ink
    }

    private var micButtonBackground: Color {
        viewModel.isInSession ? Palette.accent : palette.idleButton
    }

    private var micButtonInk: Color {
        viewModel.isInSession ? Color(hex: 0x06210f) : palette.idleButtonInk
    }

    private var micGlowColor: Color {
        viewModel.isInSession ? Palette.accent.opacity(0.45) : .black.opacity(0.25)
    }

    private var micGlowRadius: CGFloat { viewModel.isInSession ? 18 : 12 }
    private var micGlowY: CGFloat { viewModel.isInSession ? 6 : 5 }

    // MARK: - Latencia (info de depuración, oculta por defecto)

    private var latencyDisclosure: some View {
        DisclosureGroup(isExpanded: $showLatencyDetail) {
            VStack(alignment: .leading, spacing: 4) {
                latencyRow(String(localized: "Retraso (última frase)"), viewModel.latency.lastPerceivedDelay)
                latencyRow(String(localized: "Retraso medio"), viewModel.latency.averagePerceivedDelay)
                latencyRow(String(localized: "Peor retraso"), viewModel.latency.worstPerceivedDelay)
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
        guard let delay = viewModel.latency.lastPerceivedDelay else { return String(localized: "Detalles técnicos") }
        return String(localized: "Detalles técnicos · retraso \(Self.formatSeconds(delay))")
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

// MARK: - Chat

/// Toda la conversación de la sesión como un chat. Vista separada de `ContentView` por
/// rendimiento: lo que cambia varias veces por segundo mientras se habla (la frase en vivo) solo
/// redibuja esto.
private struct ChatView: View {
    let viewModel: SessionViewModel
    let studyStore: StudyStore
    let palette: Palette
    @Binding var editingExchange: ConversationExchange?
    @Binding var partialStudyExchange: ConversationExchange?

    /// Toda la conversación de la sesión, como un chat: cada frase en inglés (pequeña, en gris)
    /// con su traducción al español debajo (grande, protagonista), y la frase que se está
    /// diciendo ahora mismo al final, en vivo. Sustituye a las dos tarjetas EN/ES + historial de
    /// 5 frases (backup en la rama `backup/tarjetas-2026-10-21`).
    ///
    /// Pensado para el modo de dos iPhones del futuro (ver docs/ROADMAP.md): cada bloque es una
    /// frase de un hablante, así que bastará con alinearlos a un lado u otro según quién hable.
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if viewModel.exchanges.isEmpty && liveTranscript == nil {
                        emptyChat
                    }
                    ForEach(viewModel.exchanges) { exchange in
                        messageView(for: exchange)
                    }
                    if let liveTranscript {
                        liveMessageView(liveTranscript)
                    }
                    if viewModel.replyPhase != .idle {
                        liveReplyView
                    }
                    statusMessages
                    Color.clear.frame(height: 1).id(Self.chatBottomID)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            // Empieza abajo, como cualquier app de chat; luego se mantiene abajo con `scrollTo`.
            // Sin `.defaultScrollAnchor(.bottom, for: .sizeChanges)`: se probó (mejora de
            // rendimiento) y, al pausar y reanudar, el contenido encogía (desaparece la frase en
            // vivo) y la lista perezosa quedaba posicionada en un hueco sin filas dibujadas: el
            // chat "desaparecía" hasta hablar otra vez (bug 22/10/2026).
            .defaultScrollAnchor(.bottom)
            // Animación solo al llegar una frase nueva o cambiar la respuesta. Antes había una
            // animación por cada palabra reconocida (varias por segundo, acumulándose); mientras
            // se habla basta con seguir abajo sin animar.
            .onChange(of: viewModel.exchanges.count) { scrollToBottom(proxy, animated: true) }
            .onChange(of: viewModel.replyPhase) { scrollToBottom(proxy, animated: true) }
            .onChange(of: viewModel.transcript) { scrollToBottom(proxy, animated: false) }
            .onChange(of: viewModel.replyTranscript) { scrollToBottom(proxy, animated: false) }
            .onChange(of: viewModel.isTranslating) { scrollToBottom(proxy, animated: false) }
            // Al pausar/reanudar cambia lo que hay al final del chat: se recoloca abajo.
            .onChange(of: viewModel.state) { scrollToBottom(proxy, animated: false) }
        }
    }

    private static let chatBottomID = "chat-bottom"

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool) {
        if animated {
            withAnimation(.spring(response: 0.35, dampingFraction: 1.0)) {
                proxy.scrollTo(Self.chatBottomID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(Self.chatBottomID, anchor: .bottom)
        }
    }

    private var emptyChat: some View {
        Text("Pulsa el micrófono para empezar.\nLa conversación irá apareciendo aquí.")
            .font(.system(size: 19))
            .foregroundStyle(palette.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 40)
    }

    /// Lo que se dijo (pequeño, en gris) y su traducción debajo (grande). Las frases de la otra
    /// persona van a la izquierda; las del usuario ("Responder hablando"), a la derecha, como en
    /// cualquier chat.
    private func messageView(for exchange: ConversationExchange) -> some View {
        let isMine = exchange.speaker == .me
        let alignment: HorizontalAlignment = isMine ? .trailing : .leading
        let textAlignment: TextAlignment = isMine ? .trailing : .leading
        return VStack(alignment: alignment, spacing: 6) {
            // Palabras dudosas en naranja (paso 11): si la traducción suena rara, es por ellas.
            Text(exchange.highlightedOriginal)
                .font(.system(size: 15))
                .foregroundStyle(palette.muted)
            Text(exchange.translation)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(palette.ink)
            if !exchange.uncertainWords.isEmpty {
                UncertainTranslationNote()
            }
            if exchange.isEdited {
                EditedBadge()
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 1.0), value: exchange.uncertainWords)
        .multilineTextAlignment(textAlignment)
        .padding(isMine ? .leading : .trailing, 32)
        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
        .contentShape(Rectangle())
        // Mantener pulsado para copiar (sustituye al botón "Copiar" de la tarjeta).
        .contextMenu {
            // Corregir una frase que no se entendió bien (también con la conversación en marcha).
            Button {
                editingExchange = exchange
            } label: {
                Label("Editar frase", systemImage: "pencil")
            }
            StudySaveButton(studyStore: studyStore, exchange: exchange) {
                partialStudyExchange = exchange
            }
            Button {
                UIPasteboard.general.string = exchange.translation
            } label: {
                Label("Copiar traducción", systemImage: "doc.on.doc")
            }
            Button {
                UIPasteboard.general.string = exchange.original
            } label: {
                Label("Copiar original", systemImage: "doc.on.doc")
            }
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    /// Lo que se está diciendo ahora y todavía no tiene traducción. `nil` si no hay nada o si
    /// es la misma frase que la última ya traducida (el transcript se queda con la frase anterior
    /// hasta que el reconocedor oye la siguiente, y no hay que pintarla dos veces).
    private var liveTranscript: String? {
        let text = viewModel.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, viewModel.state == .listening, viewModel.replyPhase == .idle else { return nil }
        // Se compara con la última frase de la OTRA persona: la última del chat puede ser una
        // respuesta del usuario.
        let lastFromOther = viewModel.exchanges.last { $0.speaker == .other }?.original
        if lastFromOther == text, !viewModel.isTranslating {
            return nil
        }
        return text
    }

    /// A la izquierda (la otra persona) o, con "Detectar idioma" y hablando en español, a la
    /// derecha (el usuario), igual que quedará su frase traducida.
    private func liveMessageView(_ text: String) -> some View {
        let isMine = viewModel.liveDirection == .mineToOther
        return VStack(alignment: isMine ? .trailing : .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(text)
                    .font(.system(size: 17))
                    .foregroundStyle(palette.inInk)
                    .multilineTextAlignment(isMine ? .trailing : .leading)
                // Solo escuchando: tras Detener a media frase se quedaba parpadeando (y
                // redibujando) sin fin.
                if !viewModel.isTranslating && viewModel.state == .listening {
                    BlinkingCaret(color: Palette.accent)
                }
            }
            if viewModel.isTranslating {
                TypingDots(color: Palette.accent)
            }
        }
        .padding(isMine ? .leading : .trailing, 32)
        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
    }

    /// Lo que el usuario va diciendo mientras mantiene "Responder" (a la derecha, como sus
    /// frases), y los puntos mientras se traduce al soltar.
    private var liveReplyView: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if !viewModel.replyTranscript.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(viewModel.replyTranscript)
                        .font(.system(size: 17))
                        .foregroundStyle(palette.inInk)
                        .multilineTextAlignment(.trailing)
                    if viewModel.replyPhase == .speaking {
                        BlinkingCaret(color: Palette.accent)
                    }
                }
            } else if viewModel.replyPhase == .speaking {
                Text("Habla en \(ConversationLanguage.mine.name)…")
                    .font(.system(size: 17))
                    .foregroundStyle(palette.muted)
            }
            if viewModel.replyPhase == .translating {
                TypingDots(color: Palette.accent)
            }
        }
        .padding(.leading, 32)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// Errores al final del chat: el bloqueante (`state == .error`, p. ej. permiso denegado) y
    /// el no bloqueante (`lastError`, p. ej. una frase que no se pudo traducir), que antes no se
    /// mostraba en ningún sitio.
    @ViewBuilder
    private var statusMessages: some View {
        if case .error(let message) = viewModel.state {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.red)
        } else if let error = viewModel.lastError {
            Label(error, systemImage: "exclamationmark.circle")
                .font(.system(size: 14))
                .foregroundStyle(.orange)
        }
    }

}

/// Dos círculos rellenos que crecen desde el tamaño del botón hasta `maxScale` mientras se
/// desvanecen, desfasados entre sí — igual que el mockup (`@keyframes vt-ring`). Marco fijo
/// (`diameter`) y solo `scaleEffect`/`opacity` cambian: cambiar el `.frame()` hace que el
/// contenedor se reajuste sin parar y la pantalla alrededor "rebote" — ver PROJECT_STATUS.md §3.
///
/// Animación repetida (`repeatForever`) en vez de `TimelineView(.animation)`: esta recalculaba la
/// vista en cada fotograma (hasta 120 por segundo en un iPhone con ProMotion) durante TODA la
/// conversación, con el coste de batería y de hilo principal que eso supone. Así SwiftUI solo
/// interpola la escala y la opacidad (mejora de rendimiento, 22/10/2026).
private struct PulsingRings: View {
    let color: Color
    let diameter: CGFloat
    let duration: Double
    let maxScale: CGFloat
    @State private var isExpanded = false

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { index in
                Circle()
                    .fill(color)
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(isExpanded ? maxScale : 1)
                    .opacity(isExpanded ? 0 : 0.55)
                    .animation(
                        .linear(duration: duration)
                            .repeatForever(autoreverses: false)
                            // El segundo anillo empieza a mitad de ciclo, como antes.
                            .delay(duration / 2 * Double(index)),
                        value: isExpanded
                    )
            }
        }
        .onAppear { isExpanded = true }
    }
}

/// Cursor parpadeante tras la transcripción en vivo (`@keyframes vt-blink` del mockup). Solo
/// cambia dos veces por segundo, así que se redibuja dos veces por segundo
/// (`TimelineView(.periodic)`), no en cada fotograma.
private struct BlinkingCaret: View {
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            Rectangle()
                .fill(color)
                .frame(width: 2, height: 18)
                .opacity(Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0 ? 1 : 0)
        }
    }
}

/// Los tres puntos "escribiendo" mientras se espera la traducción de la frase ya capturada
/// (`@keyframes vt-type` del mockup): suben y se iluminan en cascada, con marco fijo por punto.
/// Animación repetida en vez de `TimelineView(.animation)` (ver `PulsingRings`).
private struct TypingDots: View {
    let color: Color
    @State private var isUp = false

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .opacity(isUp ? 1 : 0.25)
                    .offset(y: isUp ? -3 : 0)
                    .animation(
                        .easeInOut(duration: 0.45)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.15),
                        value: isUp
                    )
            }
        }
        .onAppear { isUp = true }
    }
}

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
/// conseguir una (ver docs/ENGINES.md y docs/DECISIONS.md). Drena el `TranslationBridge` de su
/// sentido mientras esta vista exista, que es siempre que la app está en pantalla.
private struct TranslationSessionHost: View {
    let direction: TranslationDirection
    @Environment(\.scenePhase) private var scenePhase
    /// Solo con el par descargado: sin él, `.translationTask` hacía salir el aviso de descarga del
    /// sistema al abrir la app, una vez por sentido, y como esta vista es invisible se cerraba
    /// solo (24/10/2026, chino sin descargar). La descarga se hace en `LanguageSetupView`; si se
    /// descarga allí, esa pantalla avisa (`ConversationLanguage.translationDownloaded`); si se descarga
    /// en Ajustes, se comprueba al volver a la app. Antes se comprobaba cada 3 s mientras faltaba,
    /// y eso gastaba batería sin parar (26/10/2026).
    @State private var configuration: TranslationSession.Configuration?

    /// En iOS 26 no se monta: el puente traduce con su propia sesión (`TranslationSession(installedSource:)`),
    /// que nunca saca avisos. Con esta vista, su traducción de prueba al arrancar hacía salir el
    /// aviso "Descarga necesaria" (Español (España), Inglés (EE. UU.)) y, al ser invisible, se
    /// abría y cerraba solo tres veces, aunque los idiomas estuvieran descargados (26/10/2026). La
    /// sesión propia ya traducía todo (consola: "Traducción sin pantalla") y rápido.
    var body: some View {
        if #available(iOS 26.0, *) {
            Color.clear.frame(width: 0, height: 0)
        } else {
            hiddenSession
        }
    }

    private var hiddenSession: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .task {
                await checkInstalled()
            }
            .onReceive(NotificationCenter.default.publisher(for: ConversationLanguage.translationDownloaded)) { _ in
                guard configuration == nil else { return }
                Task { await checkInstalled() }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active, configuration == nil else { return }
                Task { await checkInstalled() }
            }
            .translationTask(configuration) { session in
                // NUNCA se pide preparar los idiomas aquí: `prepareTranslation()` (y también una
                // traducción si falta algo) abre el aviso del sistema, y salía al abrir la app
                // (22/10/2026 y 24/10/2026). Aquí solo se llega con todo descargado.
                _ = try? await session.translate(direction.translationWarmUpText)
                for await request in TranslationBridge.bridge(for: direction).attach() {
                    // Diagnóstico en la consola de Xcode (bug de "Traduciendo…" tras pausar).
                    print("[Traductor] Traduciendo (\(direction.rawValue)): \(request.text)")
                    do {
                        let response = try await session.translate(request.text)
                        request.reply.resume(with: .success(response.targetText))
                        print("[Traductor] Traducido: \(response.targetText)")
                    } catch {
                        request.reply.resume(with: .failure(error))
                        print("[Traductor] Error de traducción: \(error)")
                    }
                }
                // Otra vista (de otra pantalla) ha tomado el relevo, o esta ha desaparecido.
                print("[Traductor] La sesión de traducción (\(direction.rawValue)) deja de traducir: la ha relevado otra")
            }
    }

    private func checkInstalled() async {
        let availability = await LanguageAvailability().status(
            from: direction.translationSource,
            to: direction.translationTarget
        )
        // Diagnóstico (26/10/2026): con el inglés, que funciona sin conexión, esta vista no se
        // enganchaba y todo iba por la sesión propia del puente ("Traducción sin pantalla").
        print("[Traductor] Idiomas \(direction.rawValue) (\(direction.translationSource.minimalIdentifier) → \(direction.translationTarget.minimalIdentifier)): \(availability)")
        guard availability == .installed else { return }
        print("[Traductor] Idiomas \(direction.rawValue): descargados, traductor listo")
        configuration = TranslationSession.Configuration(
            source: direction.translationSource,
            target: direction.translationTarget
        )
    }
}
