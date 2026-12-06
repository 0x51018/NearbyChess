import Foundation

/// App-level navigation, the nickname, saved games and the shared nearby session.
final class AppModel: ObservableObject {
    enum Screen { case menu, lobby, computerSetup, localSetup, game, history, settings }

    @Published var screen: Screen = .menu
    @Published private(set) var peer: PeerSession?
    @Published private(set) var game: GameViewModel?
    /// Game opened for review (presented full screen).
    @Published var reviewing: GameRecord?
    @Published var nickname: String {
        didSet { UserDefaults.standard.set(nickname, forKey: Self.nicknameKey) }
    }

    let store = GameStore()
    let knownPlayers = KnownPlayers()

    private static let nicknameKey = "nickname"
    private var autoTimer: Timer?
    private var autoMoves: [Move] = []
    /// Simulator check: one extra drag after the scripted moves (e.g. revising before the clock is pressed).
    private var autoDrop: Move?

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.nicknameKey) {
            nickname = saved
        } else {
            // Save the generated default right away so it stays the same on every launch.
            let generated = "플레이어\(Int.random(in: 100...999))"
            nickname = generated
            UserDefaults.standard.set(generated, forKey: Self.nicknameKey)
        }
        startAutomationIfRequested()
    }

    var displayName: String {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "플레이어" : String(trimmed.prefix(20))
    }

    // MARK: Navigation

    func openLobby() {
        peer?.stop()
        let session = PeerSession(displayName: displayName)
        session.onGameStart = { [weak self, weak session] color, opponent, control, deviceID in
            guard let self, let session else { return }
            if let deviceID { self.knownPlayers.saw(deviceID, name: opponent) }
            self.begin(GameViewModel(myColor: color, opponentName: opponent, peer: session,
                                     timeControl: control, opponentDeviceID: deviceID))
        }
        peer = session
        screen = .lobby
    }

    func openLocalSetup() {
        screen = .localSetup
    }

    func startLocalGame(timeControl: TimeControl = .unlimited, orientation: LocalOrientation = .fixed,
                        manualClock: Bool = false) {
        begin(GameViewModel(timeControl: timeControl, orientation: orientation, manualClock: manualClock))
    }

    func openSettings() {
        screen = .settings
    }

    func openComputerSetup() {
        screen = .computerSetup
    }

    func startComputerGame(level: ComputerLevel, color: PieceColor, timeControl: TimeControl = .unlimited) {
        begin(GameViewModel(computer: level, humanColor: color, timeControl: timeControl))
    }

    private func begin(_ vm: GameViewModel) {
        vm.onFinished = { [weak self, weak vm] in
            guard let self, let vm else { return }
            self.save(vm)
        }
        game = vm
        screen = .game
    }

    func openHistory() {
        screen = .history
    }

    func backToMenu() {
        if let game {
            game.leave()  // nearby game still in progress: forfeit and tell the opponent
            save(game)
        }
        let leaving = peer
        peer = nil
        game = nil
        screen = .menu
        // Give the "leave" message a moment to go out before the session is torn down.
        if let leaving {
            leaving.onMessage = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { leaving.stop() }
        }
    }

    /// Saves the current game and opens it for review.
    func review(_ vm: GameViewModel) {
        save(vm)
        reviewing = store.record(vm.recordID)?.resolvingNames(knownPlayers)
    }

    /// Called when the app goes to the background, so a killed app keeps the game in the history.
    func saveCurrentGame() {
        if let game { save(game) }
    }

    private func save(_ vm: GameViewModel) {
        if let record = vm.makeRecord(myName: displayName) { store.upsert(record) }
    }

    // MARK: Automation for simulator checks
    // -autotest local|host|join|history|review|computer  [-automoves e2e4,g1f3]  [-nickname NAME]
    // computer: [-level 1...8] [-color white|black]

    private func startAutomationIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        func value(after flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if args.contains("-seedhistory") { seedHistoryForScreenshots() }
        guard let role = value(after: "-autotest") else { return }
        if let name = value(after: "-nickname") { nickname = name }
        autoMoves = (value(after: "-automoves") ?? "").split(separator: ",").compactMap { Move(uci: String($0)) }
        autoDrop = value(after: "-autodrop").flatMap(Move.init(uci:))

        DispatchQueue.main.async {
            switch role {
            case "local":
                self.startLocalGame(timeControl: value(after: "-time").flatMap(TimeControl.init(id:)) ?? .unlimited,
                                    orientation: value(after: "-orientation").flatMap(LocalOrientation.init(rawValue:)) ?? .fixed,
                                    manualClock: args.contains("-manualclock"))
            case "host":
                self.openLobby()
                self.peer?.host(as: .white)
            case "join":
                self.openLobby()
                self.peer?.startBrowsing()
            case "history": self.openHistory()
            case "setup": self.openComputerSetup()
            case "settings": self.openSettings()
            case "computer":
                let level = ComputerLevel.level(Int(value(after: "-level") ?? "3") ?? 3)
                self.startComputerGame(level: level, color: value(after: "-color") == "black" ? .black : .white,
                                       timeControl: value(after: "-time").flatMap(TimeControl.init(id:)) ?? .unlimited)
            case "review":
                self.openHistory()
                self.reviewing = self.store.records.first?.resolvingNames(self.knownPlayers)
            default: return
            }
            self.autoTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
                self?.automationTick(role: role)
            }
        }
    }

    /// Sample nearby games for checking the history screens in the simulator (launch argument only).
    private func seedHistoryForScreenshots() {
        let opponent = "SIM-DEVICE-1"
        func game(_ name: String, _ outcome: GameRecord.Outcome, _ color: PieceColor, daysAgo: Double) -> GameRecord {
            GameRecord(id: UUID(), date: Date().addingTimeInterval(-daysAgo * 86_400), mode: .online, myName: displayName,
                       opponentName: name, myColor: color, moves: ["e2e4", "e7e5", "g1f3"], san: ["e4", "e5", "Nf3"],
                       outcome: outcome, resultText: outcome == .draw ? "합의 무승부" : "기권",
                       timeControl: "3분 | 2", opponentDeviceID: opponent)
        }
        store.upsert(game("철수", .whiteWin, .white, daysAgo: 3))
        store.upsert(game("철수", .whiteWin, .black, daysAgo: 2))
        store.upsert(game("영희", .draw, .white, daysAgo: 1))
        knownPlayers.saw(opponent, name: "철수")
        knownPlayers.saw(opponent, name: "영희")
    }

    private func automationTick(role: String) {
        if role == "join", screen == .lobby, let peer, peer.status == .browsing, let first = peer.foundPeers.first {
            peer.join(first)
        }
        // Manual clock: press for scripted moves, but leave the last one unpressed so it can be seen.
        if let game, let side = game.awaitingPress, !autoMoves.isEmpty {
            game.pressClock(side)
            return
        }
        if let game, autoMoves.isEmpty, let drop = autoDrop, game.game.ply > 0 {
            autoDrop = nil
            _ = game.drop(from: drop.from, to: drop.to)
            return
        }
        if let game, game.canMove, let next = autoMoves.first {
            autoMoves.removeFirst()
            game.play(next)
        }
    }
}
