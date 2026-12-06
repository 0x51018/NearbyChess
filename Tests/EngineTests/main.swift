import Foundation

// Engine self-test: perft node counts from well-known reference positions,
// plus notation and game-end checks. Build with:
//   swiftc -O Sources/ChessEngine.swift Tests/EngineTests/main.swift -o /tmp/engine-tests

var failures = 0

func check(_ condition: Bool, _ label: String) {
    if condition {
        print("PASS  \(label)")
    } else {
        print("FAIL  \(label)")
        failures += 1
    }
}

func perft(_ position: Position, _ depth: Int) -> Int {
    let moves = position.legalMoves()
    if depth == 1 { return moves.count }
    return moves.reduce(0) { $0 + perft(position.applying($1), depth - 1) }
}

let perftCases: [(name: String, fen: String, expected: [Int])] = [
    ("start", Position.startFEN, [20, 400, 8902, 197281]),
    ("kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", [48, 2039, 97862]),
    ("position3", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", [14, 191, 2812, 43238]),
    ("position4", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", [6, 264, 9467]),
    ("position5", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", [44, 1486, 62379]),
]

for c in perftCases {
    let position = Position(fen: c.fen)!
    for (i, expected) in c.expected.enumerated() {
        let n = perft(position, i + 1)
        check(n == expected, "perft \(c.name) depth \(i + 1) = \(n) (expected \(expected))")
    }
}

// FEN round trip
for c in perftCases {
    check(Position(fen: c.fen)!.fen == c.fen, "FEN round trip \(c.name)")
}

func sanSequence(_ fen: String, _ ucis: [String]) -> [String] {
    var game = ChessGame(position: Position(fen: fen)!)
    for u in ucis { _ = game.play(Move(uci: u)!) }
    return game.sanMoves
}

check(sanSequence(Position.startFEN, ["e2e4", "e7e5", "g1f3"]) == ["e4", "e5", "Nf3"], "SAN opening")
check(sanSequence("4k3/8/8/8/8/8/4K3/R6R w - - 0 1", ["a1d1"]) == ["Rad1"], "SAN disambiguation")
check(sanSequence("8/P7/8/8/8/8/8/k6K w - - 0 1", ["a7a8q"]) == ["a8=Q+"], "SAN promotion with check")
check(sanSequence("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", ["e1g1", "e8c8"]) == ["O-O", "O-O-O"], "SAN castling")

// Fool's mate
var fools = ChessGame()
for u in ["f2f3", "e7e5", "g2g4", "d8h4"] { _ = fools.play(Move(uci: u)!) }
check(fools.result == .checkmate(winner: .black), "fool's mate is checkmate for black")
check(fools.sanMoves.last == "Qh4#", "fool's mate SAN ends with #")
check(!fools.play(Move(uci: "a2a3")!), "no moves accepted after game end")

// Stalemate
check(ChessGame(position: Position(fen: "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1")!).result == .stalemate, "stalemate detected")

// Insufficient material
check(ChessGame(position: Position(fen: "8/8/8/4k3/8/8/8/4K3 w - - 0 1")!).result == .insufficientMaterial, "K vs K is a draw")
check(ChessGame(position: Position(fen: "8/8/8/4k3/8/8/8/3NK3 w - - 0 1")!).result == .insufficientMaterial, "K+N vs K is a draw")
check(ChessGame(position: Position(fen: "8/8/8/4k3/8/8/8/2R1K3 w - - 0 1")!).result == .ongoing, "K+R vs K continues")

// Threefold repetition
var repetition = ChessGame()
for u in ["g1f3", "g8f6", "f3g1", "f6g8", "g1f3", "g8f6", "f3g1", "f6g8"] { _ = repetition.play(Move(uci: u)!) }
check(repetition.result == .threefoldRepetition, "threefold repetition detected")

// Illegal move rejected
var illegal = ChessGame()
check(!illegal.play(Move(uci: "e2e5")!), "illegal pawn jump rejected")

// Network message round trip
let encoded = try! JSONEncoder().encode(Move(uci: "e7e8n")!)
check(try! JSONDecoder().decode(Move.self, from: encoded) == Move(uci: "e7e8n")!, "Move JSON round trip")

// Piece identity tracking (drives move animation)
var castle = ChessGame(position: Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")!)
_ = castle.play(Move(uci: "e1g1")!)
let afterCastle = castle.pieceIDs.last!
check(afterCastle[6] == 4 && afterCastle[5] == 7 && afterCastle[4] == nil && afterCastle[7] == nil,
      "castling carries king and rook identities")

var enPassant = ChessGame()
for u in ["e2e4", "a7a6", "e4e5", "d7d5", "e5d6"] { _ = enPassant.play(Move(uci: u)!) }
let afterEP = enPassant.pieceIDs.last!
check(afterEP[Square.parse("d6")!] == Square.parse("e2")! && afterEP[Square.parse("d5")!] == nil,
      "en passant removes the captured pawn identity")
check(enPassant.pieceIDs.count == enPassant.positions.count, "one identity layout per position")
let occupied = enPassant.position.board.indices.filter { enPassant.position[$0] != nil }
check(occupied.allSatisfy { afterEP[$0] != nil } && Set(occupied.compactMap { afterEP[$0] }).count == occupied.count,
      "every piece has a unique identity")

// Time-out results
var flagged = ChessGame()
_ = flagged.play(Move(uci: "e2e4")!)
flagged.flag(.black)
check(flagged.result == .timeout(winner: .white), "flag fall loses when the opponent can mate")
var lone = ChessGame(position: Position(fen: "8/8/8/4k3/8/8/4p3/4K3 w - - 0 1")!)
lone.flag(.black)
check(lone.result == .timeoutDraw, "flag fall is a draw when the opponent has a bare king")
check(Position(fen: "8/8/8/4k3/8/8/8/2BNK3 w - - 0 1")!.hasMatingMaterial(.white), "B+N counts as mating material")

var abandoned = ChessGame()
abandoned.abandon(.white)
check(abandoned.result == .abandoned(winner: .black) && abandoned.result.winner == .black, "leaving counts as a loss")

var revised = ChessGame()
for u in ["e2e4", "d7d5", "e4d5"] { _ = revised.play(Move(uci: u)!) }
let takenBack = revised.withoutLastMove()
check(takenBack.ply == 2 && takenBack.position[Square.parse("d5")!] == Piece(type: .pawn, color: .black)
      && takenBack.pieceIDs.last! == revised.pieceIDs[2], "taking back a capture restores the piece and identities")

print(failures == 0 ? "ENGINE_TESTS_PASS" : "ENGINE_TESTS_FAIL (\(failures))")
exit(failures == 0 ? 0 : 1)
