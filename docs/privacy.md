---
title: 개인정보처리방침
---

# 개인정보처리방침 — Offline Chess (오프라인 체스)

시행일: 2026년 12월 7일

Offline Chess는 **개인정보를 수집하지 않습니다.** 개발자는 앱을 통해 어떤 데이터도 받거나 저장하지 않으며,
광고, 분석 도구, 추적 기능이 없고 서버도 운영하지 않습니다.

## 기기 안에만 저장되는 정보

다음 정보는 사용자의 기기 안에만 저장되며 외부로 전송되지 않습니다.

- 닉네임, 효과음·진동·이동 속도 같은 설정
- 대국 기록(기보, 결과, 날짜)과 Stockfish 분석 결과
- 근거리 대국 상대를 구분하기 위한 기기 식별자(앱이 만든 임의의 값, 키체인에 저장)와 상대의 닉네임

앱을 삭제하면 기기 식별자를 제외한 정보가 함께 삭제됩니다. 기기 식별자는 키체인에 남을 수 있으며,
다시 설치했을 때 같은 상대로 인식하는 용도로만 쓰입니다.

## 근거리 대국에서 주고받는 정보

근거리 대국을 하면 Apple의 MultipeerConnectivity로 **가까이 있는 상대 기기와 직접** 다음 정보를 주고받습니다.
인터넷이나 서버를 거치지 않습니다.

- 닉네임, 앱이 만든 기기 식별자
- 둔 수, 남은 시간, 무승부 제안·기권 같은 대국 진행 정보

이 기능을 쓰려면 iOS의 ‘로컬 네트워크’ 접근 허용이 필요합니다.

## 어린이의 개인정보

이 앱은 누구에게서도 개인정보를 수집하지 않습니다.

## 변경과 문의

이 방침이 바뀌면 이 페이지에 게시합니다. 문의는 [GitHub 이슈](https://github.com/0x51018/NearbyChess/issues)로 남겨 주세요.

---

# Privacy Policy — Offline Chess

Effective December 7, 2026. Offline Chess **does not collect any personal data**. It has no ads, analytics, tracking or servers.
Your nickname, settings, game history and an app-generated device identifier stay on your device. During nearby play, your
nickname, that identifier and game moves are exchanged directly with the nearby opponent's device over Apple's
MultipeerConnectivity, without going through the internet. Contact: [GitHub issues](https://github.com/0x51018/NearbyChess/issues).
