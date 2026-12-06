import Foundation

struct PromotionRequest: Identifiable {
    let id = UUID()
    let from: Int
    let to: Int
    /// Replacing the last move before the clock is pressed.
    var revision = false
}

/// Drives one game, either on a single device or against a nearby peer.
final class GameViewModel: ObservableObject {
    let isOnline: Bool
    /// Set when playing against Stockfish.
    let computerLevel: ComputerLevel?
    let opponentName: String
    /// Nearby opponent's persistent device ID (nil for older builds and non-nearby games).
    let opponentDeviceID: String?
    let timeControl: TimeControl
    /// Same-device games: board orientation and whether players press the clock themselves.
    let orientation: LocalOrientation
    let manualClock: Bool
    private weak var peer: PeerSession?

    @Published private(set) var game = ChessGame() {
        didSet {
            if game.ply == oldValue.ply + 1 {
                // Clock first: the mover's time is charged at the instant the move is committed.
                advanceClock(mover: game.positions[game.ply - 1].sideToMove)
                if let san = game.sanMoves.last {
                    MainActor.assumeIsolated { Feedback.shared.moved(san: san) }
                }
            }
            if game.result.isOver && !oldValue.result.isOver {
                stopClock()
                showGameOver = true
                onFinished?()
            }
            if game.ply != oldValue.ply { viewPly = nil }
        }
    }
    @Published private(set) var clock: ChessClock
    private var flagTimer: Timer?
    /// Manual clock: the side that has moved and must now press its clock.
    @Published private(set) var awaitingPress: PieceColor?
    /// Colour at the bottom in "rotate" orientation; follows the turn after the move animation.
    @Published private(set) var rotatedBottom: PieceColor = .white
    @Published private(set) var myColor: PieceColor
    @Published var selected: Int?
    @Published var promotion: PromotionRequest?
    @Published var incomingDrawOffer = false
    @Published private(set) var drawOfferPending = false
    @Published var incomingRematch = false
    @Published private(set) var rematchPending = false
    @Published private(set) var opponentLeft = false
    @Published var notice: String?
    @Published var showGameOver = false
    /// Ply being viewed while browsing earlier moves; nil means the live position.
    @Published var viewPly: Int?
    @Published private(set) var computerThinking = false
    private var searchToken = 0

    /// Identifies the current game in the local history (changes on rematch).
    private(set) var recordID = UUID()
    private(set) var startedAt = Date()
    var onFinished: (() -> Void)?

    /// Local two-player game on one device.
    init(timeControl: TimeControl = .unlimited, orientation: LocalOrientation = .fixed, manualClock: Bool = false) {
        isOnline = false
        computerLevel = nil
        opponentName = ""
        opponentDeviceID = nil
        myColor = .white
        self.timeControl = timeControl
        self.orientation = orientation
        // The press-to-switch clock is a face-to-face feature (the clock sits beside the board).
        self.manualClock = manualClock && timeControl.isTimed && orientation == .faceToFace
        clock = ChessClock(timeControl)
    }

    /// Game against Stockfish.
    init(computer level: ComputerLevel, humanColor: PieceColor, timeControl: TimeControl = .unlimited) {
        isOnline = false
        computerLevel = level
        opponentName = level.opponentName
        opponentDeviceID = nil
        myColor = humanColor
        self.timeControl = timeControl
        orientation = .fixed
        manualClock = false
        clock = ChessClock(timeControl)
        if humanColor == .black {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.requestComputerMove() }
        }
    }

    /// Game against a nearby device.
    init(myColor: PieceColor, opponentName: String, peer: PeerSession, timeControl: TimeControl = .unlimited,
         opponentDeviceID: String? = nil) {
        isOnline = true
        computerLevel = nil
        self.opponentDeviceID = opponentDeviceID
        self.myColor = myColor
        self.timeControl = timeControl
        orientation = .fixed
        manualClock = false
        clock = ChessClock(timeControl)
        self.opponentName = opponentName
        self.peer = peer
        peer.onMessage = { [weak self] in self?.handle($0) }
        peer.onDisconnect = { [weak self] in self?.opponentLeft = true }
        peer.onReconnect = { [weak self] in self?.sendResume() }
    }

    deinit { flagTimer?.invalidate() }

    // MARK: Clock

    var isTimed: Bool { timeControl.isTimed }

    /// Charges the side that just moved, adds the increment, and starts the opponent's clock.
    /// White's first move is untimed: clocks start once White has moved.
    private func advanceClock(mover: PieceColor) {
        if orientation == .rotate && !manualClock { rotateAfterMove(to: mover.opposite) }
        guard isTimed else { return }
        if manualClock && !game.result.isOver {
            // Like a physical clock: the mover's time keeps running until they press.
            awaitingPress = mover
            return
        }
        let next: PieceColor? = game.result.isOver ? nil : mover.opposite
        clock.switchTurn(mover: mover, increment: TimeInterval(timeControl.increment), next: next)
        scheduleFlagCheck()
    }

    /// Side whose clock button is up on the big clock.
    var clockRaised: PieceColor { clock.running ?? awaitingPress ?? game.position.sideToMove }

    /// Manual clock: `color` hits their clock after moving.
    func pressClock(_ color: PieceColor) {
        guard awaitingPress == color, !game.result.isOver else { return }
        awaitingPress = nil
        clock.switchTurn(mover: color, increment: TimeInterval(timeControl.increment), next: color.opposite)
        scheduleFlagCheck()
        MainActor.assumeIsolated { Feedback.shared.clockPressed() }
        if orientation == .rotate { rotatedBottom = color.opposite }
    }

    private func rotateAfterMove(to color: PieceColor) {
        // Wait for the piece to land so the move animation and the board turn don't mix.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.game.position.sideToMove == color else { return }
            self.rotatedBottom = color
        }
    }

    private func stopClock() {
        awaitingPress = nil
        flagTimer?.invalidate()
        flagTimer = nil
        guard isTimed else { return }
        clock.stop()
    }

    /// One timer per turn, set for the exact moment the running side's time would reach zero.
    private func scheduleFlagCheck() {
        flagTimer?.invalidate()
        flagTimer = nil
        guard let side = clock.running else { return }
        let left = clock.remaining(side)
        flagTimer = Timer.scheduledTimer(withTimeInterval: left + 0.01, repeats: false) { [weak self] _ in
            self?.checkFlag()
        }
    }

    private func checkFlag() {
        guard let side = clock.running, !game.result.isOver else { return }
        guard clock.remaining(side) <= 0 else {
            scheduleFlagCheck()
            return
        }
        if isOnline && side != myColor && !opponentLeft {
            // The opponent's device decides its own flag; only fall back if it stays silent.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, self.clock.running == side, !self.game.result.isOver else { return }
                self.applyFlag(side)
            }
            return
        }
        applyFlag(side)
        if isOnline && side == myColor { peer?.send(NetMessage(kind: .flag)) }
    }

    private func applyFlag(_ side: PieceColor) {
        searchToken += 1
        computerThinking = false
        clock.set(side, 0)
        game.flag(side)
    }

    // MARK: Derived state

    var isComputer: Bool { computerLevel != nil }
    /// True when this device controls only one colour (nearby or computer games).
    var playsOneSide: Bool { isOnline || isComputer }
    var flipped: Bool {
        if playsOneSide { return myColor == .black }
        return orientation == .rotate && rotatedBottom == .black
    }
    /// Face-to-face: black pieces and Black's player bar are turned towards the far side.
    var faceToFace: Bool { !playsOneSide && orientation == .faceToFace }
    var isMyTurn: Bool { !playsOneSide || game.position.sideToMove == myColor }
    var isLive: Bool { viewPly == nil }
    var canMove: Bool { !game.result.isOver && isMyTurn && !opponentLeft && isLive && awaitingPress == nil }

    var shownPly: Int { viewPly ?? game.ply }
    var shownPosition: Position { game.positions[shownPly] }
    var shownPieceIDs: [Int?] { game.pieceIDs[shownPly] }
    var shownLastMove: Move? { shownPly > 0 ? game.moves[shownPly - 1] : nil }

    var targets: Set<Int> {
        guard let selected, isLive else { return [] }
        if canRevise, let last = game.lastMove {
            var squares = Set(revisionMoves(from: baseSquare(selected)).map(\.to))
            if selected == last.to { squares.insert(last.from) }  // put it back
            return squares
        }
        return Set(game.legalMoves(from: selected).map(\.to))
    }

    // MARK: Revising before the clock is pressed

    /// Manual clock: until the mover presses their clock, they may take the move back or play another one.
    var canRevise: Bool {
        manualClock && awaitingPress != nil && isLive && !game.result.isOver && game.ply > 0
    }

    /// Board square in the position before the last move: the moved piece maps back to where it came from.
    private func baseSquare(_ square: Int) -> Int {
        guard let last = game.lastMove else { return square }
        return square == last.to ? last.from : square
    }

    private func revisionMoves(from square: Int) -> [Move] {
        game.positions[game.ply - 1].legalMoves().filter { $0.from == square }
    }

    private func isMoversPiece(_ square: Int) -> Bool {
        guard let mover = awaitingPress, let piece = game.position[square] else { return false }
        return piece.color == mover
    }

    private func undoLastMove() {
        game = game.withoutLastMove()
        awaitingPress = nil  // the mover's clock keeps running; it's simply their turn again
        selected = nil
    }

    private func revise(to move: Move) {
        guard let mover = awaitingPress else { return }
        var replaced = game.withoutLastMove()
        guard replaced.play(move) else { return }
        game = replaced
        selected = nil
        if !game.result.isOver { awaitingPress = mover }
        if let san = game.sanMoves.last { MainActor.assumeIsolated { Feedback.shared.moved(san: san) } }
    }

    /// Tap handling while a move may still be revised. Returns true if it handled the tap.
    private func reviseTap(_ square: Int) -> Bool {
        guard canRevise, let last = game.lastMove else { return false }
        if let selected {
            if selected == last.to && square == last.from {
                undoLastMove()
                return true
            }
            let candidates = revisionMoves(from: baseSquare(selected)).filter { $0.to == square }
            if candidates.count > 1 {
                promotion = PromotionRequest(from: baseSquare(selected), to: square, revision: true)
                return true
            }
            if let move = candidates.first {
                revise(to: move)
                return true
            }
        }
        selected = isMoversPiece(square) && selected != square ? square : nil
        return true
    }

    var checkSquare: Int? {
        let position = shownPosition
        let side = position.sideToMove
        return position.inCheck(side) ? position.kingSquare(side) : nil
    }

    /// Colour shown at the bottom of the board.
    var bottomColor: PieceColor { flipped ? .black : .white }

    func name(of color: PieceColor) -> String {
        guard playsOneSide else { return color.koreanName }
        return color == myColor ? "나" : opponentName
    }

    var gameOverTitle: String {
        guard let winner = game.result.winner else { return "무승부" }
        if playsOneSide { return winner == myColor ? "승리했습니다!" : "패배했습니다" }
        return "\(winner.koreanName) 승리"
    }

    // MARK: Browsing earlier moves

    func show(ply: Int) {
        let clamped = max(0, min(ply, game.ply))
        viewPly = clamped == game.ply ? nil : clamped
        selected = nil
    }

    func stepBack() { show(ply: shownPly - 1) }
    func stepForward() { show(ply: shownPly + 1) }

    // MARK: Board input

    func tap(_ square: Int) {
        if reviseTap(square) { return }
        guard canMove else {
            selected = nil
            return
        }
        if let from = selected {
            let candidates = game.legalMoves(from: from).filter { $0.to == square }
            if candidates.count > 1 {
                promotion = PromotionRequest(from: from, to: square)
                return
            }
            if let move = candidates.first {
                commit(move)
                return
            }
        }
        if let piece = game.position[square], piece.color == game.position.sideToMove, selected != square {
            selected = square
        } else {
            selected = nil
        }
    }

    var interaction: BoardInteraction {
        BoardInteraction(tap: { [weak self] in self?.tap($0) },
                         canDrag: { [weak self] in self?.canDrag($0) ?? false },
                         beginDrag: { [weak self] in self?.selected = $0 },
                         drop: { [weak self] in self?.drop(from: $0, to: $1) ?? .rejected })
    }

    func canDrag(_ square: Int) -> Bool {
        if canRevise { return isMoversPiece(square) }
        guard canMove, let piece = game.position[square] else { return false }
        return piece.color == game.position.sideToMove
    }

    func drop(from: Int, to: Int) -> DropResult {
        if canRevise, let last = game.lastMove {
            if from == last.to && to == last.from {
                undoLastMove()
                return .moved
            }
            let candidates = revisionMoves(from: baseSquare(from)).filter { $0.to == to }
            if candidates.count > 1 {
                promotion = PromotionRequest(from: baseSquare(from), to: to, revision: true)
                return .pending
            }
            if let move = candidates.first {
                revise(to: move)
                return .moved
            }
            selected = from
            return .rejected
        }
        let candidates = game.legalMoves(from: from).filter { $0.to == to }
        if candidates.count > 1 {
            promotion = PromotionRequest(from: from, to: to)
            return .pending
        }
        if let move = candidates.first {
            commit(move)
            return .moved
        }
        // Dropped back on its own square (or an illegal one): keep it selected for tap-to-move.
        selected = from
        return .rejected
    }

    func promote(to type: PieceType) {
        guard let request = promotion else { return }
        promotion = nil
        let move = Move(request.from, request.to, promotion: type)
        if request.revision { revise(to: move) } else { commit(move) }
    }

    /// Plays a move as if the current player entered it (used by automated checks).
    func play(_ move: Move) {
        guard canMove else { return }
        commit(move)
    }

    private func commit(_ move: Move) {
        let ply = game.ply
        guard game.play(move) else { return }
        selected = nil
        drawOfferPending = false
        incomingDrawOffer = false
        if isOnline {
            let left = isTimed ? clock.remaining(game.positions[ply].sideToMove) : nil
            peer?.send(NetMessage(kind: .move, move: move, ply: ply, clock: left))
        }
        if isComputer { requestComputerMove() }
    }

    // MARK: Computer

    private func requestComputerMove() {
        guard let level = computerLevel, !game.result.isOver, game.position.sideToMove != myColor else { return }
        searchToken += 1
        let token = searchToken
        computerThinking = true
        let started = Date()
        // In timed games never spend more than ~1/30 of the remaining time on a move.
        let cap = isTimed ? max(50, Int(clock.remaining(myColor.opposite) * 1000 / 30)) : nil
        Stockfish.shared.bestMove(fen: game.position.fen, level: level, maxMovetime: cap) { [weak self] move in
            guard let self, token == self.searchToken else { return }
            // Never answer instantly: a short pause reads as "thinking" and lets the player's move land.
            let wait = max(0, 0.45 - Date().timeIntervalSince(started))
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, token == self.searchToken else { return }
                self.computerThinking = false
                if let move, self.game.play(move) {
                    self.selected = nil
                } else {
                    self.notice = "Stockfish가 수를 두지 못했습니다. 무르기 후 다시 시도해 주세요."
                }
            }
        }
    }

    /// Takebacks only in untimed computer games (as on chess.com, timed games don't allow them).
    var canTakeBack: Bool { isComputer && !isTimed && game.ply > 0 && (game.ply > 1 || myColor == .white) }

    /// Undoes the computer's reply and the player's last move, so it is the player's turn again.
    func takeBack() {
        guard canTakeBack else { return }
        searchToken += 1
        computerThinking = false
        var keep = game.ply - 1
        while keep > 0 && game.positions[keep].sideToMove != myColor { keep -= 1 }
        game = ChessGame(replaying: game.moves.prefix(keep).map(\.uci))
        selected = nil
        promotion = nil
        showGameOver = false
        if game.position.sideToMove != myColor { requestComputerMove() }
    }

    // MARK: Actions

    func resign() {
        let color = playsOneSide ? myColor : game.position.sideToMove
        searchToken += 1
        computerThinking = false
        game.resign(color)
        selected = nil
        if isOnline { peer?.send(NetMessage(kind: .resign)) }
    }

    /// Pressing "leave" in a nearby game is a forfeit: lose here and tell the opponent.
    func leave() {
        guard isOnline, !game.result.isOver, !opponentLeft else { return }
        game.abandon(myColor)
        peer?.send(NetMessage(kind: .leave))
    }

    /// Result line for the game-over card, worded from this player's side where it matters.
    var resultDetail: String {
        if case .abandoned(let winner) = game.result, playsOneSide {
            return winner == myColor ? "상대가 대국을 나갔습니다" : "대국을 나갔습니다"
        }
        return game.result.description
    }

    func offerDraw() {
        guard !game.result.isOver else { return }
        if isOnline {
            drawOfferPending = true
            peer?.send(NetMessage(kind: .drawOffer))
        } else {
            game.agreeDraw()
        }
    }

    func respondToDraw(accept: Bool) {
        incomingDrawOffer = false
        if accept {
            game.agreeDraw()
            peer?.send(NetMessage(kind: .drawAccept))
        } else {
            peer?.send(NetMessage(kind: .drawDecline))
        }
    }

    func requestRematch() {
        if isOnline {
            rematchPending = true
            peer?.send(NetMessage(kind: .rematchRequest))
        } else {
            resetGame(swapColors: false)
        }
    }

    func acceptRematch() {
        incomingRematch = false
        peer?.send(NetMessage(kind: .rematchAccept))
        resetGame(swapColors: true)
    }

    func declineRematch() {
        incomingRematch = false
        peer?.send(NetMessage(kind: .rematchDecline))
    }

    private func resetGame(swapColors: Bool) {
        searchToken += 1
        computerThinking = false
        flagTimer?.invalidate()
        flagTimer = nil
        clock = ChessClock(timeControl)
        awaitingPress = nil
        rotatedBottom = .white
        recordID = UUID()
        startedAt = Date()
        game = ChessGame()
        if swapColors { myColor = myColor.opposite }
        selected = nil
        promotion = nil
        viewPly = nil
        showGameOver = false
        drawOfferPending = false
        incomingDrawOffer = false
        rematchPending = false
        incomingRematch = false
        notice = nil
        if isComputer && myColor == .black {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.requestComputerMove() }
        }
    }

    // MARK: History

    func makeRecord(myName: String) -> GameRecord? {
        guard game.ply > 0 || game.result.isOver else { return nil }
        let outcome: GameRecord.Outcome
        let resultText: String
        switch game.result {
        case .ongoing:
            outcome = .unfinished
            resultText = opponentLeft ? "연결 끊김" : "중단"
        default:
            if let winner = game.result.winner {
                outcome = winner == .white ? .whiteWin : .blackWin
            } else {
                outcome = .draw
            }
            resultText = game.result.description
        }
        let mode: GameRecord.Mode = isOnline ? .online : (isComputer ? .computer : .local)
        return GameRecord(id: recordID, date: startedAt, mode: mode,
                          myName: myName, opponentName: playsOneSide ? opponentName : nil,
                          myColor: playsOneSide ? myColor : nil,
                          moves: game.moves.map(\.uci), san: game.sanMoves,
                          outcome: outcome, resultText: resultText, whiteChances: nil,
                          timeControl: timeControl.isTimed ? timeControl.label : nil,
                          opponentDeviceID: opponentDeviceID)
    }

    // MARK: Reconnection

    /// After the link comes back, tell the opponent where this device thinks the game is.
    private func sendResume() {
        let mine = isTimed ? clock.remaining(myColor) : nil
        peer?.send(NetMessage(kind: .resume, clock: mine, moves: game.moves.map(\.uci)))
    }

    /// Lines the two games up: whichever move list is longer wins if the other is a prefix of it.
    private func resume(with message: NetMessage) {
        let theirs = message.moves ?? []
        let mine = game.moves.map(\.uci)
        if theirs.count > mine.count && Array(theirs.prefix(mine.count)) == mine {
            for uci in theirs[mine.count...] {
                guard let move = Move(uci: uci), game.play(move) else { break }
            }
        } else if !(theirs.count <= mine.count && Array(mine.prefix(theirs.count)) == theirs) {
            notice = "두 기기의 기보가 달라 이어서 둘 수 없습니다. 새 대국을 시작해 주세요."
            return
        }
        if isTimed, let left = message.clock { clock.set(myColor.opposite, left) }
        opponentLeft = false
        notice = "다시 연결되었습니다."
    }

    // MARK: Network

    private func handle(_ message: NetMessage) {
        switch message.kind {
        case .move:
            guard let move = message.move, message.ply == game.ply,
                  game.position.sideToMove != myColor, game.play(move) else {
                notice = "상대의 수를 적용하지 못했습니다. 게임을 다시 시작해 주세요."
                return
            }
            if isTimed, let left = message.clock { clock.set(myColor.opposite, left) }
            selected = nil
            drawOfferPending = false
            incomingDrawOffer = false
        case .flag:
            applyFlag(myColor.opposite)
        case .resume:
            resume(with: message)
        case .leave:
            game.abandon(myColor.opposite)
        case .resign:
            game.resign(myColor.opposite)
        case .drawOffer:
            if !game.result.isOver { incomingDrawOffer = true }
        case .drawAccept:
            drawOfferPending = false
            game.agreeDraw()
        case .drawDecline:
            drawOfferPending = false
            notice = "\(opponentName)님이 무승부 제안을 거절했습니다."
        case .rematchRequest:
            if rematchPending {
                // Both asked at the same time: treat it as agreed on both sides.
                peer?.send(NetMessage(kind: .rematchAccept))
                resetGame(swapColors: true)
            } else {
                incomingRematch = true
            }
        case .rematchAccept:
            if rematchPending { resetGame(swapColors: true) }
        case .rematchDecline:
            rematchPending = false
            notice = "\(opponentName)님이 재대국을 거절했습니다."
        case .start:
            break
        }
    }
}

/// State for reviewing a stored game and charting Stockfish's win chances.
final class ReviewViewModel: ObservableObject {
    let record: GameRecord
    let game: ChessGame
    private let store: GameStore

    @Published var ply: Int
    @Published private(set) var chances: [Double]?
    @Published private(set) var analyzing = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var failed = false

    init(record: GameRecord, store: GameStore) {
        self.record = record
        self.store = store
        game = ChessGame(replaying: record.moves)
        ply = game.ply
        chances = record.whiteChances
    }

    var position: Position { game.positions[ply] }
    var pieceIDs: [Int?] { game.pieceIDs[ply] }
    var lastMove: Move? { ply > 0 ? game.moves[ply - 1] : nil }
    var flipped: Bool { record.mode != .local && record.myColor == .black }

    var checkSquare: Int? {
        let side = position.sideToMove
        return position.inCheck(side) ? position.kingSquare(side) : nil
    }

    func show(ply: Int) { self.ply = max(0, min(ply, game.ply)) }

    func analyze() {
        guard !analyzing else { return }
        analyzing = true
        failed = false
        progress = 0
        let id = record.id
        Stockfish.shared.analyze(positions: game.positions, progress: { [weak self] in
            self?.progress = $0
        }, completion: { [weak self, store] result in
            if let result { store.setChances(result, for: id) }
            guard let self else { return }
            self.analyzing = false
            if let result { self.chances = result } else { self.failed = true }
        })
    }
}
