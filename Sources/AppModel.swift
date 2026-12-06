import Foundation

/// App-level navigation and the shared nearby session.
final class AppModel: ObservableObject {
    enum Screen { case menu, lobby, game }

    @Published var screen: Screen = .menu
    @Published private(set) var peer: PeerSession?
    @Published private(set) var game: GameViewModel?
    @Published var nickname: String {
        didSet { UserDefaults.standard.set(nickname, forKey: "nickname") }
    }

    private var autoTimer: Timer?
    private var autoMoves: [Move] = []

    init() {
        nickname = UserDefaults.standard.string(forKey: "nickname") ?? "플레이어 \(Int.random(in: 10...99))"
        startAutomationIfRequested()
    }

    var displayName: String {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "플레이어" : String(trimmed.prefix(20))
    }

    func openLobby() {
        peer?.stop()
        let session = PeerSession(displayName: displayName)
        session.onGameStart = { [weak self, weak session] color, opponent in
            guard let self, let session else { return }
            self.game = GameViewModel(myColor: color, opponentName: opponent, peer: session)
            self.screen = .game
        }
        peer = session
        screen = .lobby
    }

    func startLocalGame() {
        game = GameViewModel()
        screen = .game
    }

    func backToMenu() {
        peer?.stop()
        peer = nil
        game = nil
        screen = .menu
    }

    // MARK: Automation for simulator checks
    // Launch arguments: -autotest local|host|join  [-automoves e2e4,g1f3]  [-nickname NAME]

    private func startAutomationIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        func value(after flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        guard let role = value(after: "-autotest") else { return }
        if let name = value(after: "-nickname") { nickname = name }
        autoMoves = (value(after: "-automoves") ?? "").split(separator: ",").compactMap { Move(uci: String($0)) }

        DispatchQueue.main.async {
            switch role {
            case "local": self.startLocalGame()
            case "host":
                self.openLobby()
                self.peer?.host(as: .white)
            case "join":
                self.openLobby()
                self.peer?.startBrowsing()
            default: return
            }
            self.autoTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
                self?.automationTick(role: role)
            }
        }
    }

    private func automationTick(role: String) {
        if role == "join", screen == .lobby, let peer, peer.status == .browsing, let first = peer.foundPeers.first {
            peer.join(first)
        }
        if let game, game.canMove, let next = autoMoves.first {
            autoMoves.removeFirst()
            game.play(next)
        }
    }
}
