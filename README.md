# 근거리 체스 (Nearby Chess)

인터넷이나 공유기 없이 근처 iPad·iPhone끼리 체스를 두는 SwiftUI 앱.

- **근거리 대국** — MultipeerConnectivity(기기 간 Wi-Fi). 두 기기 모두 Wi-Fi만 켜져 있으면 된다.
- **한 기기 2인 대국**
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

## 라이선스 참고

| 구성 요소 | 출처 | 라이선스 |
|---|---|---|
| Stockfish 17.1 (분석·AI 대국) | stockfishchess.org — 저장소에 포함하지 않고 빌드 때 받음 | GPLv3 |
| 기물 그래픽 `Resources/Assets.xcassets/Pieces` | cburnett, Colin M.L. Burnett (lichess 경유) | GPLv2+ |
| 효과음 `Resources/Sounds` | lichess `public/sound/standard` (Move, Capture, GenericNotify를 CAF로 변환) | AGPLv3+ |

빌드된 앱은 위 구성 요소를 포함하므로 배포할 때는 GPLv3·AGPLv3 조건을 따라야 한다.
