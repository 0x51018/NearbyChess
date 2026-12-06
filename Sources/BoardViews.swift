import SwiftUI

enum DropResult { case moved, pending, rejected }

/// What a board does with touches. Read-only boards (review) pass nil.
struct BoardInteraction {
    var tap: (Int) -> Void
    var canDrag: (Int) -> Bool
    var beginDrag: (Int) -> Void
    var drop: (_ from: Int, _ to: Int) -> DropResult
}

/// How fast pieces slide; chosen in Settings.
enum MoveSpeed: String, CaseIterable, Identifiable {
    case fast, normal, slow, off
    var id: Self { self }
    static let storageKey = "moveSpeed"

    var label: String {
        switch self {
        case .fast: return "빠름"
        case .normal: return "보통"
        case .slow: return "느림"
        case .off: return "끔"
        }
    }

    var duration: Double {
        switch self {
        case .fast: return 0.08
        case .normal: return 0.12
        case .slow: return 0.2
        case .off: return 0
        }
    }

    /// Quick start, firm stop: the piece gets most of the way at once and settles without drifting.
    var animation: Animation? {
        duration > 0 ? .timingCurve(0.2, 0.8, 0.25, 1, duration: duration) : nil
    }
}

private struct PlacedPiece: Identifiable {
    let id: Int
    let piece: Piece
    let square: Int
}

/// Fixed-size chess board with animated pieces, tap-tap and drag input.
/// The parent decides the size, so nothing inside can resize it.
struct BoardView: View {
    let position: Position
    let pieceIDs: [Int?]
    var flipped = false
    var lastMove: Move?
    var selected: Int?
    var targets: Set<Int> = []
    var checkSquare: Int?
    let size: CGFloat
    var interaction: BoardInteraction?
    /// Face-to-face play: black pieces are drawn upside down for the player across the table.
    var rotateBlackPieces = false

    @AppStorage(MoveSpeed.storageKey) private var moveSpeed: MoveSpeed = .normal
    @State private var dragFrom: Int?
    @State private var dragPoint: CGPoint = .zero
    /// Piece that was just dropped by hand: it must not slide again from its old square.
    @State private var snapID: Int?

    private var cell: CGFloat { size / 8 }

    var body: some View {
        let hover = dragFrom != nil ? square(at: dragPoint) : nil
        ZStack(alignment: .topLeading) {
            squares
            pieces
            markers(hover: hover)
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { location in
            guard let interaction, let sq = square(at: location) else { return }
            interaction.tap(sq)
        }
        .gesture(dragGesture)
        .onChange(of: pieceIDs) { _, _ in snapID = nil }
    }

    // MARK: Layers

    private var squares: some View {
        VStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { col in
                        let sq = flipped ? row * 8 + (7 - col) : (7 - row) * 8 + col
                        SquareBackground(square: sq,
                                         highlighted: sq == selected || sq == lastMove?.from || sq == lastMove?.to,
                                         isCheck: sq == checkSquare,
                                         showRank: col == 0,
                                         showFile: row == 7,
                                         size: cell)
                    }
                }
            }
        }
    }

    private var pieces: some View {
        ZStack {
            ForEach(placedPieces) { item in
                let dragging = item.square == dragFrom
                PieceView(piece: item.piece, size: cell * 0.76)
                    .rotationEffect(.degrees(rotateBlackPieces && item.piece.color == .black ? 180 : 0))
                    .scaleEffect(dragging ? 1.15 : 1)
                    .shadow(color: .black.opacity(dragging ? 0.35 : 0), radius: 6, y: 4)
                    .position(dragging ? dragPoint : center(of: item.square))
                    // The piece that just moved is drawn above the one it captures.
                    .zIndex(dragging ? 3 : (item.square == lastMove?.to ? 2 : 1))
                    .transaction { t in
                        if dragging || item.id == snapID { t.animation = nil }
                    }
                    .transition(captureTransition)
            }
        }
        .frame(width: size, height: size)
        .animation(moveSpeed.animation, value: pieceIDs)
        .allowsHitTesting(false)
    }

    private func markers(hover: Int?) -> some View {
        ZStack {
            ForEach(Array(targets), id: \.self) { sq in
                Group {
                    if position[sq] == nil {
                        Circle().fill(Theme.moveHint).frame(width: cell * 0.32, height: cell * 0.32)
                    } else {
                        Circle().strokeBorder(Theme.moveHint, lineWidth: cell * 0.09)
                            .frame(width: cell, height: cell)
                    }
                }
                .position(center(of: sq))
            }
            if let hover, targets.contains(hover) {
                Rectangle()
                    .strokeBorder(Color.white.opacity(0.75), lineWidth: cell * 0.06)
                    .frame(width: cell, height: cell)
                    .position(center(of: hover))
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }

    /// A captured piece stays until the capturing piece lands on it, then vanishes at once.
    private var captureTransition: AnyTransition {
        let duration = moveSpeed.duration
        return .asymmetric(insertion: .opacity,
                           removal: .opacity.animation(.linear(duration: 0.01).delay(duration * 0.85)))
    }

    // MARK: Drag

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                guard let interaction else { return }
                if dragFrom == nil {
                    guard let sq = square(at: value.startLocation), interaction.canDrag(sq) else { return }
                    snapID = nil
                    dragFrom = sq
                    interaction.beginDrag(sq)
                }
                dragPoint = value.location
            }
            .onEnded { value in
                guard let from = dragFrom, let interaction else { return }
                let movingID = pieceIDs[from]
                let result = square(at: value.location).map { interaction.drop(from, $0) } ?? .rejected
                if result == .moved {
                    snapID = movingID
                    dragFrom = nil
                } else {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { dragFrom = nil }
                }
            }
    }

    // MARK: Geometry

    private var placedPieces: [PlacedPiece] {
        (0..<64).compactMap { sq in
            guard let piece = position[sq] else { return nil }
            return PlacedPiece(id: pieceIDs[sq] ?? 1000 + sq, piece: piece, square: sq)
        }
    }

    private func center(of sq: Int) -> CGPoint {
        let col = flipped ? 7 - Square.file(sq) : Square.file(sq)
        let row = flipped ? Square.rank(sq) : 7 - Square.rank(sq)
        return CGPoint(x: (CGFloat(col) + 0.5) * cell, y: (CGFloat(row) + 0.5) * cell)
    }

    private func square(at point: CGPoint) -> Int? {
        guard point.x >= 0, point.y >= 0, point.x < size, point.y < size else { return nil }
        let col = Int(point.x / cell)
        let row = Int(point.y / cell)
        let file = flipped ? 7 - col : col
        let rank = flipped ? row : 7 - row
        return rank * 8 + file
    }
}

private struct SquareBackground: View {
    let square: Int
    let highlighted: Bool
    let isCheck: Bool
    let showRank: Bool
    let showFile: Bool
    let size: CGFloat

    var body: some View {
        let light = Square.isLight(square)
        let base = light ? (highlighted ? Theme.lightHighlight : Theme.lightSquare)
                         : (highlighted ? Theme.darkHighlight : Theme.darkSquare)
        let labelColor = light ? Theme.darkSquare : Theme.lightSquare
        ZStack {
            Rectangle().fill(base)
            if isCheck {
                RadialGradient(colors: [Theme.red, Theme.red.opacity(0)],
                               center: .center, startRadius: 0, endRadius: size * 0.65)
            }
            if showRank {
                Text("\(Square.rank(square) + 1)")
                    .font(.system(size: size * 0.18, weight: .bold))
                    .foregroundStyle(labelColor)
                    .padding(size * 0.05)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if showFile {
                Text(String(Square.name(square).prefix(1)))
                    .font(.system(size: size * 0.18, weight: .bold))
                    .foregroundStyle(labelColor)
                    .padding(size * 0.05)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Pieces

/// Chess piece from the cburnett vector set (Colin M.L. Burnett, GPLv2+), stored in the asset catalog.
struct PieceView: View {
    let piece: Piece
    let size: CGFloat

    /// The artwork fills its square; `size` is the nominal glyph size, the box is a bit larger.
    static let boxRatio: CGFloat = 1.2

    var body: some View {
        Image(Self.assetName(piece))
            .resizable()
            .interpolation(.high)
            .frame(width: size * Self.boxRatio, height: size * Self.boxRatio)
            .accessibilityLabel("\(piece.color.koreanName) \(piece.type.koreanName)")
    }

    static func assetName(_ piece: Piece) -> String {
        let color = piece.color == .white ? "w" : "b"
        let type: String
        switch piece.type {
        case .king: type = "K"
        case .queen: type = "Q"
        case .rook: type = "R"
        case .bishop: type = "B"
        case .knight: type = "N"
        case .pawn: type = "P"
        }
        return color + type
    }
}

// MARK: - Player bar

struct PlayerBar: View {
    let name: String
    let color: PieceColor
    let position: Position
    var isTurn = false
    var inCheck = false
    var thinking = false
    /// Shown instead of the turn pill in timed games.
    var clock: ChessClock?

    var body: some View {
        let captured = position.captured(by: color)
        let advantage = position.material(color) - position.material(color.opposite)
        HStack(spacing: 10) {
            Avatar(name: name, color: color)
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    HStack(spacing: -6) {
                        ForEach(captured.indices, id: \.self) { i in
                            PieceView(piece: Piece(type: captured[i], color: color.opposite), size: 14)
                        }
                    }
                    if advantage > 0 {
                        Text("+\(advantage)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.mutedText)
                    }
                }
                .frame(height: 16)
                .animation(.easeOut(duration: 0.2), value: captured.count)
            }
            Spacer(minLength: 8)
            if let clock {
                HStack(spacing: 8) {
                    if inCheck {
                        Text("체크")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Capsule().fill(Theme.red))
                    } else if thinking {
                        ProgressView().controlSize(.small).tint(Theme.secondaryText)
                    }
                    ClockView(clock: clock, color: color)
                }
            } else {
                statusPill
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
    }

    @ViewBuilder
    private var statusPill: some View {
        ZStack(alignment: .trailing) {
            if inCheck {
                Text("체크")
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.red))
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else if isTurn {
                HStack(spacing: 6) {
                    if thinking {
                        ProgressView().controlSize(.mini).tint(Theme.surface)
                        Text("생각 중")
                    } else {
                        Circle().fill(Theme.green).frame(width: 8, height: 8)
                        Text("차례")
                    }
                }
                .foregroundStyle(Theme.surface)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
                .transition(.opacity)
            }
        }
        .font(.subheadline.weight(.bold))
        .frame(width: 96, height: 32, alignment: .trailing)
        .animation(.easeOut(duration: 0.15), value: inCheck)
        .animation(.easeOut(duration: 0.15), value: isTurn)
    }
}

// MARK: - Move lists

/// Horizontal move strip shown above the board on narrow screens.
struct MoveStrip: View {
    let san: [String]
    let current: Int
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    if san.isEmpty {
                        Text("기보가 여기에 표시됩니다").font(.subheadline).foregroundStyle(Theme.mutedText)
                    }
                    ForEach(san.indices, id: \.self) { i in
                        if i % 2 == 0 {
                            Text("\(i / 2 + 1).")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(Theme.mutedText)
                                .padding(.leading, i == 0 ? 0 : 6)
                        }
                        Text(san[i])
                            .font(.subheadline.weight(current == i + 1 ? .bold : .regular))
                            .foregroundStyle(current == i + 1 ? Theme.text : Theme.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 5).fill(current == i + 1 ? Theme.raised : Color.clear))
                            .id(i)
                            .onTapGesture { onSelect(i + 1) }
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 36)
            .background(Theme.surface)
            .onChange(of: current) { _, value in
                withAnimation { proxy.scrollTo(max(0, value - 1), anchor: .center) }
            }
            .onChange(of: san.count) { _, count in
                withAnimation { proxy.scrollTo(max(0, count - 1), anchor: .trailing) }
            }
        }
    }
}

/// Two-column move table for the side panel on wide screens.
struct MoveTable: View {
    let san: [String]
    let current: Int
    let onSelect: (Int) -> Void

    var body: some View {
        let rows = (san.count + 1) / 2
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<rows, id: \.self) { r in
                        HStack(spacing: 0) {
                            Text("\(r + 1).")
                                .foregroundStyle(Theme.mutedText)
                                .frame(width: 44, alignment: .leading)
                            cell(2 * r)
                            cell(2 * r + 1)
                        }
                        .font(.subheadline.monospacedDigit())
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(r % 2 == 1 ? Color.white.opacity(0.03) : Color.clear)
                        .id(r)
                    }
                }
            }
            .onChange(of: current) { _, value in
                withAnimation { proxy.scrollTo(max(0, (value - 1) / 2), anchor: .center) }
            }
        }
    }

    @ViewBuilder
    private func cell(_ index: Int) -> some View {
        if index < san.count {
            Text(san[index])
                .fontWeight(current == index + 1 ? .bold : .regular)
                .foregroundStyle(current == index + 1 ? Theme.text : Theme.secondaryText)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(current == index + 1 ? Theme.raised : Color.clear))
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { onSelect(index + 1) }
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }
}
