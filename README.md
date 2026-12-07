# Offline Chess (오프라인 체스)

인터넷 없이, 어디서나 두는 체스. 모든 기능이 기기 안에서 동작하는 iPad·iPhone용 SwiftUI 앱.

- **근처 친구와 대국** — MultipeerConnectivity(기기 간 Wi-Fi). 공유기·인터넷 없이 두 기기의 Wi-Fi만 켜져 있으면 된다.
- **한 기기 2인 대국** — 마주 보기 모드, 실물처럼 누르는 체스 시계
- **Stockfish와 대국** — 8단계 난이도, 기기 안에서 실행
- **시간 제한** — 불렛·블리츠·래피드 전 종류
- **대국 기록** — 기기 안 JSON으로 저장, 복기 화면에서 수 단위 탐색
- **승률 변화** — 기기 안에서 Stockfish 17.1을 돌려 국면별 WDL로 백·흑 승률 그래프를 그린다
- 체스 규칙 엔진은 직접 구현(perft 검증)

## 구조

| 경로 | 내용 |
|---|---|
| `Sources/` | Swift 앱 (엔진, 네트워크, 화면) |
| `Engine/` | Stockfish를 앱 안에서 돌리는 C++ 브리지 |
| `Tests/EngineTests` | 규칙 엔진 자체 시험 (perft 등) |
| `scripts/mac.sh` | WSL/Windows에서 Mac으로 동기화·원격 실행 |
| `scripts/mac-side/` | Mac에서 실행: 시뮬레이터 빌드, 서명 archive, TestFlight 업로드, App Store Connect 조회 |

## 빌드 (Mac)

```sh
scripts/mac-side/fetch-stockfish.sh      # Stockfish 소스와 NNUE 파일을 third_party/에 받는다 (커밋하지 않음)
scripts/mac-side/build-sim.sh            # 시뮬레이터 빌드
swiftc -O Sources/ChessEngine.swift Tests/EngineTests/main.swift -o /tmp/engine-tests && /tmp/engine-tests
```

배포: `CMakeLists.txt`의 `APP_BUILD`를 올린 뒤, 로그인된 Mac Terminal에서 `scripts/mac-side/archive.command`,
이어서 `scripts/mac-side/upload.command`. API 키는 저장소 밖(`~/Private`)에만 둔다.

원격 작업: `scripts/mac.env.example`을 `scripts/mac.env`로 복사해 Mac 주소를 넣는다.

## 라이선스

이 앱은 **GNU General Public License v3.0**으로 공개한다(전문은 [`LICENSE`](LICENSE)).
Copyright (C) 2026 younhj. 이 프로그램은 자유 소프트웨어이며 GPLv3 조건에 따라 재배포·수정할 수 있다.
어떠한 보증도 없다.

함께 배포되는 구성 요소:

| 구성 요소 | 출처 | 라이선스 |
|---|---|---|
| Stockfish 17.1 (분석·AI 대국) | https://github.com/official-stockfish/Stockfish/tree/sf_17.1 — 수정 없이 사용, 빌드 때 `scripts/mac-side/fetch-stockfish.sh`로 받음. NNUE 네트워크 `nn-1c0000000000.nnue`, `nn-37f18f62d772.nnue`는 https://tests.stockfishchess.org/nns | GPLv3 |
| 기물 그래픽 `Resources/Assets.xcassets/Pieces` | cburnett, Colin M.L. Burnett (https://github.com/lichess-org/lila/tree/master/public/piece/cburnett) | GPLv2+ |
| 효과음 `Resources/Sounds` | lichess `public/sound/standard`의 Move, Capture, GenericNotify를 44.1kHz 모노 CAF로 변환 (https://github.com/lichess-org/lila) | AGPLv3+ |

AGPLv3 효과음은 GPLv3 13조에 따라 이 프로그램과 함께 배포한다.
