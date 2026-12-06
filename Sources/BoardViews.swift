import SwiftUI

/// Fixed-size chess board. The parent decides the size, so nothing inside can resize it.
struct BoardView: View {
    let position: Position
    var flipped = false
    var lastMove: Move?
    var selected: Int?
    var targets: Set<Int> = []
    var checkSquare: Int?
    let size: CGFloat
    var onTap: ((Int) -> Void)?

    var body: some View {
        let cell = size / 8
        VStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { col in
                        let sq = flipped ? row * 8 + (7 - col) : (7 - row) * 8 + col
                        SquareView(square: sq,
                                   piece: position[sq],
                                   highlighted: sq == selected || sq == lastMove?.from || sq == lastMove?.to,
                                   isTarget: targets.contains(sq),
                                   isCheck: sq == checkSquare,
                                   showRank: col == 0,
                                   showFile: row == 7,
                                   size: cell)
                            .onTapGesture { onTap?(sq) }
                    }
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct SquareView: View {
    let square: Int
    let piece: Piece?
    let highlighted: Bool
    let isTarget: Bool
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
            if let piece {
                PieceView(piece: piece, size: size * 0.84)
            }
            if isTarget {
                if piece == nil {
                    Circle().fill(Theme.moveHint).frame(width: size * 0.32, height: size * 0.32)
                } else {
                    Circle().strokeBorder(Theme.moveHint, lineWidth: size * 0.09)
                }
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
        .contentShape(Rectangle())
    }
}

struct PieceView: View {
    let piece: Piece
    let size: CGFloat

    private static let textStyle = "\u{FE0E}"
    private static let outlineOffsets: [CGSize] = (0..<8).map { i in
        let angle = Double(i) / 8 * 2 * .pi
        return CGSize(width: cos(angle), height: sin(angle))
    }

    var body: some View {
        let glyph = solidGlyph + Self.textStyle
        let isWhite = piece.color == .white
        let stroke = max(0.6, size * (isWhite ? 0.035 : 0.022))
        ZStack {
            ForEach(Self.outlineOffsets.indices, id: \.self) { i in
                Text(glyph)
                    .foregroundStyle(isWhite ? Color(hex: 0x1A1918) : Color(hex: 0xEDEDED))
                    .offset(x: Self.outlineOffsets[i].width * stroke, y: Self.outlineOffsets[i].height * stroke)
            }
            Text(glyph)
                .foregroundStyle(isWhite ? Color.white : Color(hex: 0x1A1918))
        }
        .font(.system(size: size))
        .shadow(color: .black.opacity(0.25), radius: size * 0.02, y: size * 0.02)
        .accessibilityElement()
        .accessibilityLabel("\(piece.color.koreanName) \(piece.type.koreanName)")
    }

    private var solidGlyph: String {
        switch piece.type {
        case .king: return "♚"
        case .queen: return "♛"
        case .rook: return "♜"
        case .bishop: return "♝"
        case .knight: return "♞"
        case .pawn: return "♟"
        }
    }
}

// MARK: - Player bar

struct PlayerBar: View {
    let name: String
    let color: PieceColor
    let position: Position
    var isTurn = false
    var inCheck = false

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
                    HStack(spacing: -5) {
                        ForEach(captured.indices, id: \.self) { i in
                            PieceView(piece: Piece(type: captured[i], color: color.opposite), size: 15)
                        }
                    }
                    if advantage > 0 {
                        Text("+\(advantage)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.mutedText)
                    }
                }
                .frame(height: 16)
            }
            Spacer(minLength: 8)
            statusPill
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
            } else if isTurn {
                HStack(spacing: 6) {
                    Circle().fill(Theme.green).frame(width: 8, height: 8)
                    Text("차례")
                }
                .foregroundStyle(Theme.surface)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
            }
        }
        .font(.subheadline.weight(.bold))
        .frame(width: 80, height: 32, alignment: .trailing)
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
