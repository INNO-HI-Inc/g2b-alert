"""나라장터 신규 용역 입찰공고 알리미.

최근 N시간 동안 등록된 용역 공고를 조회해 IT 관련 + 참가가능지역(서울/전국) 조건에 맞는
새 공고만 팀 메신저로 보내고, docs/bids.json(공고 목록 페이지)과 data/seen.json(중복 방지)을 갱신한다.

환경변수
  G2B_SERVICE_KEY      공공데이터포털 일반 인증키 (Decoding 값)
  SLACK_WEBHOOK_URL    (선택) Slack Incoming Webhook
  DISCORD_WEBHOOK_URL  (선택) Discord Webhook
  TELEGRAM_BOT_TOKEN / TELEGRAM_CHAT_ID  (선택) 텔레그램 봇
  DRY_RUN=1            메시지를 보내지 않고 화면에만 출력, 파일도 저장하지 않음
"""
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent
KST = ZoneInfo("Asia/Seoul")
BASE = "https://apis.data.go.kr/1230000/ad/BidPublicInfoService02"
CFG = json.loads((ROOT / "config.json").read_text(encoding="utf-8"))
SEEN_PATH = ROOT / "data" / "seen.json"
BIDS_PATH = ROOT / "docs" / "bids.json"
DRY_RUN = os.environ.get("DRY_RUN") == "1"


def load_dotenv():
    env = ROOT / ".env"
    if env.exists():
        for line in env.read_text().splitlines():
            if "=" in line and not line.lstrip().startswith("#"):
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip())


def http_get(url, retries=4):
    for i in range(retries):
        try:
            with urllib.request.urlopen(url, timeout=60) as r:
                return r.read().decode("utf-8")
        except (urllib.error.URLError, TimeoutError, OSError) as e:  # 연결 끊김(RemoteDisconnected)도 재시도
            if i == retries - 1:
                raise
            print(f"  재시도 {i + 1}: {e}", file=sys.stderr)
            time.sleep(5 * (i + 1))


def fetch_all(op, begin, end):
    """기간 내 전체 항목을 페이지를 넘기며 가져온다."""
    key = os.environ["G2B_SERVICE_KEY"]
    items, page = [], 1
    while True:
        q = urllib.parse.urlencode({
            "serviceKey": key, "pageNo": page, "numOfRows": 999, "type": "json",
            "inqryDiv": 1, "inqryBgnDt": begin, "inqryEndDt": end,
        })
        raw = http_get(f"{BASE}/{op}?{q}")
        try:
            body = json.loads(raw)["response"]["body"]
        except (ValueError, KeyError):
            raise RuntimeError(f"{op} 응답 오류: {raw[:300]}")
        batch = body.get("items") or []
        items += batch
        if not batch or len(items) >= int(body.get("totalCount", 0)):
            return items
        page += 1


def is_it(bid):
    """IT 개발 공고인지 판단. 1) 공공조달 세부분류 2) 공고명 키워드 순으로 본다."""
    title = bid.get("bidNtceNm", "")
    up = title.upper()
    cls = bid.get("pubPrcrmntClsfcNm", "").strip()
    lrg = bid.get("pubPrcrmntLrgClsfcNm", "").strip()
    maint_ok = CFG["include_maintenance"]

    if any(x in title for x in CFG["exclude_keywords"]):
        return False
    is_maint = any(k in title for k in CFG["maintenance_keywords"]) and not any(w in title for w in CFG["dev_words"])
    if not maint_ok and is_maint:
        return False
    if cls in CFG["dev_classes"]:
        return True
    if cls in CFG["maintenance_classes"]:
        return maint_ok
    if lrg in CFG["exclude_large_classes"]:
        return False
    if lrg == "ICT 서비스" or bid.get("infoBizYn") == "Y":
        return True
    return any(k.upper() in up for k in CFG["keywords"])


def won(v):
    try:
        n = int(float(v or 0))
    except ValueError:
        return "-"
    if n <= 0:
        return "-"
    return f"{n / 1e8:,.1f}억원" if n >= 1e8 else f"{n / 1e4:,.0f}만원"


def to_record(bid, regions):
    return {
        "no": bid["bidNtceNo"],
        "ord": bid["bidNtceOrd"],
        "kind": bid.get("ntceKindNm", ""),
        "title": bid.get("bidNtceNm", "").strip(),
        "org": bid.get("dminsttNm") or bid.get("ntceInsttNm", ""),
        "ntceOrg": bid.get("ntceInsttNm", ""),
        "price": bid.get("presmptPrce") or "",
        "budget": bid.get("asignBdgtAmt") or "",
        "method": bid.get("cntrctCnclsMthdNm", ""),
        "award": bid.get("sucsfbidMthdNm", ""),
        "cls": bid.get("pubPrcrmntClsfcNm", ""),
        "posted": bid.get("bidNtceDt", ""),
        "close": bid.get("bidClseDt", ""),
        "open": bid.get("opengDt", ""),
        "regions": regions or ["전국"],
        "url": bid.get("bidNtceDtlUrl") or bid.get("bidNtceUrl", ""),
    }


KMONG_API = "https://kmong.com/api/custom-project/v1/requests"


def fetch_kmong(now):
    """크몽 엔터프라이즈 의뢰 최신 목록 (공개 API). 설정한 카테고리만, 상주는 기본 제외."""
    kc = CFG.get("kmong") or {}
    if not kc.get("enabled"):
        return []
    out = []
    for page in range(1, int(kc.get("pages", 5)) + 1):
        req = urllib.request.Request(f"{KMONG_API}?page={page}", headers={"User-Agent": "Mozilla/5.0 (g2b-alert)"})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                data = json.load(r)
        except Exception as e:
            print(f"  크몽 조회 실패(page {page}): {e}", file=sys.stderr)
            break
        for q in data.get("requests", []):
            cat = q.get("category") or {}
            if cat.get("cat1") not in kc.get("cat1", [6]):
                continue
            if kc.get("skip_resident", True) and q.get("project_type") == "RESIDENT":
                continue
            if q.get("status") != "APPROVAL":
                continue
            out.append(q)
        time.sleep(0.5)
    return out


def kmong_record(q, now, prev=None):
    days_left = int(q.get("deadline") or 0)
    close = (now + timedelta(days=days_left)).strftime("%Y-%m-%d 23:59")
    kind = "상주" if q.get("project_type") == "RESIDENT" else "외주"
    return {
        "no": f"KM{q['id']}",
        "ord": "000",
        "kind": f"크몽 {kind}",
        "title": (q.get("title") or "").strip(),
        "org": "크몽 · " + ((q.get("category") or {}).get("cat2_name") or ""),
        "ntceOrg": "크몽",
        "price": str(q.get("amount") or ""),
        "budget": "",
        "method": f"작업기간 {q.get('days')}일 · 지원 {q.get('proposal_count', 0)}명",
        "award": "",
        "cls": q.get("breadcrumb", ""),
        "posted": prev["posted"] if prev else now.strftime("%Y-%m-%d %H:%M"),
        "close": close,
        "open": "",
        "regions": ["온라인"],
        "url": f"https://kmong.com/enterprise/requests/{q['id']}",
    }


def message(r, update=False):
    head = f"🔁 [{r['kind']}]" if update else ("🆕" if r["kind"] == "등록공고" else f"🆕 [{r['kind']}]")
    price = won(r["price"]) if won(r["price"]) != "-" else won(r["budget"])
    return (
        f"{head} {r['title']}\n"
        f"• 수요기관: {r['org']}\n"
        f"• 추정가격: {price} · {r['method']}\n"
        f"• 입찰마감: {r['close'][:16]} · 지역: {', '.join(r['regions'])}\n"
        f"{r['url']}"
    )


_fcm = {}


def fcm_send(rec, update):
    """FCM 토픽으로 iOS 앱에 푸시. FCM_SERVICE_ACCOUNT = 서비스 계정 키 JSON 전체."""
    if "token" not in _fcm:
        from google.oauth2 import service_account
        import google.auth.transport.requests
        info = json.loads(os.environ["FCM_SERVICE_ACCOUNT"])
        creds = service_account.Credentials.from_service_account_info(
            info, scopes=["https://www.googleapis.com/auth/firebase.messaging"])
        creds.refresh(google.auth.transport.requests.Request())
        _fcm.update(token=creds.token, project=info["project_id"])
    price = won(rec["price"]) if won(rec["price"]) != "-" else won(rec["budget"])
    # 잠금화면에서 한눈에: 제목 = 공고명, 부제 = 마감 · 금액, 본문 = 기관 · 지역
    try:
        c = datetime.strptime(rec["close"][:16], "%Y-%m-%d %H:%M")
        close = f"{c.month}/{c.day}({'월화수목금토일'[c.weekday()]}) {c:%H:%M} 마감"
    except ValueError:
        close = "마감 미정"
    head = "정정" if update else ("새 입찰" if rec["kind"] == "등록공고" else rec["kind"])
    title = rec["title"]
    subtitle = f"{head} · {close} · {price}"
    body = f"{rec['org']} · {', '.join(rec.get('regions') or []) or '지역 미정'}"
    payload = {"message": {
        "topic": os.environ.get("FCM_TOPIC", "g2b-bids"),
        "notification": {"title": title, "body": f"{subtitle}\n{body}"},
        "data": {"url": rec["url"], "no": rec["no"], "id": rec["no"], "kind": "bid"},
        "apns": {"payload": {"aps": {
            "alert": {"title": title, "subtitle": subtitle, "body": body},
            "sound": "default",
            "thread-id": "hinow-bid",
            "category": "HINOW_ALERT",
            "mutable-content": 1,
        }}},
    }}
    req = urllib.request.Request(
        f"https://fcm.googleapis.com/v1/projects/{_fcm['project']}/messages:send",
        json.dumps(payload).encode(),
        {"Content-Type": "application/json", "Authorization": f"Bearer {_fcm['token']}"})
    urllib.request.urlopen(req, timeout=30).read()


def send(rec, update=False):
    text = message(rec, update)
    if DRY_RUN:
        print("----\n" + text)
        return

    def post(url, payload):
        req = urllib.request.Request(url, json.dumps(payload).encode(), {"Content-Type": "application/json"})
        urllib.request.urlopen(req, timeout=30).read()

    channels = []
    if os.environ.get("FCM_SERVICE_ACCOUNT"):
        channels.append(("앱 푸시", lambda: fcm_send(rec, update)))
    if os.environ.get("SLACK_WEBHOOK_URL"):
        channels.append(("Slack", lambda: post(os.environ["SLACK_WEBHOOK_URL"], {"text": text})))
    if os.environ.get("DISCORD_WEBHOOK_URL"):
        channels.append(("Discord", lambda: post(os.environ["DISCORD_WEBHOOK_URL"], {"content": text[:2000]})))
    if os.environ.get("TELEGRAM_BOT_TOKEN") and os.environ.get("TELEGRAM_CHAT_ID"):
        channels.append(("Telegram", lambda: post(
            f"https://api.telegram.org/bot{os.environ['TELEGRAM_BOT_TOKEN']}/sendMessage",
            {"chat_id": os.environ["TELEGRAM_CHAT_ID"], "text": text, "disable_web_page_preview": True})))
    if not channels:
        print("----(알림 채널 미설정)\n" + text)
    for name, fn in channels:
        try:
            fn()
        except Exception as e:  # 한 채널이 실패해도 기록 저장은 계속
            body = e.read().decode()[:300] if hasattr(e, "read") else ""
            print(f"  {name} 전송 실패: {e} {body}", file=sys.stderr)
    time.sleep(0.5)


def main():
    load_dotenv()
    if os.environ.get("TEST_PUSH") == "1":  # 알림 연결 확인용: 최근 공고 1건을 다시 보냄
        latest = json.loads(BIDS_PATH.read_text(encoding="utf-8"))[0]
        print("테스트 알림:", latest["title"])
        send(latest)
        return
    now = datetime.now(KST)
    begin = (now - timedelta(hours=int(os.environ.get("LOOKBACK_HOURS", CFG["lookback_hours"])))).strftime("%Y%m%d%H%M")
    end = now.strftime("%Y%m%d%H%M")

    seen = json.loads(SEEN_PATH.read_text()) if SEEN_PATH.exists() else {}
    first_run = not seen and not DRY_RUN
    bids_db = json.loads(BIDS_PATH.read_text(encoding="utf-8")) if BIDS_PATH.exists() else []
    by_no = {b["no"]: b for b in bids_db}

    # 나라장터가 응답하지 않아도 크몽 수집·기록 저장은 계속한다
    try:
        bids = fetch_all("getBidPblancListInfoServc02", begin, end)
        cands = [b for b in bids if is_it(b)]
        region_map = {}
        if cands:
            for r in fetch_all("getBidPblancListInfoPrtcptPsblRgn02", begin, end):
                region_map.setdefault(r["bidNtceNo"], set()).add(r["prtcptPsblRgnNm"].strip())
    except Exception as e:
        print(f"  나라장터 조회 실패, 이번 회차는 건너뜀: {e}", file=sys.stderr)
        bids, cands, region_map = [], [], {}
    print(f"[{now:%m-%d %H:%M}] 용역 {len(bids)}건 → IT {len(cands)}건 조회 ({begin}~{end})")

    new_cnt = upd_cnt = 0
    for b in sorted(cands, key=lambda x: (x.get("bidNtceDt", ""), x["bidNtceOrd"])):
        no, ord_ = b["bidNtceNo"], b["bidNtceOrd"]
        regions = sorted(region_map.get(no, []))
        if regions and not any(CFG["region"] in g for g in regions):
            continue
        rec = to_record(b, regions)
        if no in seen:
            if ord_ > seen[no]:  # 이미 알린 공고의 변경/취소
                seen[no] = ord_
                by_no[no] = rec
                if not first_run:
                    send(rec, update=True); upd_cnt += 1
            continue
        if b.get("ntceKindNm") in CFG["skip_kinds"]:
            continue
        seen[no] = ord_
        by_no[no] = rec
        if not first_run:
            send(rec); new_cnt += 1

    # 크몽 엔터프라이즈 의뢰
    km_first = not any(k.startswith("KM") for k in seen)
    km_new = 0
    km = fetch_kmong(now)
    for q in km:
        no = f"KM{q['id']}"
        rec = kmong_record(q, now, by_no.get(no))
        by_no[no] = rec  # 지원자 수·남은 기간은 매번 갱신
        if no in seen:
            continue
        seen[no] = "000"
        if not (first_run or km_first):
            send(rec); km_new += 1
    if km:
        print(f"크몽 의뢰 {len(km)}건 확인, 신규 {km_new}건 알림" + (" (첫 실행: 기록만)" if km_first else ""))

    if first_run:
        print(f"첫 실행: 기존 공고 {len(by_no)}건은 알림 없이 기록만 했습니다.")
    print(f"신규 {new_cnt}건, 변경/취소 {upd_cnt}건 알림")

    if DRY_RUN:
        return
    cutoff = (now - timedelta(days=CFG["keep_days"])).strftime("%Y-%m-%d")
    keep = sorted((r for r in by_no.values() if r["posted"][:10] >= cutoff), key=lambda r: r["posted"], reverse=True)
    keep_nos = {r["no"] for r in keep}
    live = {b["bidNtceNo"] for b in cands} | {f"KM{q['id']}" for q in km}
    seen = {k: v for k, v in seen.items() if k in keep_nos or k in live}
    SEEN_PATH.parent.mkdir(exist_ok=True)
    SEEN_PATH.write_text(json.dumps(seen, ensure_ascii=False, indent=0))
    BIDS_PATH.write_text(json.dumps(keep, ensure_ascii=False, indent=1), encoding="utf-8")
    (ROOT / "docs" / "updated.txt").write_text(now.strftime("%Y-%m-%d %H:%M"))


if __name__ == "__main__":
    main()
