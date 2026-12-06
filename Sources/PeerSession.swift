import Foundation
import MultipeerConnectivity

/// Messages exchanged between the two devices. Every message is JSON over a reliable MCSession channel.
struct NetMessage: Codable {
    enum Kind: String, Codable {
        case start, move, resign, drawOffer, drawAccept, drawDecline
        case rematchRequest, rematchAccept, rematchDecline, flag
        /// The sender pressed "leave": a deliberate forfeit, so the receiver must not try to reconnect.
        case leave
        /// After a reconnection: the sender's move list and own clock, to line both games up again.
        case resume
    }

    static let protocolVersion = 2

    var kind: Kind
    var move: Move?
    var ply: Int?
    var color: PieceColor?
    /// Time-control id ("180+2") in `start`.
    var timeControl: String?
    /// Sender's own remaining seconds (after a `move`, incl. increment; or in `resume`).
    var clock: Double?
    /// Sender's device ID (in `start`).
    var deviceID: String?
    /// Full move list in UCI (in `resume`).
    var moves: [String]?
    var version: Int?

    init(kind: Kind, move: Move? = nil, ply: Int? = nil, color: PieceColor? = nil, timeControl: String? = nil,
         clock: Double? = nil, deviceID: String? = nil, moves: [String]? = nil) {
        self.kind = kind
        self.move = move
        self.ply = ply
        self.color = color
        self.timeControl = timeControl
        self.clock = clock
        self.deviceID = deviceID
        self.moves = moves
        version = Self.protocolVersion
    }
}

/// Sent as the invitation context when joining, so the host knows who is asking before accepting.
private struct JoinRequest: Codable {
    var deviceID: String
    var version: Int
}

/// Nearby discovery and connection over peer-to-peer Wi-Fi (no router or internet needed).
/// All published state is mutated on the main queue.
final class PeerSession: NSObject, ObservableObject {
    static let serviceType = "nearbychess"

    enum Status: Equatable {
        case idle
        case hosting
        case browsing
        case connecting(String)
        case connected(String)
        /// The game's connection dropped; trying to reach the same opponent again.
        case reconnecting(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var foundPeers: [MCPeerID] = []
    @Published var lastError: String?
    /// Recent connection events, shown in the lobby and after a disconnect.
    @Published private(set) var log: [String] = []

    let myPeerID: MCPeerID
    private var session: MCSession
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var hostColor: PieceColor = .white
    private var hostTimeControl: TimeControl = .unlimited
    private var isHost = false
    private var gameStarted = false
    /// Device IDs announced in discovery info / invitations, by peer.
    private var deviceIDs: [MCPeerID: String] = [:]
    private(set) var opponentDeviceID: String?
    private var opponentName = ""
    private var reconnectTimer: Timer?
    /// The opponent left on purpose; a later disconnect is final.
    private var opponentQuit = false

    var onGameStart: ((_ color: PieceColor, _ opponent: String, _ timeControl: TimeControl, _ opponentDeviceID: String?) -> Void)?
    var onMessage: ((NetMessage) -> Void)?
    var onDisconnect: (() -> Void)?
    var onReconnect: (() -> Void)?

    init(displayName: String) {
        myPeerID = Self.storedPeerID(displayName: displayName)
        session = Self.makeSession(myPeerID)
        super.init()
        session.delegate = self
    }

    deinit { reconnectTimer?.invalidate() }

    /// Moves are not sensitive; unencrypted sessions avoid DTLS negotiation failures between devices.
    private static func makeSession(_ peer: MCPeerID) -> MCSession {
        MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .none)
    }

    /// Reuse the same MCPeerID for the same name across launches, as Apple recommends.
    /// A fresh ID every time leaves stale peers in other devices' lists.
    private static func storedPeerID(displayName: String) -> MCPeerID {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "peerIDName") == displayName,
           let data = defaults.data(forKey: "peerID"),
           let stored = try? NSKeyedUnarchiver.unarchivedObject(ofClass: MCPeerID.self, from: data) {
            return stored
        }
        let peerID = MCPeerID(displayName: displayName)
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: peerID, requiringSecureCoding: true) {
            defaults.set(data, forKey: "peerID")
            defaults.set(displayName, forKey: "peerIDName")
        }
        return peerID
    }

    private func record(_ event: String) {
        let time = Self.timeFormatter.string(from: Date())
        log.append("\(time)  \(event)")
        if log.count > 14 { log.removeFirst(log.count - 14) }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    // MARK: Lobby

    func startBrowsing() {
        stopAdvertising()
        isHost = false
        status = .browsing
        startBrowserIfNeeded()
    }

    private func startBrowserIfNeeded() {
        guard browser == nil else { return }
        foundPeers = []
        let browser = MCNearbyServiceBrowser(peer: myPeerID, serviceType: Self.serviceType)
        browser.delegate = self
        browser.startBrowsingForPeers()
        self.browser = browser
        record("방 찾기 시작")
    }

    func host(as color: PieceColor, timeControl: TimeControl = .unlimited) {
        stopBrowsing()
        isHost = true
        hostColor = color
        hostTimeControl = timeControl
        lastError = nil
        startAdvertiserIfNeeded()
        status = .hosting
        record("방 열기 (\(color.koreanName), \(timeControl.label))")
    }

    private func startAdvertiserIfNeeded() {
        guard advertiser == nil else { return }
        let info = ["id": DeviceIdentity.id, "v": String(NetMessage.protocolVersion)]
        let advertiser = MCNearbyServiceAdvertiser(peer: myPeerID, discoveryInfo: info, serviceType: Self.serviceType)
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        self.advertiser = advertiser
    }

    func cancelHosting() {
        startBrowsing()
    }

    func join(_ peer: MCPeerID) {
        lastError = nil
        joinAttemptsLeft = 1
        invite(peer)
    }

    private var joinAttemptsLeft = 0
    private var joiningPeer: MCPeerID?

    private func invite(_ peer: MCPeerID) {
        guard let browser else { return }
        joiningPeer = peer
        let context = try? JSONEncoder().encode(JoinRequest(deviceID: DeviceIdentity.id, version: NetMessage.protocolVersion))
        browser.invitePeer(peer, to: session, withContext: context, timeout: 30)
        if case .reconnecting = status {} else { status = .connecting(peer.displayName) }
        record("\(peer.displayName)에게 참가 요청")
    }

    func stop() {
        onGameStart = nil
        onMessage = nil
        onDisconnect = nil
        onReconnect = nil
        reconnectTimer?.invalidate()
        reconnectTimer = nil
        stopAdvertising()
        stopBrowsing()
        session.disconnect()
        status = .idle
    }

    func send(_ message: NetMessage) {
        guard !session.connectedPeers.isEmpty, let data = try? JSONEncoder().encode(message) else { return }
        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
        } catch {
            DispatchQueue.main.async { self.lastError = "전송 실패: \(error.localizedDescription)" }
        }
    }

    private func stopAdvertising() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
    }

    private func stopBrowsing() {
        browser?.stopBrowsingForPeers()
        browser = nil
    }

    // MARK: Reconnection

    /// The host keeps advertising; the guest looks for the same device and invites it again every few seconds.
    private func beginReconnecting() {
        status = .reconnecting(opponentName)
        record("다시 연결하는 중…")
        session.disconnect()
        session = Self.makeSession(myPeerID)
        session.delegate = self
        if isHost {
            startAdvertiserIfNeeded()
        } else {
            startBrowserIfNeeded()
            reconnectTimer?.invalidate()
            reconnectTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                self?.retryReconnect()
            }
            retryReconnect()
        }
    }

    private func retryReconnect() {
        guard case .reconnecting = status, session.connectedPeers.isEmpty else { return }
        if let peer = foundPeers.first(where: { isOpponent($0) }) { invite(peer) }
    }

    private func isOpponent(_ peer: MCPeerID) -> Bool {
        if let id = deviceIDs[peer], let opponentDeviceID { return id == opponentDeviceID }
        return peer.displayName == opponentName
    }
}

extension PeerSession: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            // Ignore callbacks from a session we already replaced while reconnecting.
            guard session === self.session else { return }
            let stateName: String
            switch state {
            case .connected: stateName = "연결됨"
            case .connecting: stateName = "연결 중"
            case .notConnected: stateName = "연결 안 됨"
            @unknown default: stateName = "알 수 없음"
            }
            self.record("\(peerID.displayName): \(stateName)")
            switch state {
            case .connected:
                // Keep advertising/browsing for the whole game: without either, iOS can tear down the
                // peer-to-peer Wi-Fi link a few seconds later and the session drops.
                // Extra invitations are rejected while someone is connected.
                self.joiningPeer = nil
                if case .reconnecting = self.status {
                    self.reconnectTimer?.invalidate()
                    self.reconnectTimer = nil
                    self.status = .connected(peerID.displayName)
                    self.record("다시 연결됨")
                    self.onReconnect?()
                    return
                }
                self.status = .connected(peerID.displayName)
                if self.isHost && !self.gameStarted {
                    self.gameStarted = true
                    self.opponentName = peerID.displayName
                    self.opponentDeviceID = self.deviceIDs[peerID]
                    self.send(NetMessage(kind: .start, color: self.hostColor.opposite,
                                         timeControl: self.hostTimeControl.id, deviceID: DeviceIdentity.id))
                    self.onGameStart?(self.hostColor, peerID.displayName, self.hostTimeControl, self.opponentDeviceID)
                }
            case .notConnected:
                if case .reconnecting = self.status { return }
                if self.gameStarted && self.opponentQuit {
                    self.status = .idle
                    self.record("상대가 대국을 나감")
                    self.onDisconnect?()
                } else if self.gameStarted {
                    self.onDisconnect?()
                    self.beginReconnecting()
                } else if case .connecting = self.status {
                    if self.joinAttemptsLeft > 0, let peer = self.joiningPeer, self.foundPeers.contains(peer) {
                        self.joinAttemptsLeft -= 1
                        self.record("다시 시도합니다")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            if case .connecting = self.status { self.invite(peer) }
                        }
                    } else {
                        self.joiningPeer = nil
                        self.lastError = "연결하지 못했습니다. 다시 시도해 주세요."
                        self.status = .browsing
                    }
                } else if self.isHost {
                    // A guest dropped before the game started: keep the room open.
                    self.startAdvertiserIfNeeded()
                }
            case .connecting:
                break
            @unknown default:
                break
            }
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let message = try? JSONDecoder().decode(NetMessage.self, from: data) else { return }
        DispatchQueue.main.async {
            if message.kind == .start {
                guard !self.gameStarted, let color = message.color else { return }
                self.gameStarted = true
                self.opponentName = peerID.displayName
                self.opponentDeviceID = message.deviceID
                let control = message.timeControl.flatMap(TimeControl.init(id:)) ?? .unlimited
                self.onGameStart?(color, peerID.displayName, control, message.deviceID)
            } else {
                if message.kind == .leave { self.opponentQuit = true }
                self.onMessage?(message)
            }
        }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, with progress: Progress) {}

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String,
                 fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension PeerSession: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                    withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let request = context.flatMap { try? JSONDecoder().decode(JoinRequest.self, from: $0) }
        DispatchQueue.main.async {
            if let id = request?.deviceID { self.deviceIDs[peerID] = id }
            let accept: Bool
            if self.gameStarted {
                // Mid-game, only the same opponent may come back.
                if case .reconnecting = self.status {
                    accept = self.session.connectedPeers.isEmpty && self.isOpponent(peerID)
                } else {
                    accept = false
                }
            } else {
                accept = self.session.connectedPeers.isEmpty
            }
            self.record("\(peerID.displayName)의 참가 요청 \(accept ? "수락" : "거절")")
            invitationHandler(accept, accept ? self.session : nil)
        }
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        DispatchQueue.main.async {
            self.lastError = "방을 열지 못했습니다: \(error.localizedDescription)"
            if !self.gameStarted { self.status = .idle }
        }
    }
}

extension PeerSession: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async {
            if let id = info?["id"] { self.deviceIDs[peerID] = id }
            if !self.foundPeers.contains(peerID) {
                self.foundPeers.append(peerID)
                self.record("발견: \(peerID.displayName)")
            }
            if case .reconnecting = self.status, self.isOpponent(peerID) { self.retryReconnect() }
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async {
            self.foundPeers.removeAll { $0 == peerID }
            self.record("사라짐: \(peerID.displayName)")
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        DispatchQueue.main.async {
            self.lastError = "주변 기기를 찾지 못했습니다: \(error.localizedDescription)"
        }
    }
}
