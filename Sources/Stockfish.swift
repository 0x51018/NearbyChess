import Foundation

/// On-device Stockfish used to chart how each side's winning chances move over a game.
final class Stockfish {
    static let shared = Stockfish()

    private let queue = DispatchQueue(label: "stockfish.analysis", qos: .userInitiated)
    private let lock = NSLock()
    private var lines: [String] = []
    private let available = DispatchSemaphore(value: 0)
    private var ready = false

    fileprivate func receive(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
        available.signal()
    }

    private func nextLine(timeout: TimeInterval) -> String? {
        guard available.wait(timeout: .now() + timeout) == .success else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return lines.isEmpty ? nil : lines.removeFirst()
    }

    private func send(_ command: String) { sf_send(command) }

    private func waitFor(_ prefix: String, timeout: TimeInterval) -> Bool {
        while let line = nextLine(timeout: timeout) {
            if line.hasPrefix(prefix) { return true }
        }
        return false
    }

    /// Runs on `queue`.
    private func startIfNeeded() -> Bool {
        if ready { return true }
        guard let net = Bundle.main.path(forResource: "nn-1c0000000000", ofType: "nnue") else { return false }
        let directory = (net as NSString).deletingLastPathComponent
        sf_start(directory) { line in
            guard let line else { return }
            Stockfish.shared.receive(String(cString: line))
        }
        send("uci")
        guard waitFor("uciok", timeout: 30) else { return false }
        let threads = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 1))
        send("setoption name Threads value \(threads)")
        send("setoption name Hash value 64")
        send("setoption name UCI_ShowWDL value true")
        send("isready")
        guard waitFor("readyok", timeout: 60) else { return false }
        ready = true
        return true
    }

    /// Expected score (0...1) for the side to move, or nil on failure.
    private func evaluate(fen: String, movetime: Int) -> Double? {
        send("position fen \(fen)")
        send("go movetime \(movetime)")
        var score: Double?
        while let line = nextLine(timeout: 15) {
            if line.hasPrefix("bestmove") { return score }
            if line.hasPrefix("info"), let s = Self.parseScore(line) { score = s }
        }
        return nil
    }

    static func parseScore(_ line: String) -> Double? {
        let tokens = line.split(separator: " ")
        if let i = tokens.firstIndex(of: "wdl"), i + 3 < tokens.count,
           let w = Double(tokens[i + 1]), let d = Double(tokens[i + 2]), let l = Double(tokens[i + 3]),
           w + d + l > 0 {
            return (w + d / 2) / (w + d + l)
        }
        if let i = tokens.firstIndex(of: "score"), i + 2 < tokens.count, let value = Double(tokens[i + 2]) {
            if tokens[i + 1] == "mate" { return value > 0 ? 1 : 0 }
            if tokens[i + 1] == "cp" { return 1 / (1 + exp(-0.00368208 * value)) }
        }
        return nil
    }

    /// Analyses every position and returns White's expected score for each, on the main queue.
    func analyze(positions: [Position], movetime: Int = 250,
                 progress: @escaping (Double) -> Void,
                 completion: @escaping ([Double]?) -> Void) {
        queue.async {
            guard self.startIfNeeded() else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.send("setoption name Skill Level value 20")
            self.send("ucinewgame")
            self.send("isready")
            _ = self.waitFor("readyok", timeout: 30)

            var chances: [Double] = []
            for (i, position) in positions.enumerated() {
                let side = position.sideToMove
                let whiteScore: Double
                if position.legalMoves().isEmpty {
                    whiteScore = position.inCheck(side) ? (side == .white ? 0 : 1) : 0.5
                } else if let s = self.evaluate(fen: position.fen, movetime: movetime) {
                    whiteScore = side == .white ? s : 1 - s
                } else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }
                chances.append(whiteScore)
                let fraction = Double(i + 1) / Double(positions.count)
                DispatchQueue.main.async { progress(fraction) }
            }
            DispatchQueue.main.async { completion(chances) }
        }
    }

    /// Picks a move at the given strength (for playing against the computer), on the main queue.
    func bestMove(fen: String, level: ComputerLevel, maxMovetime: Int? = nil, completion: @escaping (Move?) -> Void) {
        queue.async {
            guard self.startIfNeeded() else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.send("setoption name Skill Level value \(level.skill)")
            self.send("position fen \(fen)")
            if let depth = level.depth, maxMovetime == nil {
                self.send("go depth \(depth)")
            } else if let depth = level.depth, let cap = maxMovetime {
                self.send("go depth \(depth) movetime \(cap)")
            } else {
                self.send("go movetime \(min(level.movetime, maxMovetime ?? level.movetime))")
            }
            var move: Move?
            while let line = self.nextLine(timeout: 20) {
                if line.hasPrefix("bestmove") {
                    let tokens = line.split(separator: " ")
                    if tokens.count > 1 { move = Move(uci: String(tokens[1])) }
                    break
                }
            }
            DispatchQueue.main.async { completion(move) }
        }
    }
}

/// Playing strength presets: Stockfish skill level plus a search limit.
struct ComputerLevel: Equatable {
    let number: Int
    let name: String
    let skill: Int
    let depth: Int?
    let movetime: Int

    static let all: [ComputerLevel] = [
        ComputerLevel(number: 1, name: "입문", skill: 0, depth: 1, movetime: 0),
        ComputerLevel(number: 2, name: "초급", skill: 2, depth: 2, movetime: 0),
        ComputerLevel(number: 3, name: "초중급", skill: 5, depth: 4, movetime: 0),
        ComputerLevel(number: 4, name: "중급", skill: 8, depth: 6, movetime: 0),
        ComputerLevel(number: 5, name: "중상급", skill: 11, depth: 8, movetime: 0),
        ComputerLevel(number: 6, name: "상급", skill: 14, depth: 10, movetime: 0),
        ComputerLevel(number: 7, name: "고수", skill: 17, depth: nil, movetime: 500),
        ComputerLevel(number: 8, name: "최강", skill: 20, depth: nil, movetime: 1000),
    ]

    static func level(_ number: Int) -> ComputerLevel {
        all[max(1, min(number, all.count)) - 1]
    }

    var opponentName: String { "Stockfish Lv.\(number)" }

    var detail: String {
        let limit = depth.map { "탐색 깊이 \($0)" } ?? "수당 \(Double(movetime) / 1000)초"
        return "실력 \(skill)/20 · \(limit)"
    }
}
