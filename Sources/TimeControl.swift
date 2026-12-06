import SwiftUI

/// Base time plus increment, in seconds. base == 0 means no clock.
struct TimeControl: Codable, Hashable, Identifiable {
    var base: Int
    var increment: Int

    enum Category: String, CaseIterable {
        case bullet, blitz, rapid, unlimited

        var label: String {
            switch self {
            case .bullet: return "불렛"
            case .blitz: return "블리츠"
            case .rapid: return "래피드"
            case .unlimited: return "무제한"
            }
        }

        var icon: String {
            switch self {
            case .bullet: return "flame.fill"
            case .blitz: return "bolt.fill"
            case .rapid: return "timer"
            case .unlimited: return "infinity"
            }
        }
    }

    static let unlimited = TimeControl(base: 0, increment: 0)

    /// The same set of choices chess.com offers for live games.
    static let options: [TimeControl] = [
        TimeControl(base: 60, increment: 0), TimeControl(base: 60, increment: 1), TimeControl(base: 120, increment: 1),
        TimeControl(base: 30, increment: 0), TimeControl(base: 20, increment: 1),
        TimeControl(base: 180, increment: 0), TimeControl(base: 180, increment: 2), TimeControl(base: 300, increment: 0),
        TimeControl(base: 300, increment: 5), TimeControl(base: 300, increment: 2),
        TimeControl(base: 600, increment: 0), TimeControl(base: 900, increment: 10), TimeControl(base: 1800, increment: 0),
        TimeControl(base: 600, increment: 5), TimeControl(base: 1200, increment: 0), TimeControl(base: 3600, increment: 0),
        .unlimited,
    ]

    var id: String { "\(base)+\(increment)" }
    var isTimed: Bool { base > 0 }

    init(base: Int, increment: Int) {
        self.base = base
        self.increment = increment
    }

    init?(id: String) {
        let parts = id.split(separator: "+").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        self.init(base: parts[0], increment: parts[1])
    }

    /// Estimated game length (base + 40 × increment) decides the category.
    var category: Category {
        guard isTimed else { return .unlimited }
        let estimate = base + 40 * increment
        if estimate < 180 { return .bullet }
        if estimate < 600 { return .blitz }
        return .rapid
    }

    var label: String {
        guard isTimed else { return "무제한" }
        let baseText = base < 60 ? "\(base)초" : "\(base / 60)분"
        return increment == 0 ? baseText : "\(baseText) | \(increment)"
    }

    var longLabel: String { isTimed ? "\(category.label) · \(label)" : "무제한" }
}

/// How the board faces the players in a same-device game.
enum LocalOrientation: String, CaseIterable, Identifiable {
    case fixed, faceToFace, rotate
    var id: Self { self }

    var label: String {
        switch self {
        case .fixed: return "고정"
        case .faceToFace: return "마주 보기"
        case .rotate: return "차례마다 회전"
        }
    }

    var detail: String {
        switch self {
        case .fixed: return "백이 항상 아래쪽에 있습니다."
        case .faceToFace: return "기기를 눕혀 마주 앉을 때: 흑 기물과 흑 쪽 정보가 맞은편을 향합니다."
        case .rotate: return "둘 차례인 사람이 항상 아래쪽에 오도록 판을 돌립니다."
        }
    }
}

/// Remaining time per side. Only the running side's time changes, and it is computed from `since`,
/// so the clock is exact no matter how often (or rarely) the screen refreshes.
struct ChessClock: Equatable {
    private(set) var white: TimeInterval
    private(set) var black: TimeInterval
    private(set) var running: PieceColor?
    private(set) var since: Date?

    init(_ control: TimeControl) {
        white = TimeInterval(control.base)
        black = TimeInterval(control.base)
    }

    func remaining(_ color: PieceColor, at date: Date = Date()) -> TimeInterval {
        var value = color == .white ? white : black
        if running == color, let since { value -= date.timeIntervalSince(since) }
        return max(0, value)
    }

    /// Charges the running side, optionally adds increment to `mover`, and starts `next` (nil = stop).
    mutating func switchTurn(mover: PieceColor, increment: TimeInterval, next: PieceColor?, at date: Date = Date()) {
        let wasRunning = running == mover
        set(mover, remaining(mover, at: date) + (wasRunning ? increment : 0))
        running = next
        since = next == nil ? nil : date
    }

    mutating func stop(at date: Date = Date()) {
        if let running { set(running, remaining(running, at: date)) }
        running = nil
        since = nil
    }

    /// Overwrites one side's time (used to adopt the opponent's own measurement over the network).
    mutating func set(_ color: PieceColor, _ value: TimeInterval) {
        if color == .white { white = max(0, value) } else { black = max(0, value) }
        if running == color { since = Date() }
    }
}

/// chess.com-style clock box: white while running, red under 20 seconds, tenths under 10 seconds.
struct ClockView: View {
    let clock: ChessClock
    let color: PieceColor

    var body: some View {
        let running = clock.running == color
        TimelineView(.periodic(from: .now, by: running ? 0.1 : 3600)) { context in
            let left = clock.remaining(color, at: context.date)
            let low = left < 20
            Text(Self.format(left))
                .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(running ? (low ? Color.white : Theme.surface) : (low ? Theme.red : Theme.secondaryText))
                .padding(.horizontal, 12)
                .frame(minWidth: 92, minHeight: 36)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(running ? (low ? Theme.red : Color.white) : Theme.raised))
        }
        .accessibilityLabel("남은 시간")
    }

    static func format(_ seconds: TimeInterval) -> String {
        if seconds < 10 {
            let tenths = Int((seconds * 10).rounded(.down))
            return String(format: "0:%02d.%d", tenths / 10, tenths % 10)
        }
        let total = Int(seconds.rounded(.up))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Collapsed row showing the chosen time control; tap to expand the full list of options.
struct TimeControlField: View {
    @Binding var selection: TimeControl
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selection.category.icon).foregroundStyle(Theme.green).frame(width: 24)
                    Text(selection.longLabel).font(.headline).foregroundStyle(Theme.text)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
            }
            .buttonStyle(.plain)
            if expanded {
                TimeControlPicker(selection: $selection) {
                    withAnimation(.easeOut(duration: 0.2)) { expanded = false }
                }
                .transition(.opacity)
            }
        }
    }
}

struct TimeControlPicker: View {
    @Binding var selection: TimeControl
    var onPick: () -> Void = {}
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach([TimeControl.Category.bullet, .blitz, .rapid], id: \.self) { category in
                VStack(alignment: .leading, spacing: 8) {
                    Label(category.label, systemImage: category.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(TimeControl.options.filter { $0.category == category }) { option in
                            optionButton(option)
                        }
                    }
                }
            }
            optionButton(.unlimited)
        }
    }

    private func optionButton(_ option: TimeControl) -> some View {
        let selected = option == selection
        return Button {
            selection = option
            onPick()
        } label: {
            Text(option.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? Color.white : Theme.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.green : Theme.raised))
        }
        .buttonStyle(.plain)
    }
}

extension TimeControl {
    /// Binding helper for @AppStorage strings holding a TimeControl id.
    static func binding(_ id: Binding<String>, default fallback: TimeControl) -> Binding<TimeControl> {
        Binding(get: { TimeControl(id: id.wrappedValue) ?? fallback },
                set: { id.wrappedValue = $0.id })
    }
}

/// Physical-style clock for face-to-face games with a manual clock: fills the column beside the board.
/// Top half is Black (across the table), bottom half is White. The running side's half is raised;
/// pressing it sinks it and raises the other. Times are turned 90° clockwise and centred in each half.
struct SideChessClock: View {
    let clock: ChessClock
    /// Side whose half is up (the one whose time is running or who is about to move).
    let raised: PieceColor
    let awaitingPress: PieceColor?
    let onPress: (PieceColor) -> Void

    var body: some View {
        VStack(spacing: 14) {
            half(.black)
            half(.white)
        }
    }

    private func half(_ color: PieceColor) -> some View {
        let up = raised == color
        let mustPress = awaitingPress == color
        let running = clock.running == color
        return Button { onPress(color) } label: {
            GeometryReader { geo in
                let ledge: CGFloat = up ? 8 : 2
                ZStack {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(mustPress ? Theme.greenShadow : Theme.raisedShadow)
                        .offset(y: ledge)
                    TimelineView(.periodic(from: .now, by: running ? 0.1 : 3600)) { context in
                        let left = clock.remaining(color, at: context.date)
                        let low = left < 20
                        let face: Color = running ? (low ? Theme.red : Color.white) : (up ? Color(hex: 0x55524E) : Theme.raised)
                        let ink: Color = running ? (low ? Color.white : Theme.surface) : (low ? Theme.red : Theme.secondaryText)
                        // Rotated text: its length runs along the half's height, its height along the width.
                        let fontSize = min(geo.size.width * 0.5, geo.size.height / 3.3)
                        ZStack {
                            RoundedRectangle(cornerRadius: 18).fill(face)
                            RoundedRectangle(cornerRadius: 18)
                                .stroke(mustPress ? Theme.green : Color.clear, lineWidth: 4)
                            VStack(spacing: fontSize * 0.08) {
                                Text(ClockView.format(left))
                                    .font(.system(size: fontSize, weight: .bold, design: .rounded).monospacedDigit())
                                    .lineLimit(1)
                                    .fixedSize()
                                Text(mustPress ? "누르기" : color.koreanName)
                                    .font(.system(size: max(12, fontSize * 0.28), weight: .heavy))
                                    .padding(.horizontal, fontSize * 0.2)
                                    .padding(.vertical, fontSize * 0.04)
                                    .background(Capsule().fill(mustPress ? Theme.green : Color.clear))
                                    .foregroundStyle(mustPress ? Color.white : ink.opacity(0.75))
                                    .fixedSize()
                            }
                            .foregroundStyle(ink)
                            // Lay the text out in a box with swapped sides, rotate it, then fit it back into
                            // the half; rotationEffect alone would keep the unrotated width in the layout.
                            .frame(width: geo.size.height, height: geo.size.width)
                            .rotationEffect(.degrees(90))
                            .frame(width: geo.size.width, height: geo.size.height)
                        }
                    }
                    .offset(y: up ? 0 : 6)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.22, dampingFraction: 0.65), value: up)
        .animation(.easeOut(duration: 0.15), value: mustPress)
        .accessibilityLabel("\(color.koreanName) 시계")
    }
}
