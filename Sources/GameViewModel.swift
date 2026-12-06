import Foundation

struct PromotionRequest: Identifiable {
    let id = UUID()
    let from: Int
    let to: Int
}

/// Drives one game, either on a single device or against a nearby peer.
final class GameViewModel: ObservableObject {
    let isOnline: Bool
    /// Set when playing against Stockfish.
    let computerLevel: ComputerLevel?
    let opponentName: String
    private weak var peer: PeerSession?

    @Published private(set) var game = ChessGame() {
        didSet {
            if game.result.isOver && !oldValue.result.isOver {
                showGameOver = true
                onFinished?()
            }
            if game.ply != oldValue.ply { viewPly = nil }
            if game.ply == oldValue.ply + 1, let san = game.sanMoves.last {
                MainActor.assumeIsolated { Feedback.shared.moved(san: san) }
            }
        }
    }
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
    init() {
        isOnline = false
        computerLevel = nil
        opponentName = ""
        myColor = .white
    }

    /// Game against Stockfish.
    init(computer level: ComputerLevel, humanColor: PieceColor) {
        isOnline = false
        computerLevel = level
        opponentName = level.opponentName
        myColor = humanColor
        if humanColor == .black {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.requestComputerMove() }
        }
    }

    /// Game against a nearby device.
    init(myColor: PieceColor, opponentName: String, peer: PeerSession) {
        isOnline = true
        computerLevel = nil
        self.myColor = myColor
        self.opponentName = opponentName
        self.peer = peer
        peer.onMessage = { [weak self] in self?.handle($0) }
        peer.onDisconnect = { [weak self] in self?.opponentLeft = true }
    }

    // MARK: Derived state

    var isComputer: Bool { computerLevel != nil }
    /// True when this device controls only one colour (nearby or computer games).
    var playsOneSide: Bool { isOnline || isComputer }
    var flipped: Bool { playsOneSide && myColor == .black }
    var isMyTurn: Bool { !playsOneSide || game.position.sideToMove == myColor }
    var isLive: Bool { viewPly == nil }
    var canMove: Bool { !game.result.isOver && isMyTurn && !opponentLeft && isLive }

    var shownPly: Int { viewPly ?? game.ply }
    var shownPosition: Position { game.positions[shownPly] }
    var shownPieceIDs: [Int?] { game.pieceIDs[shownPly] }
    var shownLastMove: Move? { shownPly > 0 ? game.moves[shownPly - 1] : nil }

    var targets: Set<Int> {
        guard let selected, isLive else { return [] }
        return Set(game.legalMoves(from: selected).map(\.to))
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
        guard canMove, let piece = game.position[square] else { return false }
        return piece.color == game.position.sideToMove
    }

    func drop(from: Int, to: Int) -> DropResult {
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
        commit(Move(request.from, request.to, promotion: type))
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
        if isOnline { peer?.send(NetMessage(kind: .move, move: move, ply: ply)) }
        if isComputer { requestComputerMove() }
    }

    // MARK: Computer

    private func requestComputerMove() {
        guard let level = computerLevel, !game.result.isOver, game.position.sideToMove != myColor else { return }
        searchToken += 1
        let token = searchToken
        computerThinking = true
        let started = Date()
        Stockfish.shared.bestMove(fen: game.position.fen, level: level) { [weak self] move in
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

    var canTakeBack: Bool { isComputer && game.ply > 0 && (game.ply > 1 || myColor == .white) }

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
                          outcome: outcome, resultText: resultText, whiteChances: nil)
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
            selected = nil
            drawOfferPending = false
            incomingDrawOffer = false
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
