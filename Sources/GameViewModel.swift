import Foundation

struct PromotionRequest: Identifiable {
    let id = UUID()
    let from: Int
    let to: Int
}

/// Drives one game, either on a single device or against a nearby peer.
final class GameViewModel: ObservableObject {
    let isOnline: Bool
    let opponentName: String
    private weak var peer: PeerSession?

    @Published private(set) var game = ChessGame()
    @Published private(set) var myColor: PieceColor
    @Published var selected: Int?
    @Published var promotion: PromotionRequest?
    @Published var incomingDrawOffer = false
    @Published private(set) var drawOfferPending = false
    @Published var incomingRematch = false
    @Published private(set) var rematchPending = false
    @Published private(set) var opponentLeft = false
    @Published var notice: String?

    /// Local two-player game on one device.
    init() {
        isOnline = false
        opponentName = ""
        myColor = .white
    }

    /// Game against a nearby device.
    init(myColor: PieceColor, opponentName: String, peer: PeerSession) {
        isOnline = true
        self.myColor = myColor
        self.opponentName = opponentName
        self.peer = peer
        peer.onMessage = { [weak self] in self?.handle($0) }
        peer.onDisconnect = { [weak self] in self?.opponentLeft = true }
    }

    var flipped: Bool { isOnline && myColor == .black }
    var isMyTurn: Bool { !isOnline || game.position.sideToMove == myColor }
    var canMove: Bool { !game.result.isOver && isMyTurn && !opponentLeft }

    var targets: Set<Int> {
        guard let selected else { return [] }
        return Set(game.legalMoves(from: selected).map(\.to))
    }

    var checkedKingSquare: Int? {
        let side = game.position.sideToMove
        return game.position.inCheck(side) ? game.position.kingSquare(side) : nil
    }

    var statusTitle: String {
        if game.result.isOver {
            guard isOnline else { return game.result.description }
            if let winner = game.result.winner { return winner == myColor ? "승리했습니다!" : "패배했습니다" }
            return "무승부"
        }
        if isOnline { return isMyTurn ? "내 차례" : "\(opponentName)님 차례" }
        return "\(game.position.sideToMove.koreanName) 차례"
    }

    var statusDetail: String? {
        if game.result.isOver { return isOnline ? game.result.description : nil }
        if opponentLeft { return nil }
        return checkedKingSquare != nil ? "체크!" : nil
    }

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
    }

    // MARK: Actions

    func resign() {
        let color = isOnline ? myColor : game.position.sideToMove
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
        game = ChessGame()
        if swapColors { myColor = myColor.opposite }
        selected = nil
        promotion = nil
        drawOfferPending = false
        incomingDrawOffer = false
        rematchPending = false
        incomingRematch = false
        notice = nil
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
