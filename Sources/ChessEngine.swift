import Foundation

// MARK: - Basic types

enum PieceColor: String, Codable, Hashable {
    case white, black

    var opposite: PieceColor { self == .white ? .black : .white }
    var koreanName: String { self == .white ? "백" : "흑" }
}

enum PieceType: String, Codable, Hashable, CaseIterable {
    case pawn, knight, bishop, rook, queen, king

    var sanLetter: String {
        switch self {
        case .pawn: return ""
        case .knight: return "N"
        case .bishop: return "B"
        case .rook: return "R"
        case .queen: return "Q"
        case .king: return "K"
        }
    }

    var koreanName: String {
        switch self {
        case .pawn: return "폰"
        case .knight: return "나이트"
        case .bishop: return "비숍"
        case .rook: return "룩"
        case .queen: return "퀸"
        case .king: return "킹"
        }
    }
}

struct Piece: Hashable, Codable {
    let type: PieceType
    let color: PieceColor

    var fenChar: Character {
        let lower: Character
        switch type {
        case .pawn: lower = "p"
        case .knight: lower = "n"
        case .bishop: lower = "b"
        case .rook: lower = "r"
        case .queen: lower = "q"
        case .king: lower = "k"
        }
        return color == .white ? Character(lower.uppercased()) : lower
    }
}

extension Piece {
    init?(fenChar: Character) {
        let type: PieceType
        switch Character(fenChar.lowercased()) {
        case "p": type = .pawn
        case "n": type = .knight
        case "b": type = .bishop
        case "r": type = .rook
        case "q": type = .queen
        case "k": type = .king
        default: return nil
        }
        self.init(type: type, color: fenChar.isUppercase ? .white : .black)
    }
}

/// Squares are 0...63, a1 = 0, h1 = 7, a8 = 56, h8 = 63.
enum Square {
    static func file(_ s: Int) -> Int { s & 7 }
    static func rank(_ s: Int) -> Int { s >> 3 }

    static func index(file: Int, rank: Int) -> Int? {
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        return rank * 8 + file
    }

    static func name(_ s: Int) -> String {
        let files = Array("abcdefgh")
        return "\(files[file(s)])\(rank(s) + 1)"
    }

    static func parse(_ text: String) -> Int? {
        let chars = Array(text)
        guard chars.count == 2,
              let f = "abcdefgh".firstIndex(of: chars[0]),
              let r = chars[1].wholeNumberValue else { return nil }
        return index(file: "abcdefgh".distance(from: "abcdefgh".startIndex, to: f), rank: r - 1)
    }

    static func isLight(_ s: Int) -> Bool { (file(s) + rank(s)) % 2 == 1 }
}

struct Move: Hashable, Codable {
    var from: Int
    var to: Int
    var promotion: PieceType?

    init(_ from: Int, _ to: Int, promotion: PieceType? = nil) {
        self.from = from
        self.to = to
        self.promotion = promotion
    }

    init?(uci: String) {
        let chars = Array(uci)
        guard chars.count == 4 || chars.count == 5,
              let from = Square.parse(String(chars[0...1])),
              let to = Square.parse(String(chars[2...3])) else { return nil }
        var promotion: PieceType?
        if chars.count == 5 {
            guard let piece = Piece(fenChar: chars[4]) else { return nil }
            promotion = piece.type
        }
        self.init(from, to, promotion: promotion)
    }

    var uci: String {
        let promo = promotion.map { String(Piece(type: $0, color: .black).fenChar) } ?? ""
        return Square.name(from) + Square.name(to) + promo
    }
}

struct CastlingRights: Hashable, Codable {
    var whiteKingside: Bool
    var whiteQueenside: Bool
    var blackKingside: Bool
    var blackQueenside: Bool

    var fen: String {
        var s = ""
        if whiteKingside { s += "K" }
        if whiteQueenside { s += "Q" }
        if blackKingside { s += "k" }
        if blackQueenside { s += "q" }
        return s.isEmpty ? "-" : s
    }
}

// MARK: - Position

struct Position: Hashable {
    var board: [Piece?]
    var sideToMove: PieceColor
    var castling: CastlingRights
    var enPassant: Int?
    var halfmoveClock: Int
    var fullmoveNumber: Int

    static let startFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    static let start = Position(fen: startFEN)!

    private static let knightOffsets = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    private static let kingOffsets = [(1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1), (0, -1), (1, -1)]
    private static let rookDirections = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    private static let bishopDirections = [(1, 1), (1, -1), (-1, 1), (-1, -1)]

    subscript(_ square: Int) -> Piece? { board[square] }

    init?(fen: String) {
        let parts = fen.split(separator: " ")
        guard parts.count >= 4 else { return nil }
        let rows = parts[0].split(separator: "/", omittingEmptySubsequences: false)
        guard rows.count == 8 else { return nil }

        var board = [Piece?](repeating: nil, count: 64)
        for (i, row) in rows.enumerated() {
            let rank = 7 - i
            var file = 0
            for ch in row {
                if let digit = ch.wholeNumberValue {
                    file += digit
                } else {
                    guard file < 8, let piece = Piece(fenChar: ch) else { return nil }
                    board[rank * 8 + file] = piece
                    file += 1
                }
            }
            guard file == 8 else { return nil }
        }
        self.board = board

        switch parts[1] {
        case "w": sideToMove = .white
        case "b": sideToMove = .black
        default: return nil
        }
        let c = parts[2]
        castling = CastlingRights(whiteKingside: c.contains("K"), whiteQueenside: c.contains("Q"),
                                  blackKingside: c.contains("k"), blackQueenside: c.contains("q"))
        enPassant = parts[3] == "-" ? nil : Square.parse(String(parts[3]))
        halfmoveClock = parts.count > 4 ? Int(parts[4]) ?? 0 : 0
        fullmoveNumber = parts.count > 5 ? Int(parts[5]) ?? 1 : 1
    }

    var boardFEN: String {
        var rows: [String] = []
        for rank in stride(from: 7, through: 0, by: -1) {
            var row = ""
            var empty = 0
            for file in 0..<8 {
                if let piece = board[rank * 8 + file] {
                    if empty > 0 { row += String(empty); empty = 0 }
                    row.append(piece.fenChar)
                } else {
                    empty += 1
                }
            }
            if empty > 0 { row += String(empty) }
            rows.append(row)
        }
        return rows.joined(separator: "/")
    }

    var fen: String {
        let ep = enPassant.map(Square.name) ?? "-"
        return "\(boardFEN) \(sideToMove == .white ? "w" : "b") \(castling.fen) \(ep) \(halfmoveClock) \(fullmoveNumber)"
    }

    /// Key used for repetition detection. The en passant square only counts when a capture there is legal.
    var repetitionKey: String {
        var ep = "-"
        if let target = enPassant,
           legalMoves().contains(where: { $0.to == target && board[$0.from]?.type == .pawn }) {
            ep = Square.name(target)
        }
        return "\(boardFEN) \(sideToMove == .white ? "w" : "b") \(castling.fen) \(ep)"
    }

    // MARK: Attacks

    func kingSquare(_ color: PieceColor) -> Int? {
        board.firstIndex(of: Piece(type: .king, color: color))
    }

    func inCheck(_ color: PieceColor) -> Bool {
        guard let king = kingSquare(color) else { return false }
        return isAttacked(king, by: color.opposite)
    }

    func isAttacked(_ square: Int, by color: PieceColor) -> Bool {
        let f = Square.file(square), r = Square.rank(square)

        let pawnRank = color == .white ? r - 1 : r + 1
        for df in [-1, 1] {
            if let s = Square.index(file: f + df, rank: pawnRank), board[s] == Piece(type: .pawn, color: color) {
                return true
            }
        }
        for (df, dr) in Self.knightOffsets {
            if let s = Square.index(file: f + df, rank: r + dr), board[s] == Piece(type: .knight, color: color) {
                return true
            }
        }
        for (df, dr) in Self.kingOffsets {
            if let s = Square.index(file: f + df, rank: r + dr), board[s] == Piece(type: .king, color: color) {
                return true
            }
        }
        if rayHits(from: f, r, directions: Self.rookDirections, color: color, types: [.rook, .queen]) { return true }
        if rayHits(from: f, r, directions: Self.bishopDirections, color: color, types: [.bishop, .queen]) { return true }
        return false
    }

    private func rayHits(from f: Int, _ r: Int, directions: [(Int, Int)], color: PieceColor, types: [PieceType]) -> Bool {
        for (df, dr) in directions {
            var cf = f + df, cr = r + dr
            while let s = Square.index(file: cf, rank: cr) {
                if let p = board[s] {
                    if p.color == color && types.contains(p.type) { return true }
                    break
                }
                cf += df
                cr += dr
            }
        }
        return false
    }

    // MARK: Move generation

    func pseudoLegalMoves() -> [Move] {
        var moves: [Move] = []
        moves.reserveCapacity(64)
        let us = sideToMove
        let them = us.opposite

        for sq in 0..<64 {
            guard let piece = board[sq], piece.color == us else { continue }
            let f = Square.file(sq), r = Square.rank(sq)

            func addSteps(_ offsets: [(Int, Int)]) {
                for (df, dr) in offsets {
                    guard let t = Square.index(file: f + df, rank: r + dr) else { continue }
                    if let target = board[t], target.color == us { continue }
                    moves.append(Move(sq, t))
                }
            }

            func addSlides(_ directions: [(Int, Int)]) {
                for (df, dr) in directions {
                    var cf = f + df, cr = r + dr
                    while let t = Square.index(file: cf, rank: cr) {
                        if let target = board[t] {
                            if target.color != us { moves.append(Move(sq, t)) }
                            break
                        }
                        moves.append(Move(sq, t))
                        cf += df
                        cr += dr
                    }
                }
            }

            switch piece.type {
            case .pawn:
                let dir = us == .white ? 1 : -1
                let startRank = us == .white ? 1 : 6
                let promotionRank = us == .white ? 7 : 0

                func addPawnMove(_ to: Int) {
                    if Square.rank(to) == promotionRank {
                        for type in [PieceType.queen, .rook, .bishop, .knight] {
                            moves.append(Move(sq, to, promotion: type))
                        }
                    } else {
                        moves.append(Move(sq, to))
                    }
                }

                if let one = Square.index(file: f, rank: r + dir), board[one] == nil {
                    addPawnMove(one)
                    if r == startRank, let two = Square.index(file: f, rank: r + 2 * dir), board[two] == nil {
                        moves.append(Move(sq, two))
                    }
                }
                for df in [-1, 1] {
                    guard let t = Square.index(file: f + df, rank: r + dir) else { continue }
                    if let target = board[t] {
                        if target.color == them { addPawnMove(t) }
                    } else if t == enPassant {
                        moves.append(Move(sq, t))
                    }
                }

            case .knight:
                addSteps(Self.knightOffsets)

            case .bishop:
                addSlides(Self.bishopDirections)

            case .rook:
                addSlides(Self.rookDirections)

            case .queen:
                addSlides(Self.rookDirections)
                addSlides(Self.bishopDirections)

            case .king:
                addSteps(Self.kingOffsets)
                let home = us == .white ? 4 : 60
                if sq == home && !isAttacked(home, by: them) {
                    let rook = Piece(type: .rook, color: us)
                    let kingside = us == .white ? castling.whiteKingside : castling.blackKingside
                    let queenside = us == .white ? castling.whiteQueenside : castling.blackQueenside
                    if kingside, board[home + 1] == nil, board[home + 2] == nil, board[home + 3] == rook,
                       !isAttacked(home + 1, by: them), !isAttacked(home + 2, by: them) {
                        moves.append(Move(home, home + 2))
                    }
                    if queenside, board[home - 1] == nil, board[home - 2] == nil, board[home - 3] == nil,
                       board[home - 4] == rook,
                       !isAttacked(home - 1, by: them), !isAttacked(home - 2, by: them) {
                        moves.append(Move(home, home - 2))
                    }
                }
            }
        }
        return moves
    }

    func legalMoves() -> [Move] {
        let us = sideToMove
        return pseudoLegalMoves().filter { !applying($0).inCheck(us) }
    }

    func applying(_ move: Move) -> Position {
        var next = self
        guard let piece = board[move.from] else { return next }
        let us = piece.color
        var captured = board[move.to]

        if piece.type == .pawn, move.to == enPassant, captured == nil,
           Square.file(move.from) != Square.file(move.to) {
            let capturedSquare = move.to - (us == .white ? 8 : -8)
            captured = next.board[capturedSquare]
            next.board[capturedSquare] = nil
        }

        next.board[move.to] = move.promotion.map { Piece(type: $0, color: us) } ?? piece
        next.board[move.from] = nil

        if piece.type == .king {
            if move.to - move.from == 2 {
                next.board[move.from + 1] = next.board[move.from + 3]
                next.board[move.from + 3] = nil
            } else if move.from - move.to == 2 {
                next.board[move.from - 1] = next.board[move.from - 4]
                next.board[move.from - 4] = nil
            }
            if us == .white {
                next.castling.whiteKingside = false
                next.castling.whiteQueenside = false
            } else {
                next.castling.blackKingside = false
                next.castling.blackQueenside = false
            }
        }

        for s in [move.from, move.to] {
            switch s {
            case 0: next.castling.whiteQueenside = false
            case 7: next.castling.whiteKingside = false
            case 56: next.castling.blackQueenside = false
            case 63: next.castling.blackKingside = false
            default: break
            }
        }

        next.enPassant = (piece.type == .pawn && abs(move.to - move.from) == 16) ? (move.from + move.to) / 2 : nil
        next.halfmoveClock = (piece.type == .pawn || captured != nil) ? 0 : halfmoveClock + 1
        if us == .black { next.fullmoveNumber += 1 }
        next.sideToMove = us.opposite
        return next
    }

    var hasInsufficientMaterial: Bool {
        var minors: [(type: PieceType, square: Int)] = []
        for sq in 0..<64 {
            guard let p = board[sq], p.type != .king else { continue }
            if p.type == .pawn || p.type == .rook || p.type == .queen { return false }
            minors.append((p.type, sq))
        }
        if minors.count <= 1 { return true }
        if minors.allSatisfy({ $0.type == .bishop }) {
            return Set(minors.map { Square.isLight($0.square) }).count == 1
        }
        return false
    }

    // MARK: Notation

    func san(for move: Move) -> String {
        guard let piece = board[move.from] else { return move.uci }
        var text: String

        if piece.type == .king && abs(move.to - move.from) == 2 {
            text = move.to > move.from ? "O-O" : "O-O-O"
        } else {
            let isCapture = board[move.to] != nil ||
                (piece.type == .pawn && move.to == enPassant && Square.file(move.from) != Square.file(move.to))
            text = piece.type.sanLetter

            if piece.type == .pawn {
                if isCapture { text += String(Square.name(move.from).prefix(1)) }
            } else {
                let rivals = legalMoves().filter {
                    $0.to == move.to && $0.from != move.from && board[$0.from] == piece
                }
                if !rivals.isEmpty {
                    let name = Square.name(move.from)
                    let sameFile = rivals.contains { Square.file($0.from) == Square.file(move.from) }
                    let sameRank = rivals.contains { Square.rank($0.from) == Square.rank(move.from) }
                    if !sameFile {
                        text += String(name.prefix(1))
                    } else if !sameRank {
                        text += String(name.suffix(1))
                    } else {
                        text += name
                    }
                }
            }
            if isCapture { text += "x" }
            text += Square.name(move.to)
            if let promotion = move.promotion { text += "=" + promotion.sanLetter }
        }

        let after = applying(move)
        if after.inCheck(after.sideToMove) {
            text += after.legalMoves().isEmpty ? "#" : "+"
        }
        return text
    }
}

// MARK: - Game

enum GameResult: Equatable {
    case ongoing
    case checkmate(winner: PieceColor)
    case stalemate
    case insufficientMaterial
    case fiftyMoveRule
    case threefoldRepetition
    case resignation(winner: PieceColor)
    case agreedDraw
    case timeout(winner: PieceColor)
    /// The other player deliberately left a nearby game.
    case abandoned(winner: PieceColor)
    /// Flag fell, but the opponent has no mating material.
    case timeoutDraw

    var isOver: Bool { self != .ongoing }

    var winner: PieceColor? {
        switch self {
        case .checkmate(let w), .resignation(let w), .timeout(let w), .abandoned(let w): return w
        default: return nil
        }
    }

    var description: String {
        switch self {
        case .ongoing: return "진행 중"
        case .checkmate(let w): return "체크메이트 · \(w.koreanName) 승리"
        case .stalemate: return "스테일메이트 · 무승부"
        case .insufficientMaterial: return "기물 부족 · 무승부"
        case .fiftyMoveRule: return "50수 규칙 · 무승부"
        case .threefoldRepetition: return "3회 동형 반복 · 무승부"
        case .resignation(let w): return "\(w.opposite.koreanName) 기권 · \(w.koreanName) 승리"
        case .agreedDraw: return "합의 무승부"
        case .timeout(let w): return "시간 초과 · \(w.koreanName) 승리"
        case .timeoutDraw: return "시간 초과 · 기물 부족 무승부"
        case .abandoned(let w): return "\(w.opposite.koreanName) 대국 나감 · \(w.koreanName) 승리"
        }
    }
}

extension Position {
    private static let startingCounts: [PieceType: Int] = [.pawn: 8, .knight: 2, .bishop: 2, .rook: 2, .queen: 1]
    private static let values: [PieceType: Int] = [.pawn: 1, .knight: 3, .bishop: 3, .rook: 5, .queen: 9, .king: 0]

    func count(_ type: PieceType, _ color: PieceColor) -> Int {
        let target = Piece(type: type, color: color)
        return board.reduce(0) { $0 + ($1 == target ? 1 : 0) }
    }

    /// Opponent pieces that `color` has captured, weakest first.
    func captured(by color: PieceColor) -> [PieceType] {
        var result: [PieceType] = []
        for type in [PieceType.pawn, .knight, .bishop, .rook, .queen] {
            let missing = max(0, Self.startingCounts[type]! - count(type, color.opposite))
            result += Array(repeating: type, count: missing)
        }
        return result
    }

    /// Whether `color` could still deliver checkmate (used when the opponent runs out of time).
    func hasMatingMaterial(_ color: PieceColor) -> Bool {
        var minors = 0
        for piece in board.compactMap({ $0 }) where piece.color == color {
            switch piece.type {
            case .pawn, .rook, .queen: return true
            case .knight, .bishop: minors += 1
            case .king: break
            }
        }
        return minors >= 2
    }

    func material(_ color: PieceColor) -> Int {
        board.reduce(0) { total, piece in
            guard let piece, piece.color == color else { return total }
            return total + Self.values[piece.type]!
        }
    }
}

struct ChessGame {
    private(set) var position: Position
    /// Every position of the game, starting with the initial one (positions[ply]).
    private(set) var positions: [Position]
    /// Stable identity of the piece on each square, per ply (pieceIDs[ply][square]); used to animate moves.
    private(set) var pieceIDs: [[Int?]]
    /// Legal moves in the current position, computed once per move.
    private(set) var legalMoves: [Move]
    private(set) var moves: [Move] = []
    private(set) var sanMoves: [String] = []
    private(set) var result: GameResult = .ongoing
    private var repetitionCounts: [String: Int]

    init(position: Position = .start) {
        self.position = position
        positions = [position]
        pieceIDs = [(0..<64).map { position[$0] == nil ? nil : $0 }]
        legalMoves = position.legalMoves()
        repetitionCounts = [position.repetitionKey: 1]
        result = Self.evaluate(position, legal: legalMoves, repetitions: 1)
    }

    /// Rebuilds a game from stored UCI moves (stops at the first move that doesn't apply).
    init(replaying uciMoves: [String]) {
        self.init()
        for uci in uciMoves {
            guard let move = Move(uci: uci), play(move) else { break }
        }
    }

    var ply: Int { moves.count }
    var lastMove: Move? { moves.last }

    func legalMoves(from square: Int) -> [Move] {
        guard !result.isOver else { return [] }
        return legalMoves.filter { $0.from == square }
    }

    @discardableResult
    mutating func play(_ move: Move) -> Bool {
        guard !result.isOver, legalMoves.contains(move) else { return false }
        let notation = position.san(for: move)
        pieceIDs.append(Self.movingIDs(pieceIDs[pieceIDs.count - 1], in: position, move: move))
        position = position.applying(move)
        positions.append(position)
        legalMoves = position.legalMoves()
        moves.append(move)
        sanMoves.append(notation)
        let key = position.repetitionKey
        let count = (repetitionCounts[key] ?? 0) + 1
        repetitionCounts[key] = count
        result = Self.evaluate(position, legal: legalMoves, repetitions: count)
        return true
    }

    /// Carries piece identities across a move (captures drop out, castling moves the rook too).
    private static func movingIDs(_ before: [Int?], in position: Position, move: Move) -> [Int?] {
        var ids = before
        guard let piece = position[move.from] else { return ids }
        if piece.type == .pawn, move.to == position.enPassant, position[move.to] == nil,
           Square.file(move.from) != Square.file(move.to) {
            ids[move.to - (piece.color == .white ? 8 : -8)] = nil
        }
        ids[move.to] = ids[move.from]
        ids[move.from] = nil
        if piece.type == .king {
            if move.to - move.from == 2 {
                ids[move.from + 1] = ids[move.from + 3]
                ids[move.from + 3] = nil
            } else if move.from - move.to == 2 {
                ids[move.from - 1] = ids[move.from - 4]
                ids[move.from - 4] = nil
            }
        }
        return ids
    }

    mutating func resign(_ color: PieceColor) {
        guard !result.isOver else { return }
        result = .resignation(winner: color.opposite)
    }

    /// The same game with the last move taken back.
    func withoutLastMove() -> ChessGame {
        ChessGame(replaying: moves.dropLast().map(\.uci))
    }

    /// `color` ran out of time.
    mutating func flag(_ color: PieceColor) {
        guard !result.isOver else { return }
        result = position.hasMatingMaterial(color.opposite) ? .timeout(winner: color.opposite) : .timeoutDraw
    }

    /// `color` left the game on purpose: counted as a loss.
    mutating func abandon(_ color: PieceColor) {
        guard !result.isOver else { return }
        result = .abandoned(winner: color.opposite)
    }

    mutating func agreeDraw() {
        guard !result.isOver else { return }
        result = .agreedDraw
    }

    private static func evaluate(_ position: Position, legal: [Move], repetitions: Int) -> GameResult {
        if legal.isEmpty {
            return position.inCheck(position.sideToMove) ? .checkmate(winner: position.sideToMove.opposite) : .stalemate
        }
        if position.hasInsufficientMaterial { return .insufficientMaterial }
        if position.halfmoveClock >= 100 { return .fiftyMoveRule }
        if repetitions >= 3 { return .threefoldRepetition }
        return .ongoing
    }
}
