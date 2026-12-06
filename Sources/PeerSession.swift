import Foundation
import MultipeerConnectivity

/// Messages exchanged between the two devices. Every message is JSON over a reliable MCSession channel.
struct NetMessage: Codable {
    enum Kind: String, Codable {
        case start, move, resign, drawOffer, drawAccept, drawDecline, rematchRequest, rematchAccept, rematchDecline, flag
    }

    var kind: Kind
    var move: Move?
    var ply: Int?
    var color: PieceColor?
    /// Time-control id ("180+2") in `start`.
    var timeControl: String?
    /// Mover's remaining seconds after a `move` (incl. increment), so both clocks agree.
    var clock: Double?

    init(kind: Kind, move: Move? = nil, ply: Int? = nil, color: PieceColor? = nil,
         timeControl: String? = nil, clock: Double? = nil) {
        self.kind = kind
        self.move = move
        self.ply = ply
        self.color = color
        self.timeControl = timeControl
        self.clock = clock
    }
}

/// Nearby discovery and connection over Bluetooth / peer-to-peer Wi-Fi (no router or internet needed).
/// All published state is mutated on the main queue.
final class PeerSession: NSObject, ObservableObject {
    static let serviceType = "nearbychess"

    enum Status: Equatable {
        case idle
        case hosting
        case browsing
        case connecting(String)
        case connected(String)
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var foundPeers: [MCPeerID] = []
    @Published var lastError: String?
    /// Recent connection events, shown in the lobby to diagnose failures on real devices.
    @Published private(set) var log: [String] = []

    let myPeerID: MCPeerID
    private let session: MCSession
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var hostColor: PieceColor = .white
    private var hostTimeControl: TimeControl = .unlimited
    private var isHost = false
    private var gameStarted = false

    var onGameStart: ((PieceColor, String, TimeControl) -> Void)?
    var onMessage: ((NetMessage) -> Void)?
    var onDisconnect: (() -> Void)?

    init(displayName: String) {
        myPeerID = Self.storedPeerID(displayName: displayName)
        // Moves are not sensitive; unencrypted sessions avoid DTLS negotiation failures between devices.
        session = MCSession(peer: myPeerID, securityIdentity: nil, encryptionPreference: .none)
        super.init()
        session.delegate = self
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
        if log.count > 12 { log.removeFirst(log.count - 12) }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    func startBrowsing() {
        stopAdvertising()
        isHost = false
        status = .browsing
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
        let advertiser = MCNearbyServiceAdvertiser(peer: myPeerID, discoveryInfo: nil, serviceType: Self.serviceType)
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        self.advertiser = advertiser
        status = .hosting
        record("방 열기 (\(color.koreanName))")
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
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 30)
        status = .connecting(peer.displayName)
        record("\(peer.displayName)에게 참가 요청")
    }

    func stop() {
        onGameStart = nil
        onMessage = nil
        onDisconnect = nil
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
}

extension PeerSession: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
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
                self.status = .connected(peerID.displayName)
                if self.isHost && !self.gameStarted {
                    self.gameStarted = true
                    self.send(NetMessage(kind: .start, color: self.hostColor.opposite,
                                         timeControl: self.hostTimeControl.id))
                    self.onGameStart?(self.hostColor, peerID.displayName, self.hostTimeControl)
                }
            case .notConnected:
                if self.gameStarted {
                    self.status = .idle
                    self.onDisconnect?()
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
                    if self.advertiser == nil { self.host(as: self.hostColor, timeControl: self.hostTimeControl) }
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
                let control = message.timeControl.flatMap(TimeControl.init(id:)) ?? .unlimited
                self.onGameStart?(color, peerID.displayName, control)
            } else {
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
        // One opponent per room: accept only while nobody is connected.
        let accept = session.connectedPeers.isEmpty
        DispatchQueue.main.async {
            self.record("\(peerID.displayName)의 참가 요청 \(accept ? "수락" : "거절(이미 대국 중)")")
        }
        invitationHandler(accept, session)
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        DispatchQueue.main.async {
            self.lastError = "방을 열지 못했습니다: \(error.localizedDescription)"
            self.status = .idle
        }
    }
}

extension PeerSession: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async {
            if !self.foundPeers.contains(peerID) {
                self.foundPeers.append(peerID)
                self.record("발견: \(peerID.displayName)")
            }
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
