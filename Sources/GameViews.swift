import SwiftUI
import UIKit

private enum GameLayout {
    static let topBar: CGFloat = 44
    static let strip: CGFloat = 36
    static let playerBar: CGFloat = 54
    static let toolbar: CGFloat = 62
    static let sidePanel: CGFloat = 340
}

struct GameView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var vm: GameViewModel
    @State private var confirmResign = false
    @State private var confirmExit = false
    @State private var showLog = false

    private var title: String {
        let base = vm.playsOneSide ? "vs \(vm.opponentName)" : "2인 대국"
        return vm.isTimed ? "\(base) · \(vm.timeControl.label)" : base
    }

    var body: some View {
        GeometryReader { geo in
            // Face-to-face on iPad always uses the landscape layout: in portrait it is drawn turned 90°,
            // so White and Black sit along the two long sides just as they would in landscape.
            let sideways = vm.faceToFace && UIDevice.current.userInterfaceIdiom == .pad
                && geo.size.height > geo.size.width
            let size = sideways ? CGSize(width: geo.size.height, height: geo.size.width) : geo.size
            layout(for: size)
                .frame(width: size.width, height: size.height)
                .rotationEffect(.degrees(sideways ? 90 : 0))
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .overlay { promotionPicker }
        .alert("기권할까요?", isPresented: $confirmResign) {
            Button("기권", role: .destructive) { vm.resign() }
            Button("취소", role: .cancel) {}
        }
        .alert("대국을 나갈까요?", isPresented: $confirmExit) {
            Button("나가기", role: .destructive) { model.backToMenu() }
            Button("취소", role: .cancel) {}
        } message: {
            Text(vm.isOnline ? "기권패로 기록되고 상대에게도 나갔다고 알려집니다." : "진행 중인 대국은 ‘중단’으로 기록됩니다.")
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
        .sheet(isPresented: $showLog) {
            VStack(alignment: .leading, spacing: 12) {
                Text("연결 기록").font(.title3.bold())
                if let peer = model.peer { ConnectionLogView(peer: peer) }
                Spacer()
            }
            .padding(24)
            .presentationDetents([.medium])
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            Feedback.shared.gameStarted()
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: vm.game.ply) { old, new in
            // The move sound itself is played by the view model the instant the move is committed.
            if new == 0 && old > 0 && !vm.game.result.isOver {
                Feedback.shared.gameStarted()  // rematch / new game
            }
        }
        .onChange(of: vm.game.result.isOver) { _, over in
            guard over else { return }
            if let winner = vm.game.result.winner {
                Feedback.shared.gameEnded(vm.playsOneSide && winner != vm.myColor ? .loss : .win)
            } else {
                Feedback.shared.gameEnded(.draw)
            }
        }
        .onChange(of: vm.viewPly) { old, new in
            // Click when stepping forward through earlier moves.
            let from = old ?? vm.game.ply
            let to = new ?? vm.game.ply
            if to == from + 1, to > 0 { Feedback.shared.step(san: vm.game.sanMoves[to - 1]) }
        }
        .onChange(of: vm.notice) { _, notice in
            guard notice != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { vm.notice = nil }
        }
    }

    // MARK: Layouts

    @ViewBuilder
    private func layout(for size: CGSize) -> some View {
        let wide = size.width > size.height * 1.15
        if vm.manualClock && (wide || ProcessInfo.processInfo.arguments.contains("-sideclock")) {
            clockColumnLayout(size)
        } else if wide {
            landscape(size)
        } else {
            portrait(size)
        }
    }

    private func portrait(_ size: CGSize) -> some View {
        let fixed = GameLayout.topBar + GameLayout.strip + 2 * GameLayout.playerBar + GameLayout.toolbar
        let board = max(0, min(size.width, size.height - fixed))
        return VStack(spacing: 0) {
            TopBar(title: title, icon: "xmark", action: exitTapped)
            MoveStrip(san: vm.game.sanMoves, current: vm.shownPly, onSelect: vm.show)
            Spacer(minLength: 0)
            playerBar(vm.bottomColor.opposite).frame(width: board)
            boardArea(board)
            playerBar(vm.bottomColor).frame(width: board)
            Spacer(minLength: 0)
            toolbar
        }
    }

    private func landscape(_ size: CGSize) -> some View {
        let board = max(0, min(size.height - 2 * GameLayout.playerBar - 16,
                               size.width - GameLayout.sidePanel - 48))
        return HStack(alignment: .center, spacing: 24) {
            VStack(spacing: 0) {
                playerBar(vm.bottomColor.opposite)
                boardArea(board)
                playerBar(vm.bottomColor)
            }
            .frame(width: board)
            VStack(spacing: 0) {
                TopBar(title: title, icon: "xmark", action: exitTapped)
                Divider().overlay(Theme.raised)
                MoveTable(san: vm.game.sanMoves, current: vm.shownPly, onSelect: vm.show)
                    .frame(maxHeight: .infinity)
                toolbar
            }
            .frame(width: GameLayout.sidePanel)
            .frame(maxHeight: board + 2 * GameLayout.playerBar)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.surface))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Pieces of the screen

    /// Face-to-face with a manual clock: no move list; the board on the left, the clock filling the right.
    private func clockColumnLayout(_ size: CGSize) -> some View {
        let column = min(380, max(200, size.width * 0.3))
        let vertical = GameLayout.topBar + 2 * GameLayout.playerBar + GameLayout.toolbar + 16
        let board = max(0, min(size.width - column - 28, size.height - vertical))
        return VStack(spacing: 0) {
            TopBar(title: title, icon: "xmark", action: exitTapped)
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    playerBar(vm.bottomColor.opposite, sideClock: true)
                    boardArea(board)
                    playerBar(vm.bottomColor, sideClock: true)
                    Spacer(minLength: 0)
                }
                .frame(width: board)
                SideChessClock(clock: vm.clock, raised: vm.clockRaised, awaitingPress: vm.awaitingPress) {
                    vm.pressClock($0)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 8)
            .frame(maxHeight: .infinity)
            toolbar
        }
    }

    /// `sideClock`: the big side clock shows the time, so the bar doesn't repeat it.
    /// Otherwise, with a manual clock, the bar itself is the clock button and is highlighted when due.
    private func playerBar(_ color: PieceColor, sideClock: Bool = false) -> some View {
        let position = vm.shownPosition
        let live = vm.isLive && !vm.game.result.isOver
        let mustPress = vm.awaitingPress == color && !sideClock
        return PlayerBar(name: vm.name(of: color), color: color, position: position,
                         isTurn: live && position.sideToMove == color && vm.awaitingPress == nil,
                         inCheck: vm.checkSquare != nil && position.sideToMove == color,
                         thinking: vm.computerThinking && color != vm.myColor,
                         clock: vm.isTimed && !sideClock ? vm.clock : nil)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.green.opacity(mustPress ? 0.28 : 0)))
            .overlay {
                if mustPress {
                    Text("시계를 눌러 넘기기")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.green))
                        .allowsHitTesting(false)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.green, lineWidth: mustPress ? 2.5 : 0))
            .contentShape(Rectangle())
            .onTapGesture { vm.pressClock(color) }
            .animation(.easeOut(duration: 0.15), value: mustPress)
            // Face-to-face: Black reads their own bar from the far side of the table.
            .rotationEffect(.degrees(vm.faceToFace && color == .black ? 180 : 0))
    }

    private func boardArea(_ size: CGFloat) -> some View {
        BoardView(position: vm.shownPosition, pieceIDs: vm.shownPieceIDs, flipped: vm.flipped,
                  lastMove: vm.shownLastMove, selected: vm.selected, targets: vm.targets,
                  checkSquare: vm.checkSquare, size: size, interaction: vm.interaction,
                  rotateBlackPieces: vm.faceToFace)
            .overlay(alignment: .top) {
                VStack(spacing: 6) {
                    if vm.opponentLeft && !vm.game.result.isOver {
                        Button { showLog = true } label: {
                            Banner(text: "연결이 끊겼습니다 · 다시 연결하는 중…", icon: "wifi.exclamationmark", tint: Theme.orange)
                        }
                    }
                    if let notice = vm.notice {
                        Banner(text: notice, icon: "info.circle")
                    }
                    if !vm.isLive {
                        Button { vm.show(ply: vm.game.ply) } label: {
                            Banner(text: "지난 수 보는 중 · 현재로", icon: "arrow.uturn.forward")
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
                .padding(.horizontal, 12)
            }
            .overlay {
                if vm.showGameOver {
                    GameOverCard(vm: vm) { model.review(vm) }
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.3), value: vm.showGameOver)
    }

    private var toolbar: some View {
        let over = vm.game.result.isOver
        return HStack(spacing: 0) {
            if over {
                if vm.isComputer {
                    ToolbarButton(icon: "arrow.clockwise", label: "새 게임") { vm.requestRematch() }
                    if !vm.isTimed {
                        ToolbarButton(icon: "arrow.uturn.backward", label: "무르기", disabled: !vm.canTakeBack) { vm.takeBack() }
                    }
                } else if !vm.isOnline {
                    ToolbarButton(icon: "arrow.clockwise", label: "새 게임") { vm.requestRematch() }
                } else if !vm.opponentLeft {
                    ToolbarButton(icon: "arrow.clockwise", label: vm.rematchPending ? "대기 중" : "재대국",
                                  disabled: vm.rematchPending) { vm.requestRematch() }
                }
                ToolbarButton(icon: "chart.xyaxis.line", label: "분석") { model.review(vm) }
            } else {
                ToolbarButton(icon: "flag", label: "기권") { confirmResign = true }
                if vm.isComputer {
                    if !vm.isTimed {
                        ToolbarButton(icon: "arrow.uturn.backward", label: "무르기", disabled: !vm.canTakeBack) { vm.takeBack() }
                    }
                } else {
                    ToolbarButton(icon: "equal.square", label: vm.drawOfferPending ? "제안함" : "무승부",
                                  disabled: vm.drawOfferPending) { vm.offerDraw() }
                }
            }
            ToolbarButton(icon: "chevron.left", label: "이전", disabled: vm.shownPly == 0) { vm.stepBack() }
            ToolbarButton(icon: "chevron.right", label: "다음", disabled: vm.isLive) { vm.stepForward() }
        }
        .frame(height: GameLayout.toolbar)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder
    private var promotionPicker: some View {
        if vm.promotion != nil {
            ZStack {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture { vm.promotion = nil }
                VStack(spacing: 14) {
                    Text("승진할 기물").font(.headline).foregroundStyle(Theme.text)
                    HStack(spacing: 10) {
                        ForEach([PieceType.queen, .rook, .bishop, .knight], id: \.self) { type in
                            Button { vm.promote(to: type) } label: {
                                PieceView(piece: Piece(type: type, color: vm.awaitingPress ?? vm.game.position.sideToMove), size: 50)
                                    .frame(width: 66, height: 66)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.lightSquare))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
            }
        }
    }

    private func exitTapped() {
        if vm.isOnline && !vm.game.result.isOver && !vm.opponentLeft {
            confirmExit = true
        } else {
            model.backToMenu()
        }
    }
}

struct GameOverCard: View {
    @ObservedObject var vm: GameViewModel
    let onReview: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Spacer()
                Button { vm.showGameOver = false } label: {
                    Image(systemName: "xmark").font(.subheadline.weight(.bold)).foregroundStyle(Theme.mutedText)
                        .frame(width: 32, height: 32)
                }
            }
            .padding(.bottom, -20)
            Text(vm.gameOverTitle).font(.title2.bold()).foregroundStyle(Theme.text)
            Text(vm.resultDetail).font(.subheadline).foregroundStyle(Theme.secondaryText)
            VStack(spacing: 6) {
                if vm.isComputer {
                    Button("새 게임") { vm.requestRematch() }
                        .buttonStyle(ChunkyButtonStyle(height: 46))
                    if vm.canTakeBack {
                        Button("한 수 무르기") { vm.takeBack() }
                            .buttonStyle(ChunkyButtonStyle(kind: .secondary, height: 46))
                    }
                } else if !vm.isOnline {
                    Button("새 게임") { vm.requestRematch() }
                        .buttonStyle(ChunkyButtonStyle(height: 46))
                } else if !vm.opponentLeft {
                    Button(vm.rematchPending ? "상대 응답 기다리는 중…" : "재대국 (색 바꾸기)") { vm.requestRematch() }
                        .buttonStyle(ChunkyButtonStyle(height: 46))
                        .disabled(vm.rematchPending)
                }
                Button {
                    onReview()
                } label: {
                    Label("대국 분석", systemImage: "chart.xyaxis.line")
                }
                .buttonStyle(ChunkyButtonStyle(kind: .secondary, height: 46))
            }
            .padding(.top, 4)
        }
        .padding(18)
        .frame(width: 270)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surface))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
    }
}
