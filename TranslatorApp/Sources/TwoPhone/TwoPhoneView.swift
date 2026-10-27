import SwiftUI
import UIKit

/// Pantalla del modo de dos iPhones: elegir idioma y nombre → buscar y conectar con el otro
/// iPhone → conversación (chat compartido). Ver `TwoPhoneSession`.
struct TwoPhoneView: View {
    @State private var session: TwoPhoneSession
    @Environment(\.dismiss) private var dismiss
    @AppStorage("twoPhone.displayName") private var displayName = ""
    /// El idioma que no es español (el mismo ajuste que "EN → ES" en la pantalla principal).
    @AppStorage(ForeignLanguage.storageKey) private var foreignLanguageID = ""
    @State private var showLanguagePicker = false

    private var foreignLanguage: ForeignLanguage {
        foreignLanguageID.isEmpty ? .english : ForeignLanguage(identifier: foreignLanguageID)
    }

    init(conversationStore: ConversationStore) {
        _session = State(initialValue: TwoPhoneSession(conversationStore: conversationStore))
    }

    var body: some View {
        NavigationStack {
            Group {
                switch session.link.status {
                case .idle:
                    setupView
                case .searching, .connecting(_):
                    searchingView
                case .connected(let name):
                    conversationView(peerName: name)
                }
            }
            .navigationTitle("Dos iPhones")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isConnected ? "Terminar" : "Salir") {
                        session.end()
                        dismiss()
                    }
                }
            }
            .alert(
                "\(session.link.pendingInvitationFrom ?? "Otro iPhone") quiere conectarse",
                isPresented: invitationBinding
            ) {
                Button("Aceptar") { session.link.answerInvitation(accept: true) }
                Button("Rechazar", role: .cancel) { session.link.answerInvitation(accept: false) }
            } message: {
                Text("Para conversar traduciendo entre los dos iPhones.")
            }
            .confirmationDialog(
                "Ya hay una conversación en pantalla",
                isPresented: continueOrNewBinding,
                titleVisibility: .visible
            ) {
                Button("Continuar la conversación") { session.continueConversation() }
                Button("Empezar una nueva") { session.startNewConversation() }
            } message: {
                Text("Si empiezas una nueva, la anterior se guarda en Conversaciones guardadas.")
            }
            .sheet(isPresented: $showLanguagePicker) {
                LanguagePickerView(selectedID: $foreignLanguageID)
            }
        }
    }

    private var isConnected: Bool {
        if case .connected = session.link.status { return true }
        return false
    }

    private var continueOrNewBinding: Binding<Bool> {
        Binding(
            get: { session.isAskingContinueOrNew },
            set: { isPresented in
                // Cerrado sin elegir (tocando fuera): se sigue la conversación.
                if !isPresented, session.isAskingContinueOrNew {
                    session.continueConversation()
                }
            }
        )
    }

    private var invitationBinding: Binding<Bool> {
        Binding(
            get: { session.link.pendingInvitationFrom != nil },
            set: { isPresented in
                if !isPresented, session.link.pendingInvitationFrom != nil {
                    session.link.answerInvitation(accept: false)
                }
            }
        )
    }

    // MARK: - 1. Preparar

    private var setupView: some View {
        Form {
            Section {
                Picker("Yo hablo", selection: $session.myDirection) {
                    Text("Español").tag(TranslationDirection.spanishToForeign)
                    Text("Otro idioma").tag(TranslationDirection.foreignToSpanish)
                }
                .pickerStyle(.segmented)
                if session.myDirection == .foreignToSpanish {
                    Button {
                        showLanguagePicker = true
                    } label: {
                        HStack {
                            Text("Idioma")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(foreignLanguage.displayName)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            } header: {
                Text("Yo hablo")
            } footer: {
                Text(session.myDirection == .spanishToForeign
                     ? "El idioma de la otra persona se toma de su iPhone al conectar: allí elige «Otro idioma» y el suyo."
                     : "En el otro iPhone, la otra persona elige «Español».")
            }
            Section {
                TextField("Tu nombre (lo verá el otro iPhone)", text: $displayName)
                    .textInputAutocapitalization(.words)
            }
            Section {
                Button {
                    session.startSearching(displayName: displayName)
                } label: {
                    Label("Buscar el otro iPhone", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 17, weight: .semibold))
                }
            } footer: {
                Text("Los dos iPhones tienen que tener la app abierta en este modo y estar cerca (wifi y Bluetooth activados). No hace falta internet.")
            }
        }
    }

    // MARK: - 2. Buscar y conectar

    private var searchingView: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(searchingText)
                        .foregroundStyle(.secondary)
                }
                if session.link.lostConnection {
                    Label("Se perdió la conexión. Volviendo a buscar…", systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                }
            }
            Section("iPhones cercanos") {
                if session.link.nearby.isEmpty {
                    Text("Abre «Dos iPhones» en el otro iPhone y pulsa «Buscar».")
                        .foregroundStyle(.secondary)
                }
                ForEach(session.link.nearby) { peer in
                    Button {
                        session.link.invite(peer)
                    } label: {
                        HStack {
                            Image(systemName: "iphone")
                            VStack(alignment: .leading) {
                                Text(peer.name)
                                    .foregroundStyle(.primary)
                                if let languageName = peer.languageName {
                                    Text("Habla \(languageName)")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text("Conectar")
                                .font(.system(size: 15, weight: .semibold))
                        }
                    }
                }
            }
        }
    }

    private var searchingText: String {
        if case .connecting(let name) = session.link.status {
            return "Conectando con \(name)…"
        }
        return "Buscando iPhones cercanos…"
    }

    // MARK: - 3. Conversación

    private func conversationView(peerName: String) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text("Conectado con \(peerName)")
                    .font(.system(size: 15, weight: .semibold))
                if let direction = session.peerDirection {
                    Text("Tú: \(Self.languageName(session.myDirection)) · \(peerName): \(Self.languageName(direction))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if session.bothSpeakSameLanguage {
                    Label("Los dos habéis elegido lo mismo: uno tiene que hablar «Español» y el otro «Otro idioma». Salid y cambiadlo.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if session.peerLeft {
                    Label("\(peerName) ha terminado la conversación.", systemImage: "person.fill.xmark")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.vertical, 10)

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if session.exchanges.isEmpty && session.transcript.isEmpty {
                            Text("Hablad con normalidad: cada uno oirá al otro traducido en su iPhone.")
                                .foregroundStyle(.secondary)
                                .padding(.top, 30)
                        }
                        ForEach(session.exchanges) { exchange in
                            messageView(exchange)
                        }
                        if !session.transcript.isEmpty {
                            Text(session.transcript)
                                .font(.system(size: 17))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .multilineTextAlignment(.trailing)
                        }
                        if let error = session.lastError {
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(20)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: session.exchanges.count) {
                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: session.transcript) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }

            micBar
        }
    }

    /// Como en el chat normal: lo dicho en pequeño, la traducción en grande; lo mío a la
    /// derecha, lo del otro a la izquierda.
    private func messageView(_ exchange: ConversationExchange) -> some View {
        let isMine = exchange.speaker == .me
        return VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
            Text(exchange.original)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            Text(exchange.translation)
                .font(.system(size: 20, weight: .semibold))
        }
        .multilineTextAlignment(isMine ? .trailing : .leading)
        .padding(isMine ? .leading : .trailing, 32)
        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
    }

    private var micBar: some View {
        VStack(spacing: 12) {
            // Estando cerca, el micro de cada iPhone oye también a la otra persona: con
            // "Mantener para hablar" solo se escucha mientras se pulsa (por defecto).
            Picker("Modo de micro", selection: holdToTalkBinding) {
                Text("Mantener para hablar").tag(true)
                Text("Siempre escuchando").tag(false)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)

            if session.holdToTalk {
                holdButton
            } else {
                toggleButton
            }
            Text(micLabel)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 14)
    }

    private var holdToTalkBinding: Binding<Bool> {
        Binding(
            get: { session.holdToTalk },
            set: { session.setHoldToTalk($0) }
        )
    }

    private func micCircle(active: Bool, icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 28, weight: .medium))
            .foregroundStyle(active ? Color.white : Color.primary)
            .frame(width: 76, height: 76)
            .background(active ? Color.green : Color(.secondarySystemFill), in: Circle())
            .scaleEffect(active ? 1.06 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 1.0), value: active)
    }

    /// "Mantener para hablar": pulsar y soltar por separado (un `Button` solo avisa al soltar).
    private var holdButton: some View {
        micCircle(active: session.isHolding, icon: session.isHolding ? "waveform" : "mic.fill")
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in session.beginHold() }
                    .onEnded { _ in session.endHold() }
            )
            .sensoryFeedback(.impact(weight: .medium), trigger: session.isHolding)
            .accessibilityLabel("Mantén pulsado para hablar")
    }

    private var toggleButton: some View {
        Button {
            session.toggleMic()
        } label: {
            micCircle(active: session.isMicOn, icon: session.isMicOn ? "mic.fill" : "mic.slash.fill")
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: session.isMicOn)
        .accessibilityLabel(session.isMicOn ? "Silenciar micrófono" : "Activar micrófono")
    }

    private var micLabel: String {
        if session.isTranslating { return "Traduciendo…" }
        if session.holdToTalk {
            return session.isHolding ? "Te escucho… suelta al terminar" : "Mantén pulsado mientras hablas"
        }
        return session.isMicOn ? "Te escucho" : "Micro silenciado (sigues oyendo al otro)"
    }

    static func languageName(_ direction: TranslationDirection) -> String {
        direction == .spanishToForeign ? "español" : ForeignLanguage.current.name
    }
}
