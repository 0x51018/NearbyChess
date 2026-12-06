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

/// Big two-sided clock for same-device games with a manual clock, drawn like a physical chess clock:
/// the running side's rocker button is up; pressing it pushes it down and raises the other side.
struct BigChessClock: View {
    let clock: ChessClock
    /// Side whose button is up (the one whose time is running or who is about to move).
    let raised: PieceColor
    let awaitingPress: PieceColor?
    /// Face-to-face play: Black's half is read from the far side.
    let flipBlack: Bool
    let onPress: (PieceColor) -> Void

    var body: some View {
        HStack(spacing: 10) {
            half(.white)
            half(.black)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Theme.surface)
    }

    private func half(_ color: PieceColor) -> some View {
        let up = raised == color
        let mustPress = awaitingPress == color
        let running = clock.running == color
        return Button { onPress(color) } label: {
            VStack(spacing: 0) {
                // Rocker button on top of the clock.
                ZStack {
                    Capsule()
                        .fill(mustPress ? Theme.greenShadow : Theme.raisedShadow)
                        .frame(width: 84, height: 10)
                        .offset(y: 4)
                    Capsule()
                        .fill(mustPress ? Theme.green : (up ? Color(hex: 0xD9D7D3) : Theme.raised))
                        .frame(width: 84, height: up ? 16 : 8)
                        .offset(y: up ? -2 : 3)
                    if mustPress {
                        Text("누르기")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(Color.white)
                            .offset(y: -2)
                    }
                }
                .frame(height: 22)

                TimelineView(.periodic(from: .now, by: running ? 0.1 : 3600)) { context in
                    let left = clock.remaining(color, at: context.date)
                    let low = left < 20
                    VStack(spacing: 2) {
                        Text(color.koreanName).font(.caption.weight(.semibold)).opacity(0.75)
                        Text(ClockView.format(left))
                            .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                    }
                    .foregroundStyle(running ? (low ? Color.white : Theme.surface) : (low ? Theme.red : Theme.secondaryText))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(running ? (low ? Theme.red : Color.white) : Theme.raised))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(mustPress ? Theme.green : Color.clear, lineWidth: 3))
                }
                .rotationEffect(.degrees(flipBlack && color == .black ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.22, dampingFraction: 0.65), value: up)
        .animation(.easeOut(duration: 0.15), value: mustPress)
        .accessibilityLabel("\(color.koreanName) 시계")
    }
}
