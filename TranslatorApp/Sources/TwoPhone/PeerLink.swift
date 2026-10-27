import Foundation
import MultipeerConnectivity
import Observation

/// Mensaje entre los dos iPhones del modo conversación (JSON por la conexión).
nonisolated struct PeerMessage: Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// Al conectar: en qué idioma habla quien lo envía.
        case hello
        /// Una frase dicha por quien lo envía, ya traducida. Sin `translation`: quien la envía no
        /// tiene descargado el idioma y pide al otro que la traduzca (27/10/2026).
        case phrase
        /// Respuesta a una `phrase` sin traducir: la traducción hecha en este iPhone, para que
        /// aparezca también en el chat de quien la dijo.
        case translated
        /// Quien lo envía ha terminado la conversación.
        case bye
    }

    let kind: Kind
    /// Sentido de traducción de quien envía (`.spanishToForeign` = habla español).
    var speakerDirection: TranslationDirection?
    var original: String?
    var translation: String?
    /// En `hello`: el idioma que NO es español en esta conversación ("zh-CN"…). Si quien lo envía
    /// es quien no habla español, el otro iPhone lo adopta (27/10/2026). Las versiones de antes no
    /// lo mandan (y si lo reciben, lo ignoran).
    var language: String?
}

/// Conexión directa entre dos iPhones cercanos con MultipeerConnectivity (wifi/Bluetooth entre
/// ellos, sin internet ni servidor, gratis). Modo de dos iPhones — ver docs/MEJORAS.md.
///
/// Cada iPhone a la vez se anuncia y busca; cuando uno toca al otro en la lista, le invita, y el
/// otro acepta. Los métodos de los delegados llegan en hilos del sistema: solo se pasan valores
/// `Sendable` (nombres, datos) al main actor.
@MainActor
@Observable
final class PeerLink: NSObject {
    enum Status: Equatable {
        case idle
        /// Anunciándose y buscando.
        case searching
        case connecting(String)
        case connected(String)
    }

    /// Un iPhone cercano con la app en este modo.
    struct NearbyPeer: Identifiable, Hashable {
        let name: String
        /// En qué idioma dice que habla (lo anuncia antes de conectar).
        let direction: TranslationDirection?
        /// Si no habla español, cuál habla (anunciado; las versiones de antes no lo dicen).
        let language: ForeignLanguage?
        var id: String { name }

        /// "español", "chino"…
        var languageName: String? {
            guard let direction else { return nil }
            if direction == .spanishToForeign { return "español" }
            return (language ?? ForeignLanguage.current).name
        }
    }

    /// Máximo 15 caracteres, minúsculas y guiones. Tiene que coincidir con `NSBonjourServices`
    /// en Info.plist (`_traductor-chat._tcp` y `_udp`).
    nonisolated static let serviceType = "traductor-chat"

    private(set) var status: Status = .idle
    private(set) var nearby: [NearbyPeer] = []
    /// Invitación recibida pendiente de aceptar o rechazar.
    private(set) var pendingInvitationFrom: String?
    /// Se conectó y luego se perdió la conexión (para avisar).
    private(set) var lostConnection = false
    /// La última conexión fue una reconexión automática tras un corte (la sesión sigue la misma
    /// conversación sin preguntar).
    private(set) var isReconnection = false
    /// Con quién se estaba conectado, para volver a conectar solos si se corta.
    private var lastPeerName: String?
    /// Lo que se intentó enviar sin conexión: se manda al reconectar (si no, la frase dicha
    /// durante el corte se perdía).
    private var outbox: [Data] = []

    /// Lo que llega del otro iPhone (en el main actor).
    var onMessage: ((PeerMessage) -> Void)?
    /// Al quedar conectado (para presentarse).
    var onConnected: (() -> Void)?

    private var myPeerID: MCPeerID?
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var peerIDs: [String: MCPeerID] = [:]
    private var invitationHandler: ((Bool, MCSession?) -> Void)?

    func start(displayName: String, direction: TranslationDirection, language: ForeignLanguage) {
        stop()
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let peerID = MCPeerID(displayName: name.isEmpty ? "iPhone" : String(name.prefix(40)))
        let session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        let advertiser = MCNearbyServiceAdvertiser(
            peer: peerID,
            discoveryInfo: ["lang": direction.rawValue, "foreign": language.identifier],
            serviceType: Self.serviceType
        )
        advertiser.delegate = self
        let browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        browser.delegate = self
        myPeerID = peerID
        self.session = session
        self.advertiser = advertiser
        self.browser = browser
        nearby = []
        peerIDs = [:]
        lostConnection = false
        isReconnection = false
        lastPeerName = nil
        outbox = []
        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()
        status = .searching
        print("[Traductor] Dos iPhones: buscando como \(peerID.displayName)")
    }

    func invite(_ peer: NearbyPeer) {
        guard let peerID = peerIDs[peer.name], let session, let browser else { return }
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 30)
        status = .connecting(peer.name)
    }

    func answerInvitation(accept: Bool) {
        if let name = pendingInvitationFrom, accept {
            status = .connecting(name)
        }
        invitationHandler?(accept, accept ? session : nil)
        invitationHandler = nil
        pendingInvitationFrom = nil
    }

    func send(_ message: PeerMessage) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        guard let session, !session.connectedPeers.isEmpty else {
            // Cortado: se manda al reconectar (las frases; el resto no hace falta).
            if message.kind == .phrase || message.kind == .translated, lastPeerName != nil {
                outbox.append(data)
                print("[Traductor] Dos iPhones: sin conexión, la frase se enviará al reconectar")
            }
            return
        }
        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
        } catch {
            print("[Traductor] Dos iPhones: no se pudo enviar: \(error)")
            if message.kind == .phrase || message.kind == .translated { outbox.append(data) }
        }
    }

    private func flushOutbox() {
        guard let session, !session.connectedPeers.isEmpty, !outbox.isEmpty else { return }
        let pending = outbox
        outbox = []
        for data in pending {
            try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
        }
        print("[Traductor] Dos iPhones: enviadas \(pending.count) frases pendientes")
    }

    /// Tras un corte, solo invita uno de los dos (el de nombre menor), para que no se inviten a
    /// la vez y se crucen dos conexiones.
    private func shouldReinvite(_ name: String) -> Bool {
        guard lostConnection, name == lastPeerName, let myName = myPeerID?.displayName else { return false }
        return myName.localizedStandardCompare(name) != .orderedDescending
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session?.disconnect()
        advertiser = nil
        browser = nil
        session = nil
        myPeerID = nil
        invitationHandler = nil
        pendingInvitationFrom = nil
        nearby = []
        lastPeerName = nil
        lostConnection = false
        outbox = []
        status = .idle
    }

    // MARK: - Eventos (ya en el main actor)

    private func peerFound(_ peerID: MCPeerID, direction: TranslationDirection?, language: ForeignLanguage?) {
        peerIDs[peerID.displayName] = peerID
        nearby.removeAll { $0.name == peerID.displayName }
        nearby.append(NearbyPeer(name: peerID.displayName, direction: direction, language: language))
        if shouldReinvite(peerID.displayName), let session, let browser {
            print("[Traductor] Dos iPhones: reconectando solo con \(peerID.displayName)")
            browser.invitePeer(peerID, to: session, withContext: nil, timeout: 30)
            status = .connecting(peerID.displayName)
        }
    }

    private func peerLost(_ name: String) {
        nearby.removeAll { $0.name == name }
    }

    private func stateChanged(peer name: String, state: MCSessionState) {
        // Avisos que llegan después de `stop()` (al salir del modo): se ignoran.
        guard session != nil else { return }
        print("[Traductor] Dos iPhones: \(name) → \(state.rawValue)")
        switch state {
        case .connected:
            isReconnection = lostConnection && name == lastPeerName
            status = .connected(name)
            lostConnection = false
            lastPeerName = name
            // Ya no hace falta que nos encuentren ni buscar.
            advertiser?.stopAdvertisingPeer()
            browser?.stopBrowsingForPeers()
            onConnected?()
            flushOutbox()
        case .notConnected:
            if case .connected = status {
                lostConnection = true
            }
            // Volver a buscar para poder reconectar.
            status = .searching
            advertiser?.startAdvertisingPeer()
            browser?.startBrowsingForPeers()
        case .connecting:
            status = .connecting(name)
        @unknown default:
            break
        }
    }

    private func received(_ message: PeerMessage) {
        onMessage?(message)
    }

    private func invitationReceived(from name: String, handler: @escaping (Bool, MCSession?) -> Void) {
        // Ya conectado con alguien: se rechaza.
        if case .connected = status {
            handler(false, nil)
            return
        }
        // Tras un corte, la invitación del mismo iPhone se acepta sola.
        if lostConnection, name == lastPeerName, let session {
            print("[Traductor] Dos iPhones: \(name) vuelve a conectar, se acepta solo")
            handler(true, session)
            status = .connecting(name)
            return
        }
        invitationHandler = handler
        pendingInvitationFrom = name
    }
}

// MARK: - Delegados (llegan en hilos del sistema)

extension PeerLink: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let name = peerID.displayName
        Task { @MainActor in self.stateChanged(peer: name, state: state) }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let message = try? JSONDecoder().decode(PeerMessage.self, from: data) else { return }
        Task { @MainActor in self.received(message) }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}

    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: (any Error)?) {}
}

extension PeerLink: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        let name = peerID.displayName
        // El manejador no es `Sendable`, pero solo se llama una vez, desde el main actor.
        nonisolated(unsafe) let handler = invitationHandler
        Task { @MainActor in self.invitationReceived(from: name, handler: handler) }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: any Error) {
        print("[Traductor] Dos iPhones: no se pudo anunciar: \(error)")
    }
}

extension PeerLink: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let direction = info?["lang"].flatMap(TranslationDirection.init(rawValue:))
        let language = info?["foreign"].map(ForeignLanguage.init(identifier:))
        // `MCPeerID` no es `Sendable`, pero es inmutable.
        nonisolated(unsafe) let peer = peerID
        Task { @MainActor in self.peerFound(peer, direction: direction, language: language) }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        let name = peerID.displayName
        Task { @MainActor in self.peerLost(name) }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: any Error) {
        print("[Traductor] Dos iPhones: no se pudo buscar: \(error)")
    }
}
