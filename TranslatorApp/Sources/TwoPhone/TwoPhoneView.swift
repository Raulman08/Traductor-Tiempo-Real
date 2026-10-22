import SwiftUI
import UIKit

/// Pantalla del modo de dos iPhones: elegir idioma y nombre → buscar y conectar con el otro
/// iPhone → conversación (chat compartido). Ver `TwoPhoneSession`.
struct TwoPhoneView: View {
    @State private var session: TwoPhoneSession
    @Environment(\.dismiss) private var dismiss
    @AppStorage("twoPhone.displayName") private var displayName = ""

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
        }
    }

    private var isConnected: Bool {
        if case .connected = session.link.status { return true }
        return false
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
                    Text("Español").tag(TranslationDirection.spanishToEnglish)
                    Text("English").tag(TranslationDirection.englishToSpanish)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Yo hablo")
            } footer: {
                Text("En el otro iPhone, la otra persona elige su idioma.")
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
                                if let direction = peer.direction {
                                    Text("Habla \(Self.languageName(direction))")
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
                    Label("Los dos habéis elegido el mismo idioma: salid y elegid uno cada uno.", systemImage: "exclamationmark.triangle")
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
        VStack(spacing: 8) {
            Button {
                session.toggleMic()
            } label: {
                Image(systemName: session.isMicOn ? "mic.fill" : "mic.slash.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(session.isMicOn ? Color.white : Color.primary)
                    .frame(width: 76, height: 76)
                    .background(session.isMicOn ? Color.green : Color(.secondarySystemFill), in: Circle())
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: session.isMicOn)
            .accessibilityLabel(session.isMicOn ? "Silenciar micrófono" : "Activar micrófono")
            Text(micLabel)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 16)
    }

    private var micLabel: String {
        if !session.isMicOn { return "Micro silenciado (sigues oyendo al otro)" }
        return session.isTranslating ? "Traduciendo…" : "Te escucho"
    }

    static func languageName(_ direction: TranslationDirection) -> String {
        direction == .spanishToEnglish ? "español" : "inglés"
    }
}
