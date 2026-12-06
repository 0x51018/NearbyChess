import Foundation

/// A finished (or abandoned) game kept on the device.
struct GameRecord: Codable, Identifiable, Hashable {
    enum Mode: String, Codable { case local, online, computer }
    enum Outcome: String, Codable { case whiteWin, blackWin, draw, unfinished }

    var id: UUID
    var date: Date
    var mode: Mode
    var myName: String
    var opponentName: String?
    var myColor: PieceColor?
    var moves: [String]
    var san: [String]
    var outcome: Outcome
    var resultText: String
    /// White's expected score (0...1) for each position, index 0 = start. Filled by Stockfish analysis.
    var whiteChances: [Double]?
    /// e.g. "3분 | 2"; nil for untimed games.
    var timeControl: String? = nil
    /// Nearby opponent's persistent device ID, so renamed players are still recognised.
    var opponentDeviceID: String? = nil
    /// Display only: the opponent's name at the time, when it differs from their current name.
    var formerOpponentName: String? = nil

    /// Copy with the opponent shown under their latest known nickname.
    func resolvingNames(_ known: KnownPlayers) -> GameRecord {
        guard mode == .online, let latest = known.name(for: opponentDeviceID), latest != opponentName else { return self }
        var copy = self
        copy.formerOpponentName = opponentName
        copy.opponentName = latest
        return copy
    }

    /// Groups games by opponent: device ID when known, otherwise the name.
    var opponentKey: String? {
        switch mode {
        case .local: return nil
        case .computer: return "sf:\(opponentName ?? "")"
        case .online: return opponentDeviceID.map { "id:\($0)" } ?? "name:\(opponentName ?? "")"
        }
    }

    var title: String {
        guard mode != .local else { return "2인 대국" }
        let base = "vs \(opponentName ?? "상대")"
        return formerOpponentName.map { "\(base) (당시: \($0))" } ?? base
    }

    func name(of color: PieceColor) -> String {
        guard mode != .local, let myColor else { return color.koreanName }
        return color == myColor ? myName : (opponentName ?? "상대")
    }

    enum Badge { case win, loss, draw, whiteWin, blackWin, unfinished }

    var badge: Badge {
        switch outcome {
        case .unfinished: return .unfinished
        case .draw: return .draw
        case .whiteWin, .blackWin:
            let winner: PieceColor = outcome == .whiteWin ? .white : .black
            if mode != .local, let myColor { return winner == myColor ? .win : .loss }
            return winner == .white ? .whiteWin : .blackWin
        }
    }

    var fullMoves: Int { (moves.count + 1) / 2 }
}

/// Persists game records as JSON in Application Support.
final class GameStore: ObservableObject {
    @Published private(set) var records: [GameRecord] = []
    private let fileURL: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("games.json")
        load()
    }

    func record(_ id: UUID) -> GameRecord? { records.first { $0.id == id } }

    func upsert(_ record: GameRecord) {
        var record = record
        if let i = records.firstIndex(where: { $0.id == record.id }) {
            if record.whiteChances == nil, records[i].moves == record.moves {
                record.whiteChances = records[i].whiteChances
            }
            records[i] = record
        } else {
            records.insert(record, at: 0)
        }
        save()
    }

    func setChances(_ chances: [Double], for id: UUID) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        records[i].whiteChances = chances
        save()
    }

    func delete(_ id: UUID) {
        records.removeAll { $0.id == id }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        records = ((try? decoder.decode([GameRecord].self, from: data)) ?? []).sorted { $0.date > $1.date }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(records) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
