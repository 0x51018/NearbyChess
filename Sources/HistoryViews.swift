import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var store: GameStore
    @ObservedObject var known: KnownPlayers
    @State private var tab: Tab = ProcessInfo.processInfo.arguments.contains("-opponents") ? .opponents : .games
    /// Opponent key the game list is filtered to.
    @State private var filter: String?

    enum Tab: String, CaseIterable { case games = "대국", opponents = "상대별" }

    private var records: [GameRecord] { store.records.map { $0.resolvingNames(known) } }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "대국 기록") { model.backToMenu() }
            if store.records.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(Theme.mutedText)
                    Text("아직 저장된 대국이 없습니다").font(.headline).foregroundStyle(Theme.text)
                    Text("대국이 끝나거나 중간에 나가면 자동으로 저장됩니다.")
                        .font(.footnote).foregroundStyle(Theme.mutedText)
                }
                Spacer()
            } else {
                Picker("보기", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
                .frame(maxWidth: 640)
                switch tab {
                case .games: gameList
                case .opponents: opponentList
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var gameList: some View {
        let shown = filter.map { key in records.filter { $0.opponentKey == key } } ?? records
        return List {
            if let filter, let name = shown.first?.opponentName {
                Button { self.filter = nil } label: {
                    HStack {
                        Label("상대: \(name)", systemImage: "line.3.horizontal.decrease.circle.fill")
                            .foregroundStyle(Theme.green)
                        Spacer()
                        Text("전체 보기").font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                }
                .listRowBackground(Theme.surface)
                .id(filter)
            }
            ForEach(shown) { record in
                Button { model.reviewing = record } label: { HistoryRow(record: record) }
                    .listRowBackground(Theme.surface)
            }
            .onDelete { offsets in
                offsets.map { shown[$0].id }.forEach(store.delete)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 640)
    }

    private var opponentList: some View {
        let summaries = OpponentSummary.make(from: records)
        return List {
            if summaries.isEmpty {
                Text("근처 대국이나 Stockfish 대국을 두면 상대별 전적이 표시됩니다.")
                    .font(.footnote).foregroundStyle(Theme.mutedText)
                    .listRowBackground(Theme.surface)
            }
            ForEach(summaries) { summary in
                Button {
                    filter = summary.id
                    tab = .games
                } label: {
                    OpponentRow(summary: summary, known: known)
                }
                .listRowBackground(Theme.surface)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 640)
    }
}

/// Win/draw/loss tally against one opponent.
struct OpponentSummary: Identifiable {
    let id: String
    let name: String
    let isComputer: Bool
    let deviceID: String?
    var wins = 0, draws = 0, losses = 0, unfinished = 0
    var lastDate: Date

    var games: Int { wins + draws + losses + unfinished }

    static func make(from records: [GameRecord]) -> [OpponentSummary] {
        var byKey: [String: OpponentSummary] = [:]
        for record in records {
            guard let key = record.opponentKey else { continue }
            var summary = byKey[key] ?? OpponentSummary(id: key, name: record.opponentName ?? "상대",
                                                        isComputer: record.mode == .computer,
                                                        deviceID: record.opponentDeviceID, lastDate: record.date)
            switch record.badge {
            case .win: summary.wins += 1
            case .loss: summary.losses += 1
            case .draw: summary.draws += 1
            default: summary.unfinished += 1
            }
            summary.lastDate = max(summary.lastDate, record.date)
            byKey[key] = summary
        }
        return byKey.values.sorted { $0.lastDate > $1.lastDate }
    }
}

struct OpponentRow: View {
    let summary: OpponentSummary
    @ObservedObject var known: KnownPlayers

    var body: some View {
        let former = summary.deviceID.flatMap { known.players[$0]?.previousNames } ?? []
        HStack(spacing: 12) {
            if summary.isComputer {
                RoundedRectangle(cornerRadius: 8).fill(Theme.raised).frame(width: 40, height: 40)
                    .overlay(Image(systemName: "cpu").foregroundStyle(Theme.green))
            } else {
                Avatar(name: summary.name, color: .black, size: 40)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(summary.name).font(.headline).foregroundStyle(Theme.text)
                Text(former.isEmpty ? "\(summary.games)판" : "\(summary.games)판 · 이전 이름: \(former.joined(separator: ", "))")
                    .font(.caption).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 6) {
                tally(summary.wins, "승", Theme.green)
                tally(summary.draws, "무", Color(hex: 0x7A7876))
                tally(summary.losses, "패", Theme.red)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.mutedText)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func tally(_ count: Int, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 1) {
            Text("\(count)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(color)
            Text(label).font(.caption2).foregroundStyle(Theme.mutedText)
        }
        .frame(width: 26)
    }
}

struct HistoryRow: View {
    let record: GameRecord

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 HH:mm"
        return f
    }()

    var body: some View {
        HStack(spacing: 12) {
            ResultBadge(badge: record.badge)
            VStack(alignment: .leading, spacing: 3) {
                Text(record.title).font(.headline).foregroundStyle(Theme.text)
                Text([Self.dateFormatter.string(from: record.date), record.timeControl, "\(record.fullMoves)수", record.resultText]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer()
            if record.whiteChances != nil {
                Image(systemName: "chart.xyaxis.line").foregroundStyle(Theme.green)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Theme.mutedText)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct ResultBadge: View {
    let badge: GameRecord.Badge

    var body: some View {
        let (text, fill, ink): (String, Color, Color) = {
            switch badge {
            case .win: return ("승", Theme.green, .white)
            case .loss: return ("패", Theme.red, .white)
            case .draw: return ("무", Color(hex: 0x7A7876), .white)
            case .whiteWin: return ("백", Color(hex: 0xE8E6E3), Theme.background)
            case .blackWin: return ("흑", Color(hex: 0x1C1B19), .white)
            case .unfinished: return ("–", Theme.raised, Theme.secondaryText)
            }
        }()
        RoundedRectangle(cornerRadius: 8)
            .fill(fill)
            .frame(width: 40, height: 40)
            .overlay(Text(text).font(.subheadline.weight(.bold)).foregroundStyle(ink))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08)))
    }
}

// MARK: - Review

private enum ReviewLayout {
    static let topBar: CGFloat = 44
    static let strip: CGFloat = 36
    static let playerBar: CGFloat = 54
    static let chart: CGFloat = 150
    static let toolbar: CGFloat = 62
    static let sidePanel: CGFloat = 340
}

struct ReviewView: View {
    @StateObject private var vm: ReviewViewModel
    let onClose: () -> Void

    init(record: GameRecord, store: GameStore, onClose: @escaping () -> Void) {
        _vm = StateObject(wrappedValue: ReviewViewModel(record: record, store: store))
        self.onClose = onClose
    }

    private var bottomColor: PieceColor { vm.flipped ? .black : .white }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height * 1.15 {
                landscape(geo.size)
            } else {
                portrait(geo.size)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-autoanalyze") { vm.analyze() }
        }
        .onChange(of: vm.ply) { old, new in
            if new == old + 1 { Feedback.shared.step(san: vm.record.san[new - 1]) }
        }
    }

    private func portrait(_ size: CGSize) -> some View {
        let fixed = ReviewLayout.topBar + ReviewLayout.strip + 2 * ReviewLayout.playerBar
            + ReviewLayout.chart + ReviewLayout.toolbar
        let board = max(0, min(size.width, size.height - fixed))
        return VStack(spacing: 0) {
            TopBar(title: vm.record.title, icon: "xmark", action: onClose)
            MoveStrip(san: vm.record.san, current: vm.ply, onSelect: vm.show)
            bar(bottomColor.opposite).frame(width: board)
            boardView(board)
            bar(bottomColor).frame(width: board)
            ChancePanel(vm: vm).frame(height: ReviewLayout.chart)
            Spacer(minLength: 0)
            toolbar
        }
    }

    private func landscape(_ size: CGSize) -> some View {
        let board = max(0, min(size.height - 2 * ReviewLayout.playerBar - 16,
                               size.width - ReviewLayout.sidePanel - 48))
        return HStack(spacing: 24) {
            VStack(spacing: 0) {
                bar(bottomColor.opposite)
                boardView(board)
                bar(bottomColor)
            }
            .frame(width: board)
            VStack(spacing: 0) {
                TopBar(title: vm.record.title, icon: "xmark", action: onClose)
                ChancePanel(vm: vm).frame(height: 190)
                Divider().overlay(Theme.raised)
                MoveTable(san: vm.record.san, current: vm.ply, onSelect: vm.show)
                    .frame(maxHeight: .infinity)
                toolbar
            }
            .frame(width: ReviewLayout.sidePanel)
            .frame(maxHeight: board + 2 * ReviewLayout.playerBar)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func bar(_ color: PieceColor) -> some View {
        PlayerBar(name: vm.record.name(of: color), color: color, position: vm.position,
                  inCheck: vm.checkSquare != nil && vm.position.sideToMove == color)
    }

    private func boardView(_ size: CGFloat) -> some View {
        BoardView(position: vm.position, pieceIDs: vm.pieceIDs, flipped: vm.flipped,
                  lastMove: vm.lastMove, checkSquare: vm.checkSquare, size: size)
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            ToolbarButton(icon: "backward.end.fill", label: "처음", disabled: vm.ply == 0) { vm.show(ply: 0) }
            ToolbarButton(icon: "chevron.left", label: "이전", disabled: vm.ply == 0) { vm.show(ply: vm.ply - 1) }
            ToolbarButton(icon: "chevron.right", label: "다음", disabled: vm.ply == vm.game.ply) { vm.show(ply: vm.ply + 1) }
            ToolbarButton(icon: "forward.end.fill", label: "마지막", disabled: vm.ply == vm.game.ply) { vm.show(ply: vm.game.ply) }
        }
        .frame(height: ReviewLayout.toolbar)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }
}

struct ChancePanel: View {
    @ObservedObject var vm: ReviewViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("승률 변화").font(.headline).foregroundStyle(Theme.text)
                Spacer()
                if let chances = vm.chances, vm.ply < chances.count {
                    let white = Int((chances[vm.ply] * 100).rounded())
                    Text("백 \(white)% · 흑 \(100 - white)%")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            if let chances = vm.chances {
                WinChanceGraph(chances: chances, ply: vm.ply, onSelect: vm.show)
            } else if vm.analyzing {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: vm.progress).tint(Theme.green)
                    Text("Stockfish로 분석하는 중… \(Int(vm.progress * 100))%")
                        .font(.caption).foregroundStyle(Theme.secondaryText)
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 6) {
                    Button { vm.analyze() } label: {
                        Label("Stockfish로 분석", systemImage: "cpu")
                    }
                    .buttonStyle(ChunkyButtonStyle(height: 46))
                    Text(vm.failed ? "분석하지 못했습니다. 다시 시도해 주세요."
                                   : "기기 안에서 실행됩니다 · 약 \(Int(Double(vm.game.positions.count) * 0.28) + 3)초")
                        .font(.caption)
                        .foregroundStyle(vm.failed ? Theme.red : Theme.mutedText)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

/// White's expected score over the game: the light area is White's share, the dark area Black's.
struct WinChanceGraph: View {
    let chances: [Double]
    let ply: Int
    let onSelect: (Int) -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let steps = max(chances.count - 1, 1)
            let x = { (i: Int) in w * CGFloat(i) / CGFloat(steps) }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color(hex: 0x403D39))
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h))
                    for (i, c) in chances.enumerated() {
                        p.addLine(to: CGPoint(x: x(i), y: h * (1 - CGFloat(c))))
                    }
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.closeSubpath()
                }
                .fill(Color(hex: 0xF2F1EF))
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h / 2))
                    p.addLine(to: CGPoint(x: w, y: h / 2))
                }
                .stroke(Theme.mutedText.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                Rectangle()
                    .fill(Theme.green)
                    .frame(width: 2, height: h)
                    .offset(x: x(min(ply, chances.count - 1)) - 1)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let i = Int((value.location.x / max(w, 1) * CGFloat(steps)).rounded())
                onSelect(max(0, min(i, chances.count - 1)))
            })
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
