import SwiftUI
import UIKit

/// Pantalla del modo de dos iPhones: elegir idioma y nombre → buscar y conectar con el otro
/// iPhone → conversación (chat compartido). Ver `TwoPhoneSession`.
struct TwoPhoneView: View {
    @State private var session: TwoPhoneSession
    @Environment(\.dismiss) private var dismiss
    @AppStorage("twoPhone.displayName") private var displayName = ""
    /// El idioma del dueño (el mismo ajuste que "Tú hablas" en la pantalla principal).
    @AppStorage(ConversationLanguage.mineStorageKey) private var myLanguageID = ""
    @State private var showLanguagePicker = false

    private var myLanguage: ConversationLanguage {
        myLanguageID.isEmpty ? .spanish : ConversationLanguage(identifier: myLanguageID)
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
                    Button(isConnected ? String(localized: "Terminar") : String(localized: "Salir")) {
                        session.end()
                        dismiss()
                    }
                }
            }
            .alert(
                String(localized: "\(session.link.pendingInvitationFrom ?? String(localized: "Otro iPhone")) quiere conectarse"),
                isPresented: invitationBinding
            ) {
                Button("Aceptar") { session.link.answerInvitation(accept: true) }
                Button("Rechazar", role: .cancel) { session.link.answerInvitation(accept: false) }
            } message: {
                Text("Para conversar traduciendo entre los dos iPhones.")
            }
            .confirmationDialog(
                String(localized: "Ya hay una conversación en pantalla"),
                isPresented: continueOrNewBinding,
                titleVisibility: .visible
            ) {
                Button("Continuar la conversación") { session.continueConversation() }
                Button("Empezar una nueva") { session.startNewConversation() }
            } message: {
                Text("Si empiezas una nueva, la anterior se guarda en Conversaciones guardadas.")
            }
            .sheet(isPresented: $showLanguagePicker) {
                NavigationStack {
                    LanguagePickerView(role: .mine)
                }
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
                Button {
                    showLanguagePicker = true
                } label: {
                    HStack {
                        Text("Hablo")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(myLanguage.displayName)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                }
            } header: {
                Text("Tu idioma")
            } footer: {
                Text("Cada uno habla el suyo, el que sea: al conectar, cada iPhone se entera del idioma del otro.")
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
            return String(localized: "Conectando con \(name)…")
        }
        return String(localized: "Buscando iPhones cercanos…")
    }

    // MARK: - 3. Conversación

    private func conversationView(peerName: String) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text("Conectado con \(peerName)")
                    .font(.system(size: 15, weight: .semibold))
                if let peerLanguage = session.peerLanguage {
                    Text("Tú: \(ConversationLanguage.mine.name) · \(peerName): \(peerLanguage.name)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if session.bothSpeakSameLanguage {
                    Label("Los dos habéis elegido el mismo idioma: no hay nada que traducir. Si no es así, salid y cambiad «Tu idioma».", systemImage: "exclamationmark.triangle")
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
        .accessibilityLabel(session.isMicOn ? String(localized: "Silenciar micrófono") : String(localized: "Activar micrófono"))
    }

    private var micLabel: String {
        if session.isTranslating { return String(localized: "Traduciendo…") }
        if session.holdToTalk {
            return session.isHolding ? String(localized: "Te escucho… suelta al terminar") : String(localized: "Mantén pulsado mientras hablas")
        }
        return session.isMicOn ? String(localized: "Te escucho") : String(localized: "Micro silenciado (sigues oyendo al otro)")
    }

    static func languageName(_ direction: TranslationDirection) -> String {
        direction.sourceLanguage.name
    }
}
