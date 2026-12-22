# 나라장터 IT 입찰공고 알리미

30분마다 나라장터 **용역** 입찰공고를 조회해서, **IT 개발·구축** 공고 중 **서울 업체가 참가할 수 있는(서울 또는 전국)** 새 공고를 팀 메신저로 보냅니다. 모은 공고는 `docs/` 페이지(GitHub Pages)에서 검색할 수 있습니다.

## 설정 (GitHub → Settings → Secrets and variables → Actions)

| Secret | 설명 |
|---|---|
| `G2B_SERVICE_KEY` | 공공데이터포털 일반 인증키 (Decoding) — 필수 |
| `SLACK_WEBHOOK_URL` | Slack Incoming Webhook (선택) |
| `DISCORD_WEBHOOK_URL` | Discord 채널 Webhook (선택) |
| `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID` | 텔레그램 봇 (선택) |

메신저 Secret은 설정한 것 모두로 보냅니다.

## 필터 조정 (`config.json`)

- `include_maintenance`: `true`로 바꾸면 정보시스템 **유지관리·운영** 공고도 받습니다 (하루 수십 건 늘어남).
- `keywords`: 공고명에 들어 있으면 IT 공고로 보는 단어.
- `exclude_keywords`: 공고명에 들어 있으면 제외할 단어.
- `region`: 참가가능지역 제한이 있을 때 이 지역이 포함돼야 알림.

## 로컬 실행

```sh
echo 'G2B_SERVICE_KEY=발급받은키' > .env
DRY_RUN=1 python3 alert.py   # 보내지 않고 화면에 출력만
```

참고: 공공데이터포털 개발계정은 기능별 하루 1,000회 호출 제한이 있습니다. 30분 간격이면 하루 약 100~300회를 씁니다. 활용기간은 2028-12-21까지입니다.

## iOS 앱 하이나우 (`ios/`)

팀 알림 앱 **하이나우**(SwiftUI). 입찰 공고는 GitHub Pages의 `bids.json`, 대시보드 장애 · 사내 공지 · 홈페이지 문의는 `alerts.json`을 읽습니다. 푸시는 종류별 Firebase Cloud Messaging 토픽으로 받아서 기기 토큰을 모으는 서버가 필요 없습니다.

| 종류 | 토픽 | 피드 |
|---|---|---|
| 입찰 | `g2b-bids` | `docs/bids.json` (alert.py가 갱신) |
| 대시보드 장애 | `hinow-dash` | `docs/alerts.json` |
| 사내 공지 | `hinow-notice` | `docs/alerts.json` |
| 홈페이지 문의 | `hinow-web` | `docs/alerts.json` |

화면: 온보딩(이름 · 프로필 사진 · 받을 알림 · 알림 허용) → 나우 / 일정 / 검색 / MY. 대시보드 장애를 "내가 볼게요"로 맡으면 잠금화면과 다이내믹 아일랜드에 장애 카드(Live Activity)가 뜨고, 푸시에는 알림 서비스 확장이 3D 아이콘 썸네일을 붙입니다.

`alerts.json` 한 건의 모양:

```json
{"id": "dash-20261222-1302", "kind": "dash", "level": "urgent",
 "title": "반디온 센서 신호 없음", "body": "서울 3구역 · 센서 12/48",
 "source": "반디온", "posted": "2026-12-22 13:02",
 "metrics": [{"label": "센서", "value": "12/48"}],
 "events": [{"time": "13:02", "text": "센서 신호 끊김 감지"}]}
```

`kind`는 `dash` · `notice` · `web`, `level`이 `urgent`면 빨간 긴급으로 보입니다. 이 종류의 푸시를 보낼 때는 `apns.payload.aps`에 `"category": "HINOW_ALERT"`, `"mutable-content": 1`, `data`에 `id` · `kind` · `level`을 넣어 주세요. 긴급 장애는 `"interruption-level": "time-sensitive"`로 보내면 집중 모드 중에도 울립니다.

처리 상태("내가 볼게요" · "해결됐어요")는 아직 각자 기기에만 저장됩니다. 팀원끼리 공유하려면 상태 저장 서버가 있어야 합니다.

1. `ios/project.yml`의 `DEVELOPMENT_TEAM`에 Team ID 입력. 앱 ID에 Push Notifications · Time Sensitive Notifications 기능이 켜집니다(자동 서명). 확장 번들 ID: `com.innohi.g2balert.widgets`, `com.innohi.g2balert.notify`
2. Firebase 콘솔에서 받은 `GoogleService-Info.plist`를 `ios/G2BAlert/`에 넣기 (공개 저장소라 커밋하지 않음)
3. `cd ios && xcodegen generate` → `G2BAlert.xcodeproj` 열기 → 실행 / Archive → TestFlight
4. 저장소 Secret `FCM_SERVICE_ACCOUNT`에 Firebase 서비스 계정 키 JSON 등록
5. Actions → "나라장터 입찰공고 알림" → Run workflow → "테스트 알림만 보내기" 체크로 확인

## 하이나우 추가 기능 (2026-12)

| 기능 | 파일 | 필요한 비밀값 (GitHub Secrets) |
|---|---|---|
| 지원사업 공고 (기업마당 · K-Startup) | `alert.py` · `config.json`의 `grants` | `BIZINFO_API_KEY` (기업마당), K-Startup은 `G2B_SERVICE_KEY` + 공공데이터포털 활용신청 |
| 3줄 요약 (나라장터 첨부 · 크몽 본문 · 지원사업 개요) | `alert.py` · `config.json`의 `summary` | `ANTHROPIC_API_KEY` |
| '고려' 건 마감 D-3·D-1 리마인더 | `alert.py`의 `remind` | `FCM_SERVICE_ACCOUNT` (Firestore 읽기 겸용) |
| 대시보드 모니터 (장애 · 갱신 멈춤 · 인증서) | `monitor.py` · `.github/workflows/monitor.yml` · `config.json`의 `monitor` | `FCM_SERVICE_ACCOUNT` |
| 정시 실행 (GitHub 예약 실행 지연 보완) | `functions/index.js`의 `kick` | Firebase 비밀값 `GH_DISPATCH_TOKEN` (이 저장소 Actions 쓰기 권한) |

키가 없으면 그 기능만 건너뛰고 나머지는 그대로 돕니다. QA 기록은 `qa/QA_SHEET.md`.
