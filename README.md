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
