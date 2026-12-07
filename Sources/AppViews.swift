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

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch model.screen {
            case .menu:
                MenuView(store: model.store)
            case .lobby:
                if let peer = model.peer { LobbyView(peer: peer) }
            case .computerSetup:
                ComputerSetupView()
            case .localSetup:
                LocalSetupView()
            case .settings:
                SettingsView()
            case .game:
                if let game = model.game { GameView(vm: game) }
            case .history:
                HistoryView(store: model.store, known: model.knownPlayers)
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.green)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.saveCurrentGame() } else { Feedback.shared.startEngine() }
        }
        .onAppear {
            Feedback.shared.prepare()
            // Simulator checks: force landscape (there is no remote way to rotate the simulator).
            if LaunchFlags.contains("-landscape"),
               let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            }
        }
        .fullScreenCover(item: $model.reviewing) { record in
            ReviewView(record: record, store: model.store) { model.reviewing = nil }
        }
    }
}

// MARK: - Menu

struct MenuView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var store: GameStore

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Theme.green)
                        .frame(width: 60, height: 60)
                        .overlay(PieceView(piece: Piece(type: .knight, color: .white), size: 44))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Offline Chess").font(.title.bold()).foregroundStyle(Theme.text)
                        Text("인터넷 없이, 어디서나 두는 체스").font(.subheadline).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Button { model.openSettings() } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("설정")
                }
                .padding(.top, 24)

                VStack(spacing: 12) {
                    Button { model.openLobby() } label: {
                        MenuButtonLabel(icon: "antenna.radiowaves.left.and.right", title: "근처 친구와 대국",
                                        subtitle: "Wi-Fi로 가까운 기기와 연결")
                    }
                    .buttonStyle(ChunkyButtonStyle(kind: .primary, height: 74))

                    Button { model.openComputerSetup() } label: {
                        MenuButtonLabel(icon: "cpu", title: "Stockfish와 대국",
                                        subtitle: "8단계 난이도 · 기기 안에서 실행")
                    }
                    .buttonStyle(ChunkyButtonStyle(kind: .secondary, height: 74))

                    Button { model.openLocalSetup() } label: {
                        MenuButtonLabel(icon: "person.2.fill", title: "한 기기에서 2인 대국",
                                        subtitle: "한 화면에서 번갈아 두기")
                    }
                    .buttonStyle(ChunkyButtonStyle(kind: .secondary, height: 74))

                    Button { model.openHistory() } label: {
                        MenuButtonLabel(icon: "clock.arrow.circlepath", title: "대국 기록",
                                        subtitle: store.records.isEmpty ? "저장된 대국 없음" : "\(store.records.count)개 저장됨 · Stockfish 분석")
                    }
                    .buttonStyle(ChunkyButtonStyle(kind: .secondary, height: 74))
                }

                Text("모든 기능이 인터넷 없이 동작합니다. 근처 친구와 둘 때는 두 기기 모두 Wi-Fi만 켜 두세요(네트워크 연결은 필요 없음).")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
            }
            .padding(20)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editingName = false
    @AppStorage(Feedback.soundKey) private var soundOn = true
    @AppStorage(Feedback.hapticsKey) private var hapticsOn = true
    @AppStorage(MoveSpeed.storageKey) private var moveSpeed: MoveSpeed = .normal

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (빌드 \(build))"
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "설정") { model.backToMenu() }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("프로필")
                    Button { editingName = true } label: {
                        HStack(spacing: 12) {
                            Avatar(name: model.displayName, color: .white, size: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.displayName).font(.headline).foregroundStyle(Theme.text)
                                Text("근처 대국 상대와 대국 기록에 표시되는 이름").font(.caption).foregroundStyle(Theme.mutedText)
                            }
                            Spacer()
                            Text("변경").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green)
                        }
                        .card()
                    }
                    .buttonStyle(.plain)

                    sectionTitle("소리와 진동").padding(.top, 12)
                    VStack(spacing: 4) {
                        Toggle(isOn: $soundOn) {
                            Label("효과음", systemImage: "speaker.wave.2.fill").foregroundStyle(Theme.text)
                        }
                        Divider().overlay(Theme.raised)
                        Toggle(isOn: $hapticsOn) {
                            Label("진동", systemImage: "iphone.radiowaves.left.and.right").foregroundStyle(Theme.text)
                        }
                    }
                    .tint(Theme.green)
                    .card()
                    Text("효과음은 기기의 무음 스위치를 따릅니다.")
                        .font(.caption).foregroundStyle(Theme.mutedText).padding(.horizontal, 4)

                    sectionTitle("체스판").padding(.top, 12)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("기물 이동 속도").foregroundStyle(Theme.text)
                        Picker("기물 이동 속도", selection: $moveSpeed) {
                            ForEach(MoveSpeed.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    .card()

                    sectionTitle("정보").padding(.top, 12)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("버전").foregroundStyle(Theme.text)
                            Spacer()
                            Text(versionText).foregroundStyle(Theme.secondaryText)
                        }
                        Divider().overlay(Theme.raised)
                        Link(destination: URL(string: "https://github.com/0x51018/NearbyChess")!) {
                            HStack {
                                Text("소스 코드 (GPLv3)").foregroundStyle(Theme.text)
                                Spacer()
                                Text("github.com/0x51018/NearbyChess").foregroundStyle(Theme.green)
                                Image(systemName: "arrow.up.right").foregroundStyle(Theme.green)
                            }
                        }
                        Divider().overlay(Theme.raised)
                        Link(destination: URL(string: "https://0x51018.github.io/NearbyChess/privacy.html")!) {
                            HStack {
                                Text("개인정보처리방침").foregroundStyle(Theme.text)
                                Spacer()
                                Text("수집하는 정보 없음").foregroundStyle(Theme.mutedText)
                                Image(systemName: "arrow.up.right").foregroundStyle(Theme.green)
                            }
                        }
                        Divider().overlay(Theme.raised)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("이 앱은 GNU GPL v3로 배포되는 자유 소프트웨어입니다. 소스 코드를 받아 수정·재배포할 수 있으며, 어떠한 보증도 없습니다.")
                            Text("분석·AI 대국: Stockfish 17.1 (GPLv3) · stockfishchess.org")
                            Text("기물: cburnett, Colin M.L. Burnett (GPLv2+)")
                            Text("효과음: lichess standard 세트 (AGPLv3+) · lichess.org")
                        }
                        .font(.caption).foregroundStyle(Theme.mutedText)
                    }
                    .font(.subheadline)
                    .card()
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $editingName) {
            NicknameSheet(initial: model.nickname) { model.nickname = $0 }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Theme.mutedText).padding(.horizontal, 4)
    }
}

struct MenuButtonLabel: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).opacity(0.8)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).opacity(0.7)
        }
        .padding(.horizontal, 18)
    }
}

struct NicknameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    let onSave: (String) -> Void

    init(initial: String, onSave: @escaping (String) -> Void) {
        _draft = State(initialValue: initial)
        self.onSave = onSave
    }

    private var trimmed: String {
        String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("닉네임").font(.title2.bold()).foregroundStyle(Theme.text)
            Text("근처 기기의 방 목록과 대국 기록에 표시됩니다. 이 기기에 저장됩니다.")
                .font(.footnote).foregroundStyle(Theme.mutedText)
            TextField("닉네임", text: $draft)
                .font(.title3)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                .foregroundStyle(Theme.text)
                .submitLabel(.done)
                .onSubmit(save)
            Button("저장", action: save)
                .buttonStyle(ChunkyButtonStyle())
                .disabled(trimmed.isEmpty)
            Spacer()
        }
        .padding(24)
        .background(Theme.surface.ignoresSafeArea())
        .presentationDetents([.height(320)])
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        onSave(trimmed)
        dismiss()
    }
}

// MARK: - Lobby

struct LobbyView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var peer: PeerSession
    @State private var colorChoice: ColorChoice = .white
    @AppStorage("nearbyTime") private var timeID = TimeControl(base: 600, increment: 0).id

    private var isConnecting: Bool {
        if case .connecting = peer.status { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "근처 친구와 대국") { model.backToMenu() }
            ScrollView {
                VStack(spacing: 14) {
                    hostCard
                    joinCard
                    if let error = peer.lastError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Theme.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ConnectionLogView(peer: peer)
                    Text("한 사람이 방을 열고, 다른 사람이 ‘방 찾기’에서 참가하세요. 두 기기 모두 Wi-Fi가 켜져 있어야 합니다(네트워크 연결은 필요 없음).")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear {
            if peer.status == .idle { peer.startBrowsing() }
        }
    }

    private var hostCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("방 만들기").font(.headline).foregroundStyle(Theme.text)
            if peer.status == .hosting {
                HStack(spacing: 12) {
                    ProgressView().tint(Theme.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("상대가 참가하기를 기다리는 중…").foregroundStyle(Theme.text)
                        Text("방 이름: \(peer.myPeerID.displayName) · \((TimeControl(id: timeID) ?? .unlimited).longLabel)")
                            .font(.caption).foregroundStyle(Theme.mutedText)
                    }
                }
                Button("방 닫기") { peer.cancelHosting() }
                    .buttonStyle(ChunkyButtonStyle(kind: .secondary, height: 46))
            } else {
                ColorChoicePicker(selection: $colorChoice)
                TimeControlField(selection: TimeControl.binding($timeID, default: .unlimited))
                Button("방 열기") {
                    peer.host(as: colorChoice.resolve(), timeControl: TimeControl(id: timeID) ?? .unlimited)
                }
                    .buttonStyle(ChunkyButtonStyle())
                    .disabled(isConnecting)
            }
        }
        .card()
    }

    private var joinCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("방 찾기").font(.headline).foregroundStyle(Theme.text)
                Spacer()
                if peer.status == .browsing { ProgressView().tint(Theme.secondaryText) }
            }
            switch peer.status {
            case .hosting:
                Text("방을 연 동안에는 다른 방을 찾지 않습니다.").font(.subheadline).foregroundStyle(Theme.mutedText)
            case .connecting(let name):
                HStack(spacing: 12) {
                    ProgressView().tint(Theme.green)
                    Text("\(name)님에게 연결하는 중…").foregroundStyle(Theme.text)
                }
            default:
                if peer.foundPeers.isEmpty {
                    Text("근처에서 열린 방을 찾는 중…").font(.subheadline).foregroundStyle(Theme.mutedText)
                } else {
                    ForEach(peer.foundPeers, id: \.self) { found in
                        HStack(spacing: 12) {
                            Avatar(name: found.displayName, color: .black, size: 38)
                            Text(found.displayName).font(.headline).foregroundStyle(Theme.text)
                            Spacer()
                            Button("참가") { peer.join(found) }
                                .buttonStyle(ChunkyButtonStyle(height: 38))
                                .frame(width: 84)
                        }
                    }
                }
            }
        }
        .card()
    }
}

struct ConnectionLogView: View {
    @ObservedObject var peer: PeerSession

    var body: some View {
        if !peer.log.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(peer.log.enumerated()), id: \.offset) { _, line in
                        Text(line)
                    }
                }
                .font(.caption.monospaced())
                .foregroundStyle(Theme.mutedText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(.top, 6)
            } label: {
                Text("연결 기록").font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
            .tint(Theme.secondaryText)
        }
    }
}

// MARK: - Shared pieces

enum ColorChoice: String, CaseIterable, Identifiable {
    case white, random, black
    var id: Self { self }

    var label: String {
        switch self {
        case .white: return "백 (선공)"
        case .random: return "무작위"
        case .black: return "흑"
        }
    }

    func resolve() -> PieceColor {
        switch self {
        case .white: return .white
        case .black: return .black
        case .random: return Bool.random() ? .white : .black
        }
    }
}

struct ColorChoicePicker: View {
    @Binding var selection: ColorChoice

    var body: some View {
        HStack(spacing: 10) {
            ForEach(ColorChoice.allCases) { choice in
                Button { selection = choice } label: {
                    VStack(spacing: 6) {
                        switch choice {
                        case .white: PieceView(piece: Piece(type: .king, color: .white), size: 34)
                        case .black: PieceView(piece: Piece(type: .king, color: .black), size: 34)
                        case .random: Image(systemName: "shuffle").font(.system(size: 22, weight: .bold))
                                .frame(height: 40).foregroundStyle(Theme.secondaryText)
                        }
                        Text(choice.label).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, minHeight: 80)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.raised))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(selection == choice ? Theme.green : Color.clear, lineWidth: 2.5))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Computer setup

struct ComputerSetupView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("computerLevel") private var levelNumber = 3
    @AppStorage("computerColor") private var colorChoice: ColorChoice = .white
    @AppStorage("computerTime") private var timeID = TimeControl.unlimited.id

    private var level: ComputerLevel { ComputerLevel.level(levelNumber) }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "Stockfish와 대국") { model.backToMenu() }
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("난이도").font(.headline).foregroundStyle(Theme.text)
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(ComputerLevel.all, id: \.number) { item in
                                Button { levelNumber = item.number } label: {
                                    VStack(spacing: 4) {
                                        Text("\(item.number)").font(.title2.weight(.bold))
                                        Text(item.name).font(.caption2.weight(.semibold))
                                    }
                                    .foregroundStyle(levelNumber == item.number ? Color.white : Theme.secondaryText)
                                    .frame(maxWidth: .infinity, minHeight: 62)
                                    .background(RoundedRectangle(cornerRadius: 10)
                                        .fill(levelNumber == item.number ? Theme.green : Theme.raised))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "cpu").foregroundStyle(Theme.green)
                            Text("레벨 \(level.number) · \(level.name)").foregroundStyle(Theme.text)
                            Spacer()
                            Text(level.detail).font(.caption).foregroundStyle(Theme.mutedText)
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 14) {
                        Text("내 기물 색").font(.headline).foregroundStyle(Theme.text)
                        ColorChoicePicker(selection: $colorChoice)
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 14) {
                        Text("시간").font(.headline).foregroundStyle(Theme.text)
                        TimeControlField(selection: TimeControl.binding($timeID, default: .unlimited))
                    }
                    .card()

                    Button("대국 시작") {
                        model.startComputerGame(level: level, color: colorChoice.resolve(),
                                                timeControl: TimeControl(id: timeID) ?? .unlimited)
                    }
                        .buttonStyle(ChunkyButtonStyle())

                    Text("Stockfish는 기기 안에서 실행됩니다. 시간 제한이 없는 대국에서는 ‘무르기’로 마지막 수를 되돌릴 수 있습니다.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Local setup

struct LocalSetupView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("localTime") private var timeID = TimeControl.unlimited.id
    @AppStorage("localOrientation") private var orientation: LocalOrientation = .fixed
    @AppStorage("localManualClock") private var manualClock = false

    private var timeControl: TimeControl { TimeControl(id: timeID) ?? .unlimited }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: "한 기기에서 2인 대국") { model.backToMenu() }
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("체스판 방향").font(.headline).foregroundStyle(Theme.text)
                        Picker("체스판 방향", selection: $orientation) {
                            ForEach(LocalOrientation.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Text(orientation.detail).font(.caption).foregroundStyle(Theme.mutedText)
                    }
                    .card()

                    VStack(alignment: .leading, spacing: 14) {
                        Text("시간").font(.headline).foregroundStyle(Theme.text)
                        TimeControlField(selection: TimeControl.binding($timeID, default: .unlimited))
                        // Meant for an iPad lying flat between the players; not offered on iPhone.
                        if orientation == .faceToFace && UIDevice.current.userInterfaceIdiom == .pad {
                            Divider().overlay(Theme.raised)
                            Toggle(isOn: $manualClock) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("체스 타이머 직접 누르기").foregroundStyle(Theme.text)
                                    Text(timeControl.isTimed
                                         ? "판 옆에 큰 시계를 둡니다. 수를 둔 뒤 자기 쪽 시계를 눌러야 상대 시계가 흐릅니다. 기보는 숨겨집니다."
                                         : "시간 제한을 고르면 켤 수 있습니다.")
                                        .font(.caption).foregroundStyle(Theme.mutedText)
                                }
                            }
                            .tint(Theme.green)
                            .disabled(!timeControl.isTimed)
                        }
                    }
                    .card()

                    Button("대국 시작") {
                        model.startLocalGame(timeControl: timeControl, orientation: orientation,
                                             manualClock: manualClock && timeControl.isTimed && orientation == .faceToFace
                                                 && UIDevice.current.userInterfaceIdiom == .pad)
                    }
                    .buttonStyle(ChunkyButtonStyle())
                    Text("백이 첫 수를 둔 뒤부터 시계가 흐릅니다.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
    }
}
