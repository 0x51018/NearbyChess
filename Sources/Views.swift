import SwiftUI
import UIKit

@main
struct NearbyChessApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
        }
    }
}

enum Theme {
    static let lightSquare = Color(red: 0.94, green: 0.91, blue: 0.83)
    static let darkSquare = Color(red: 0.42, green: 0.56, blue: 0.45)
    static let lastMove = Color(red: 0.98, green: 0.86, blue: 0.30).opacity(0.50)
    static let selected = Color(red: 0.98, green: 0.74, blue: 0.18).opacity(0.70)
    static let target = Color.black.opacity(0.24)
    static let accent = Color(red: 0.20, green: 0.45, blue: 0.36)
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            switch model.screen {
            case .menu:
                MenuView()
            case .lobby:
                if let peer = model.peer { LobbyView(peer: peer) }
            case .game:
                if let game = model.game { GameView(vm: game) }
            }
        }
        .tint(Theme.accent)
    }
}

// MARK: - Menu

struct MenuView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            PieceView(piece: Piece(type: .knight, color: .white), size: 110)
            VStack(spacing: 8) {
                Text("근거리 체스").font(.largeTitle.bold())
                Text("인터넷 없이, 가까이 있는 iPad와 체스를 둡니다")
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("닉네임").font(.headline)
                TextField("닉네임", text: $model.nickname)
                    .textFieldStyle(.roundedBorder)
                    .submitLabel(.done)
            }
            .frame(maxWidth: 380)

            VStack(spacing: 14) {
                Button {
                    model.openLobby()
                } label: {
                    Label("근처 친구와 대국", systemImage: "antenna.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    model.startLocalGame()
                } label: {
                    Label("한 기기에서 2인 대국", systemImage: "person.2")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .frame(maxWidth: 380)
            Spacer()
            Text("두 기기 모두 Wi-Fi를 켜 두세요. 공유기 연결이나 인터넷은 필요 없습니다. 개인용 핫스팟을 켠 기기는 연결할 수 없습니다.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
    }
}

// MARK: - Lobby

struct LobbyView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var peer: PeerSession
    @State private var colorChoice: ColorChoice = .white

    enum ColorChoice: String, CaseIterable, Identifiable {
        case white = "백 (선공)"
        case black = "흑"
        case random = "무작위"
        var id: String { rawValue }
    }

    private var resolvedColor: PieceColor {
        switch colorChoice {
        case .white: return .white
        case .black: return .black
        case .random: return Bool.random() ? .white : .black
        }
    }

    private var isConnecting: Bool {
        if case .connecting = peer.status { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Button {
                    model.backToMenu()
                } label: {
                    Label("메뉴", systemImage: "chevron.left")
                }
                Spacer()
                Label(peer.myPeerID.displayName, systemImage: "person.crop.circle")
                    .foregroundStyle(.secondary)
            }
            Text("근처 친구와 대국").font(.largeTitle.bold())

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 20) {
                    hostCard.frame(minWidth: 320)
                    joinCard.frame(minWidth: 320)
                }
                VStack(spacing: 20) {
                    hostCard
                    joinCard
                }
            }

            if let error = peer.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            ConnectionLogView(peer: peer)
            Spacer()
            Text("한 사람이 방을 열고, 다른 사람이 ‘방 찾기’ 목록에서 참가하세요. 두 기기 모두 Wi-Fi가 켜져 있어야 합니다(네트워크 연결은 필요 없음). 처음 실행하면 ‘로컬 네트워크’ 접근 허용을 물어보니 허용해 주세요.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(maxWidth: 960)
        .onAppear {
            if peer.status == .idle { peer.startBrowsing() }
        }
    }

    private var hostCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                Label("방 만들기", systemImage: "dot.radiowaves.left.and.right").font(.title2.bold())
                if peer.status == .hosting {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("상대가 참가하기를 기다리는 중…")
                    }
                    Button("방 닫기", role: .cancel) { peer.cancelHosting() }
                        .buttonStyle(.bordered)
                } else {
                    Text("내 기물 색").font(.subheadline).foregroundStyle(.secondary)
                    Picker("내 기물 색", selection: $colorChoice) {
                        ForEach(ColorChoice.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Button("방 열기") { peer.host(as: resolvedColor) }
                        .buttonStyle(.borderedProminent)
                        .disabled(isConnecting)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }

    private var joinCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("방 찾기", systemImage: "magnifyingglass").font(.title2.bold())
                    Spacer()
                    if peer.status == .browsing { ProgressView() }
                }
                switch peer.status {
                case .hosting:
                    Text("방을 연 동안에는 다른 방을 찾지 않습니다.").foregroundStyle(.secondary)
                case .connecting(let name):
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("\(name)님에게 연결하는 중…")
                    }
                default:
                    if peer.foundPeers.isEmpty {
                        Text("근처에서 열린 방을 찾는 중…").foregroundStyle(.secondary)
                    } else {
                        ForEach(peer.foundPeers, id: \.self) { found in
                            HStack {
                                Image(systemName: "ipad.landscape")
                                Text(found.displayName).font(.headline)
                                Spacer()
                                Button("참가") { peer.join(found) }
                                    .buttonStyle(.borderedProminent)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
    }
}

struct ConnectionLogView: View {
    @ObservedObject var peer: PeerSession

    var body: some View {
        if !peer.log.isEmpty {
            DisclosureGroup("연결 기록") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(peer.log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                    }
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(.top, 6)
            }
        }
    }
}

// MARK: - Game

struct GameView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var vm: GameViewModel

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height {
                HStack(spacing: 24) {
                    BoardView(vm: vm)
                    SidePanel(vm: vm, compact: false)
                        .frame(width: min(380, geo.size.width * 0.34))
                }
                .padding(24)
            } else {
                VStack(spacing: 16) {
                    SidePanel(vm: vm, compact: true)
                    BoardView(vm: vm)
                }
                .padding(20)
            }
        }
        .confirmationDialog("승진할 기물을 고르세요",
                            isPresented: Binding(get: { vm.promotion != nil },
                                                 set: { if !$0 { vm.promotion = nil } }),
                            titleVisibility: .visible) {
            ForEach([PieceType.queen, .rook, .bishop, .knight], id: \.self) { type in
                Button(type.koreanName) { vm.promote(to: type) }
            }
        }
        .alert("무승부 제안", isPresented: $vm.incomingDrawOffer) {
            Button("수락") { vm.respondToDraw(accept: true) }
            Button("거절", role: .cancel) { vm.respondToDraw(accept: false) }
        } message: {
            Text("\(vm.opponentName)님이 무승부를 제안했습니다.")
        }
        .alert("재대국 요청", isPresented: $vm.incomingRematch) {
            Button("수락") { vm.acceptRematch() }
            Button("거절", role: .cancel) { vm.declineRematch() }
        } message: {
            Text("\(vm.opponentName)님이 색을 바꿔 한 판 더 두자고 합니다.")
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: vm.game.ply) { _, _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

struct SidePanel: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var vm: GameViewModel
    let compact: Bool
    @State private var confirmResign = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(vm.statusTitle).font(.title.bold())
                if let detail = vm.statusDetail {
                    Text(detail)
                        .font(.headline)
                        .foregroundStyle(vm.game.result.isOver ? Color.secondary : Color.red)
                }
            }

            players

            if vm.opponentLeft {
                Label("상대와 연결이 끊겼습니다.", systemImage: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
                if let peer = model.peer {
                    ConnectionLogView(peer: peer)
                }
            }
            if let notice = vm.notice {
                Text(notice).font(.callout).foregroundStyle(.orange)
            }

            if !compact {
                MoveListView(vm: vm)
            }

            controls
        }
        .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity, alignment: .topLeading)
        .alert("기권할까요?", isPresented: $confirmResign) {
            Button("기권", role: .destructive) { vm.resign() }
            Button("취소", role: .cancel) {}
        }
    }

    private var players: some View {
        let top: (String, PieceColor) = vm.isOnline ? (vm.opponentName, vm.myColor.opposite) : ("흑", .black)
        let bottom: (String, PieceColor) = vm.isOnline ? ("나 (\(model.displayName))", vm.myColor) : ("백", .white)
        return VStack(spacing: 8) {
            PlayerRow(name: top.0, color: top.1, active: vm.game.position.sideToMove == top.1 && !vm.game.result.isOver)
            PlayerRow(name: bottom.0, color: bottom.1, active: vm.game.position.sideToMove == bottom.1 && !vm.game.result.isOver)
        }
    }

    @ViewBuilder
    private var controls: some View {
        let over = vm.game.result.isOver
        VStack(spacing: 10) {
            if over || vm.opponentLeft {
                if vm.isOnline && !vm.opponentLeft {
                    Button {
                        vm.requestRematch()
                    } label: {
                        Label(vm.rematchPending ? "상대 응답 기다리는 중…" : "재대국 (색 바꾸기)", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.rematchPending)
                } else if !vm.isOnline {
                    Button {
                        vm.requestRematch()
                    } label: {
                        Label("새 게임", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        vm.offerDraw()
                    } label: {
                        Text(vm.drawOfferPending ? "제안 보냄" : "무승부 제안").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(vm.drawOfferPending)

                    Button(role: .destructive) {
                        confirmResign = true
                    } label: {
                        Text("기권").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            Button {
                model.backToMenu()
            } label: {
                Label("메뉴로 나가기", systemImage: "xmark").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
    }
}

struct PlayerRow: View {
    let name: String
    let color: PieceColor
    let active: Bool

    var body: some View {
        HStack(spacing: 12) {
            PieceView(piece: Piece(type: .king, color: color), size: 30)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color(.tertiarySystemFill)))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline).lineLimit(1)
                if name != color.koreanName {
                    Text(color.koreanName).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if active {
                Circle().fill(Theme.accent).frame(width: 10, height: 10)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? Theme.accent : .clear, lineWidth: 2))
    }
}

struct MoveListView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        let san = vm.game.sanMoves
        let rows = (san.count + 1) / 2
        VStack(alignment: .leading, spacing: 6) {
            Text("기보").font(.headline)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(0..<rows, id: \.self) { i in
                            HStack(spacing: 8) {
                                Text("\(i + 1).").foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                                Text(san[2 * i]).frame(width: 90, alignment: .leading)
                                Text(2 * i + 1 < san.count ? san[2 * i + 1] : "").frame(width: 90, alignment: .leading)
                            }
                            .font(.body.monospaced())
                            .id(i)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: san.count) { _, _ in
                    if rows > 0 { withAnimation { proxy.scrollTo(rows - 1, anchor: .bottom) } }
                }
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground)))
    }
}

// MARK: - Board

struct BoardView: View {
    @ObservedObject var vm: GameViewModel

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let cell = size / 8
            let targets = vm.targets
            let last = vm.game.lastMove
            let checked = vm.checkedKingSquare

            VStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { col in
                            let sq = square(row: row, col: col)
                            SquareView(square: sq,
                                       piece: vm.game.position[sq],
                                       isSelected: vm.selected == sq,
                                       isLastMove: last?.from == sq || last?.to == sq,
                                       isTarget: targets.contains(sq),
                                       isCheck: checked == sq,
                                       showRank: col == 0,
                                       showFile: row == 7,
                                       size: cell)
                                .onTapGesture { vm.tap(sq) }
                        }
                    }
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func square(row: Int, col: Int) -> Int {
        vm.flipped ? row * 8 + (7 - col) : (7 - row) * 8 + col
    }
}

struct SquareView: View {
    let square: Int
    let piece: Piece?
    let isSelected: Bool
    let isLastMove: Bool
    let isTarget: Bool
    let isCheck: Bool
    let showRank: Bool
    let showFile: Bool
    let size: CGFloat

    var body: some View {
        let light = Square.isLight(square)
        let labelColor = light ? Theme.darkSquare : Theme.lightSquare
        ZStack {
            Rectangle().fill(light ? Theme.lightSquare : Theme.darkSquare)
            if isLastMove { Rectangle().fill(Theme.lastMove) }
            if isSelected { Rectangle().fill(Theme.selected) }
            if isCheck {
                RadialGradient(colors: [Color.red.opacity(0.9), Color.red.opacity(0)],
                               center: .center, startRadius: 0, endRadius: size * 0.62)
            }
            if let piece {
                PieceView(piece: piece, size: size * 0.82)
            }
            if isTarget {
                if piece == nil {
                    Circle().fill(Theme.target).frame(width: size * 0.30, height: size * 0.30)
                } else {
                    Circle().strokeBorder(Theme.target, lineWidth: size * 0.08)
                }
            }
            if showRank {
                Text("\(Square.rank(square) + 1)")
                    .font(.system(size: size * 0.16, weight: .bold))
                    .foregroundStyle(labelColor)
                    .padding(size * 0.04)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if showFile {
                Text(String(Square.name(square).prefix(1)))
                    .font(.system(size: size * 0.16, weight: .bold))
                    .foregroundStyle(labelColor)
                    .padding(size * 0.04)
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

    private static let outlineOffsets: [CGSize] = (0..<12).map { i in
        let angle = Double(i) / 12 * 2 * .pi
        return CGSize(width: cos(angle), height: sin(angle))
    }

    var body: some View {
        let glyph = solidGlyph + Self.textStyle
        let isWhite = piece.color == .white
        let stroke = size * (isWhite ? 0.035 : 0.022)
        ZStack {
            // Outline: the solid glyph drawn around the piece in the contrasting colour.
            ForEach(Self.outlineOffsets.indices, id: \.self) { i in
                Text(glyph)
                    .foregroundStyle(isWhite ? Color(white: 0.12) : Color(white: 0.92))
                    .offset(x: Self.outlineOffsets[i].width * stroke, y: Self.outlineOffsets[i].height * stroke)
            }
            Text(glyph)
                .foregroundStyle(isWhite ? Color.white : Color(white: 0.10))
        }
        .font(.system(size: size))
        .shadow(color: .black.opacity(0.22), radius: 1.5, y: 1.5)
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
