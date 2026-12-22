"""하이나우 대시보드 모니터: 회사 서비스가 죽거나, 데이터 갱신이 멈추거나, 인증서가 곧 만료되면 알린다.

config.json의 monitor.targets를 차례로 점검하고
  - 연속 fail_threshold번 실패하면 긴급 알림(대시보드 장애)을 docs/alerts.json에 올리고 푸시
  - 다시 정상이 되면 같은 알림에 '복구' 기록을 남기고 복구 푸시
  - 인증서 만료가 cert_warn_days일 안으로 다가오면 하루 한 번 주의 알림
상태는 data/monitor.json에 남긴다.

환경변수: FCM_SERVICE_ACCOUNT(선택), DRY_RUN=1
"""
import json
import os
import socket
import ssl
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent
KST = ZoneInfo("Asia/Seoul")
CFG = json.loads((ROOT / "config.json").read_text(encoding="utf-8"))["monitor"]
STATE_PATH = ROOT / "data" / "monitor.json"
ALERTS_PATH = ROOT / "docs" / "alerts.json"
DRY_RUN = os.environ.get("DRY_RUN") == "1"


def probe(t):
    """한 대상 점검 → (ok, 이유, 응답코드, 걸린 ms)."""
    start = time.monotonic()
    req = urllib.request.Request(t["url"], headers={"User-Agent": "Mozilla/5.0 (hinow-monitor)", "Cache-Control": "no-cache"})
    try:
        with urllib.request.urlopen(req, timeout=t.get("timeout", 20)) as r:
            body = r.read(400_000)
            code = r.status
    except urllib.error.HTTPError as e:
        return False, f"HTTP {e.code} 응답", str(e.code), int((time.monotonic() - start) * 1000)
    except urllib.error.URLError as e:
        reason = e.reason
        if isinstance(reason, socket.gaierror):
            return False, "도메인 주소를 찾을 수 없음(DNS)", "-", 0
        if isinstance(reason, ssl.SSLError):
            return False, f"보안 인증서 오류: {reason}", "-", 0
        return False, f"접속 실패: {reason}", "-", int((time.monotonic() - start) * 1000)
    except (TimeoutError, socket.timeout):
        return False, "응답 시간 초과", "-", int((time.monotonic() - start) * 1000)
    except OSError as e:
        return False, f"접속 실패: {e}", "-", int((time.monotonic() - start) * 1000)
    ms = int((time.monotonic() - start) * 1000)

    # 데이터 피드는 '살아 있음'만이 아니라 '최근에 갱신됨'까지 본다
    max_age = t.get("max_age_hours")
    if max_age:
        text = body.decode("utf-8", "ignore").strip()
        try:
            if t.get("fresh_text"):
                stamp = datetime.strptime(text[:16], "%Y-%m-%d %H:%M").replace(tzinfo=KST)
            else:
                raw = json.loads(text)[t["fresh_key"]]
                stamp = datetime.fromisoformat(raw.replace("Z", "+00:00"))
                if stamp.tzinfo is None:          # 시간대가 없으면 KST로 본다
                    stamp = stamp.replace(tzinfo=KST)
        except (ValueError, KeyError, TypeError):
            return False, "갱신 시각을 읽을 수 없음", str(code), ms
        age = datetime.now(timezone.utc) - stamp
        if age > timedelta(hours=max_age):
            h = int(age.total_seconds() // 3600)
            return False, f"{h}시간째 갱신이 멈춤 (마지막 {stamp.astimezone(KST):%m/%d %H:%M})", str(code), ms
    return True, "정상", str(code), ms


def cert_days_left(url):
    host = url.split("/")[2]
    ctx = ssl.create_default_context()
    with socket.create_connection((host, 443), timeout=10) as s:
        with ctx.wrap_socket(s, server_hostname=host) as ss:
            na = ss.getpeercert()["notAfter"]
    end = datetime.strptime(na, "%b %d %H:%M:%S %Y %Z").replace(tzinfo=timezone.utc)
    return (end - datetime.now(timezone.utc)).days


_g = {}


def push(alert, recovered=False):
    """대시보드 토픽으로 푸시. 장애는 집중 모드도 뚫는 time-sensitive."""
    if DRY_RUN or not os.environ.get("FCM_SERVICE_ACCOUNT"):
        print(f"  (푸시 생략) {alert['title']} · {alert['body']}")
        return
    if "token" not in _g:
        from google.oauth2 import service_account
        import google.auth.transport.requests
        info = json.loads(os.environ["FCM_SERVICE_ACCOUNT"])
        creds = service_account.Credentials.from_service_account_info(
            info, scopes=["https://www.googleapis.com/auth/firebase.messaging"])
        creds.refresh(google.auth.transport.requests.Request())
        _g.update(token=creds.token, project=info["project_id"])
    urgent = alert["level"] == "urgent" and not recovered
    title = alert["title"]
    sub = "복구됐어요" if recovered else ("긴급 · 지금 확인 필요" if urgent else "주의")
    aps = {"alert": {"title": title, "subtitle": sub, "body": alert["body"]}, "sound": "default",
           "thread-id": "hinow-dash", "category": "HINOW_ALERT", "mutable-content": 1,
           "interruption-level": "time-sensitive" if urgent else "active",
           "relevance-score": 1 if urgent else 0.5}
    payload = {"message": {
        "topic": "hinow-dash",
        "notification": {"title": title, "body": f"{sub}\n{alert['body']}"},
        "data": {"id": alert["id"], "kind": "dash", "level": alert["level"], "url": alert.get("url") or "",
                 "alert": json.dumps(alert, ensure_ascii=False)[:3000]},
        "apns": {"headers": {"apns-priority": "10"}, "payload": {"aps": aps}},
    }}
    req = urllib.request.Request(
        f"https://fcm.googleapis.com/v1/projects/{_g['project']}/messages:send", json.dumps(payload).encode(),
        {"Content-Type": "application/json", "Authorization": f"Bearer {_g['token']}"})
    try:
        urllib.request.urlopen(req, timeout=30).read()
    except Exception as e:
        print(f"  푸시 실패: {e}", file=sys.stderr)


def main():
    now = datetime.now(KST)
    stamp = now.strftime("%Y-%m-%d %H:%M")
    hm = now.strftime("%H:%M")
    state = json.loads(STATE_PATH.read_text()) if STATE_PATH.exists() else {}
    alerts = json.loads(ALERTS_PATH.read_text(encoding="utf-8")) if ALERTS_PATH.exists() else []
    by_id = {a["id"]: a for a in alerts}
    threshold = int(CFG.get("fail_threshold", 2))

    for t in CFG["targets"]:
        s = state.setdefault(t["id"], {"fails": 0, "open": None})
        ok, why, code, ms = probe(t)
        print(f"[{hm}] {t['name']}: {'정상' if ok else '실패'} · {why} · {code} · {ms}ms")

        if not ok:
            s["fails"] += 1
            if s["fails"] >= threshold and not s["open"]:
                aid = f"dash-{t['id']}-{now:%Y%m%d%H%M}"
                stale = "max_age_hours" in t and "갱신" in why
                # 접속 불가는 긴급(집중 모드 통과), 갱신 멈춤은 서비스가 살아 있으니 '주의'
                a = {"id": aid, "kind": "dash", "level": "warn" if stale else "urgent",
                     "title": f"{t['name']} {'갱신 멈춤' if stale else '접속 안 됨'}",
                     "body": why, "source": t["name"], "posted": stamp, "url": t["url"],
                     "metrics": [{"label": "응답", "value": code}, {"label": "연속 실패", "value": f"{s['fails']}회"},
                                 {"label": "점검 주소", "value": t["url"].split('/')[2]}],
                     "events": [{"time": hm, "text": f"장애 감지 · {why}"}]}
                by_id[aid] = a
                s["open"] = aid
                push(a)
            elif s["open"] and s["open"] in by_id:
                a = by_id[s["open"]]
                a["metrics"][1] = {"label": "연속 실패", "value": f"{s['fails']}회"}
        else:
            if s["open"] and s["open"] in by_id:
                a = by_id[s["open"]]
                down = datetime.strptime(a["posted"], "%Y-%m-%d %H:%M").replace(tzinfo=KST)
                mins = int((now - down).total_seconds() // 60)
                took = f"{mins // 60}시간 {mins % 60}분" if mins >= 60 else f"{mins}분"
                a["level"] = "resolved"
                a["title"] = f"{t['name']} 복구됨"
                a["body"] = f"복구됨 · {took} 동안 장애"
                a["events"].append({"time": hm, "text": f"복구 확인 · 응답 {ms}ms"})
                a["metrics"][0] = {"label": "응답", "value": code}
                a["metrics"][1] = {"label": "장애 시간", "value": took}
                push(a, recovered=True)
            s["fails"] = 0
            s["open"] = None

        # 인증서 만료 (하루 한 번)
        if ok and t["url"].startswith("https://") and s.get("cert_checked") != now.strftime("%Y-%m-%d"):
            s["cert_checked"] = now.strftime("%Y-%m-%d")
            try:
                days = cert_days_left(t["url"])
            except Exception as e:
                print(f"  인증서 확인 실패: {e}", file=sys.stderr)
                days = None
            if days is None:
                pass
            elif days <= int(CFG.get("cert_warn_days", 14)):
                # 사이트마다 경보 하나만 유지: 처음 감지할 때, 3일 이하로 들어설 때만 알린다
                level = "urgent" if days <= 3 else "warn"
                a = by_id.get(s.get("cert_open") or "")
                if not a:
                    aid = f"dash-{t['id']}-cert-{now:%Y%m%d}"
                    a = {"id": aid, "kind": "dash", "level": level, "title": "", "source": t["name"],
                         "body": "만료되면 브라우저가 '안전하지 않음'으로 막아요. 갱신해 주세요.",
                         "posted": stamp, "url": t["url"], "metrics": [],
                         "events": [{"time": hm, "text": "인증서 만료 임박 감지"}]}
                    by_id[aid] = a
                    s["cert_open"] = aid
                    notify = True
                else:
                    notify = level == "urgent" and a["level"] != "urgent"
                a["level"] = level
                a["title"] = f"{t['name']} 보안 인증서 {days}일 뒤 만료"
                a["metrics"] = [{"label": "남은 기간", "value": f"{days}일"}]
                if notify:
                    push(a)
            elif s.get("cert_open") in by_id:
                a = by_id[s.pop("cert_open")]
                a["level"] = "resolved"
                a["title"] = f"{t['name']} 보안 인증서 갱신됨"
                a["body"] = f"인증서가 갱신됐어요 · 남은 기간 {days}일"
                a["events"].append({"time": hm, "text": "인증서 갱신 확인"})
                a["metrics"] = [{"label": "남은 기간", "value": f"{days}일"}]
                push(a, recovered=True)

    # 열려 있는 장애는 위로, 오래된 기록은 30일 뒤 정리
    cutoff = (now - timedelta(days=30)).strftime("%Y-%m-%d")
    out = sorted((a for a in by_id.values() if a["posted"][:10] >= cutoff or a.get("level") == "urgent"),
                 key=lambda a: a["posted"], reverse=True)
    if DRY_RUN:
        print(json.dumps(out[:3], ensure_ascii=False, indent=1))
        return
    STATE_PATH.parent.mkdir(exist_ok=True)
    STATE_PATH.write_text(json.dumps(state, ensure_ascii=False, indent=1))
    ALERTS_PATH.write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
