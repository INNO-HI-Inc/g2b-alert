"""하이나우 수집기: 나라장터 IT 입찰 · 크몽 의뢰 · 정부 지원사업(기업마당/K-Startup).

새 공고를 모아 docs/bids.json(앱이 읽는 목록)과 data/seen.json(중복 방지)을 갱신하고,
새 건은 3줄 요약을 붙여 푸시로 알린다. 팀이 '고려'로 표시한 건은 마감 D-3, D-1 아침에 다시 알린다.

환경변수
  G2B_SERVICE_KEY      공공데이터포털 인증키 (나라장터 + K-Startup 공용, Decoding 값)
  BIZINFO_API_KEY      (선택) 기업마당 지원사업 API 인증키
  ANTHROPIC_API_KEY    (선택) 3줄 요약용 Claude API 키. 없으면 요약 없이 동작
  FCM_SERVICE_ACCOUNT  (선택) Firebase 서비스 계정 키 JSON. 앱 푸시 + 고려 건 리마인더
  SLACK_WEBHOOK_URL / DISCORD_WEBHOOK_URL / TELEGRAM_BOT_TOKEN·TELEGRAM_CHAT_ID  (선택)
  DRY_RUN=1            메시지를 보내지 않고 화면에만 출력, 파일도 저장하지 않음
"""
import base64
import html
import io
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
import zlib
from datetime import datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent
KST = ZoneInfo("Asia/Seoul")
BASE = "https://apis.data.go.kr/1230000/ad/BidPublicInfoService02"
CFG = json.loads((ROOT / "config.json").read_text(encoding="utf-8"))
SEEN_PATH = ROOT / "data" / "seen.json"
REMIND_PATH = ROOT / "data" / "reminded.json"
BIDS_PATH = ROOT / "docs" / "bids.json"
DRY_RUN = os.environ.get("DRY_RUN") == "1"
UA = {"User-Agent": "Mozilla/5.0 (hinow-alert)"}


def load_dotenv():
    env = ROOT / ".env"
    if env.exists():
        for line in env.read_text().splitlines():
            if "=" in line and not line.lstrip().startswith("#"):
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip())


# 공공데이터포털·나라장터는 해외 IP(GitHub 러너)를 403·타임아웃으로 막는다.
# KR_PROXY_URL이 있으면 서울 리전 Firebase 함수(krProxy)를 거쳐 가져온다.
KR_HOSTS = ("apis.data.go.kr", "www.g2b.go.kr", "g2b.go.kr")


def via_proxy(url, headers):
    proxy, token = os.environ.get("KR_PROXY_URL"), os.environ.get("KR_PROXY_TOKEN")
    if not proxy or not token or urllib.parse.urlsplit(url).hostname not in KR_HOSTS:
        return url, headers
    if url.startswith("http://"):
        url = "https://" + url[len("http://"):]
    return proxy, {**headers, "x-hinow-token": token, "x-hinow-target": url}


def http_get(url, retries=4, raw=False, headers=None):
    url, headers = via_proxy(url, headers or UA)
    for i in range(retries):
        try:
            req = urllib.request.Request(url, headers=headers)
            with urllib.request.urlopen(req, timeout=60) as r:
                data = r.read()
                return data if raw else data.decode("utf-8")
        except (urllib.error.URLError, TimeoutError, OSError) as e:  # 연결 끊김(RemoteDisconnected)도 재시도
            if i == retries - 1:
                raise
            print(f"  재시도 {i + 1}: {e}", file=sys.stderr)
            time.sleep(5 * (i + 1))


def clean(s):
    """HTML 태그·엔티티를 걷어낸 평문."""
    s = re.sub(r"<br\s*/?>|</p>|</div>|</li>", "\n", s or "", flags=re.I)
    s = html.unescape(re.sub(r"<[^>]+>", "", s))
    return re.sub(r"[ \t\u00a0]+", " ", re.sub(r"\n\s*\n+", "\n", s)).strip()


def fmt_dt(s):
    """'20261224', '2026-12-24', '2026-12-24 10:00:00' 같은 날짜를 'YYYY-MM-DD HH:MM'으로."""
    digits = re.sub(r"\D", "", s or "")
    if len(digits) >= 12:
        return f"{digits[:4]}-{digits[4:6]}-{digits[6:8]} {digits[8:10]}:{digits[10:12]}"
    if len(digits) >= 8:
        return f"{digits[:4]}-{digits[4:6]}-{digits[6:8]}"
    return ""


# ───────────────────────── 나라장터 ─────────────────────────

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
    docs = []
    for i in range(1, 11):
        url, name = bid.get(f"ntceSpecDocUrl{i}"), bid.get(f"ntceSpecFileNm{i}")
        if url and name:
            docs.append({"name": name.strip(), "url": url.strip()})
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
        "docs": docs,
    }


# ───────────────────────── 크몽 ─────────────────────────

KMONG_API = "https://kmong.com/api/custom-project/v1/requests"


def fetch_kmong(now):
    """크몽 엔터프라이즈 의뢰 최신 목록 (공개 API). 설정한 카테고리만, 상주는 기본 제외."""
    kc = CFG.get("kmong") or {}
    if not kc.get("enabled"):
        return []
    out = []
    for page in range(1, int(kc.get("pages", 5)) + 1):
        try:
            data = json.loads(http_get(f"{KMONG_API}?page={page}", retries=2))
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


# ───────────────────────── 정부 지원사업 ─────────────────────────

BIZINFO_API = "https://www.bizinfo.go.kr/uss/rss/bizinfoApi.do"
KSTARTUP_API = "https://apis.data.go.kr/B552735/kisedKstartupService02/getAnnouncementInformation02"
REGION_TAG = re.compile(r"^\s*\[([^\]]+)\]")


def grant_relevant(title, text, region):
    """IT 회사에 맞는 지원사업인지: 제외어 → 지역 → 관심 키워드 순."""
    gc = CFG.get("grants") or {}
    blob = f"{title}\n{text}"
    if any(x in blob for x in gc.get("exclude_keywords", [])):
        return False
    ok_regions = gc.get("regions", ["서울", "전국"])
    tag = REGION_TAG.match(title)
    regions = [region] if region else ([tag.group(1)] if tag else [])
    if regions and not any(r in g for g in regions for r in ok_regions):
        return False
    up = blob.upper()
    return any(k.upper() in up for k in gc.get("keywords", []))


def fetch_bizinfo():
    key = os.environ.get("BIZINFO_API_KEY")
    gc = CFG.get("grants") or {}
    if not key or not gc.get("enabled"):
        return []
    q = urllib.parse.urlencode({"crtfcKey": key, "dataType": "json", "searchCnt": gc.get("bizinfo_count", 200)})
    try:
        data = json.loads(http_get(f"{BIZINFO_API}?{q}", retries=2))
    except Exception as e:
        print(f"  기업마당 조회 실패: {e}", file=sys.stderr)
        return []
    if "jsonArray" not in data:
        print(f"  기업마당 응답 오류: {str(data)[:200]}", file=sys.stderr)
        return []
    items = data["jsonArray"]
    if isinstance(items, dict):
        items = items.get("item") or [items]
    return items


def bizinfo_record(it, now, prev=None):
    period = it.get("reqstBeginEndDe") or ""
    dates = re.findall(r"\d{4}[-.]?\d{2}[-.]?\d{2}", period)
    close = (fmt_dt(dates[-1]) + " 18:00") if len(dates) >= 1 else ""
    url = it.get("pblancUrl") or ""
    if url.startswith("/"):
        url = "https://www.bizinfo.go.kr" + url
    tag = REGION_TAG.match(it.get("pblancNm", ""))
    field = it.get("pldirSportRealmLclasCodeNm") or "지원사업"
    target = (it.get("trgetNm") or "").strip()
    return {
        "no": f"BZ{it.get('pblancId', '')}",
        "ord": "000",
        "kind": "지원사업",
        "title": REGION_TAG.sub("", it.get("pblancNm", "")).strip(),
        "org": it.get("excInsttNm") or it.get("jrsdInsttNm") or "",
        "ntceOrg": "기업마당 · " + (it.get("jrsdInsttNm") or ""),
        "price": "",
        "budget": "",
        "method": " · ".join(x for x in [field, target] if x),
        "award": "",
        "cls": field,
        "posted": prev["posted"] if prev else (fmt_dt(it.get("creatPnttm")) or now.strftime("%Y-%m-%d %H:%M"))[:16],
        "close": close,
        "open": "",
        "regions": [tag.group(1)] if tag else ["전국"],
        "url": url,
    }


def fetch_kstartup():
    key = os.environ.get("G2B_SERVICE_KEY")
    gc = CFG.get("grants") or {}
    if not key or not gc.get("enabled") or not gc.get("kstartup", True):
        return []
    q = urllib.parse.urlencode({
        "serviceKey": key, "page": 1, "perPage": gc.get("kstartup_count", 100), "returnType": "json",
        "cond[rcrt_prgs_yn::EQ]": "Y",
    })
    try:
        raw = http_get(f"{KSTARTUP_API}?{q}", retries=2)
        data = json.loads(raw)
    except Exception as e:
        print(f"  K-Startup 조회 실패: {e}", file=sys.stderr)
        return []
    if "data" not in data:
        # 공공데이터포털에서 'K-Startup 조회서비스' 활용신청을 안 했으면 여기로 온다
        print(f"  K-Startup 응답 오류(활용신청 확인): {str(data)[:200]}", file=sys.stderr)
        return []
    return data["data"]


def kstartup_record(it, now, prev=None):
    sn = it.get("pbanc_sn") or it.get("pbancSn") or ""
    close = fmt_dt(it.get("pbanc_rcpt_end_dt"))
    if len(close) == 10:
        close += " 18:00"
    url = it.get("detl_pg_url") or f"https://www.k-startup.go.kr/web/contents/bizpbanc-ongoing.do?schM=view&pbancSn={sn}"
    field = it.get("supt_biz_clsfc") or "창업지원"
    target = it.get("aply_trgt") or ""
    return {
        "no": f"KS{sn}",
        "ord": "000",
        "kind": "지원사업",
        "title": (it.get("biz_pbanc_nm") or it.get("intg_pbanc_biz_nm") or "").strip(),
        "org": it.get("pbanc_ntrp_nm") or it.get("sprv_inst") or "K-Startup",
        "ntceOrg": "K-Startup",
        "price": "",
        "budget": "",
        "method": " · ".join(x for x in [field, target] if x),
        "award": "",
        "cls": field,
        "posted": prev["posted"] if prev else now.strftime("%Y-%m-%d %H:%M"),
        "close": close,
        "open": "",
        "regions": [it.get("supt_regin") or "전국"],
        "url": url,
    }


# ───────────────────────── 첨부 문서 → 글자 ─────────────────────────

def _hwp_para(b):
    """HWP 문단 텍스트 레코드(UTF-16LE). 제어문자는 1글자 또는 8글자(인라인/확장) 단위."""
    out, j, n = [], 0, len(b) // 2
    while j < n:
        c = int.from_bytes(b[2 * j:2 * j + 2], "little")
        if c < 32:
            if c in (0, 10, 13) or 24 <= c <= 31:
                if c in (10, 13):
                    out.append("\n")
                j += 1
            else:
                if c == 9:
                    out.append(" ")
                j += 8
            continue
        out.append(chr(c))
        j += 1
    return "".join(out)


def hwp_text(data):
    import olefile
    ole = olefile.OleFileIO(io.BytesIO(data))
    compressed = ole.openstream("FileHeader").read()[36] & 1
    out, i = [], 0
    while ole.exists(f"BodyText/Section{i}"):
        raw = ole.openstream(f"BodyText/Section{i}").read()
        if compressed:
            raw = zlib.decompress(raw, -15)
        p = 0
        while p + 4 <= len(raw):
            h = int.from_bytes(raw[p:p + 4], "little")
            p += 4
            tag, size = h & 0x3FF, (h >> 20) & 0xFFF
            if size == 0xFFF:
                size = int.from_bytes(raw[p:p + 4], "little")
                p += 4
            if tag == 67:  # HWPTAG_PARA_TEXT
                out.append(_hwp_para(raw[p:p + size]))
            p += size
        i += 1
    return "\n".join(s for s in out if s.strip())


def hwpx_text(data):
    z = zipfile.ZipFile(io.BytesIO(data))
    parts = sorted(n for n in z.namelist() if re.match(r"Contents/section\d+\.xml", n))
    out = []
    for n in parts:
        xml = z.read(n).decode("utf-8", "ignore")
        buf = []
        for m in re.finditer(r"<hp:t(?:\s[^>]*)?>(.*?)</hp:t>|</hp:p>|<hp:p[\s>]", xml, flags=re.S):
            if m.group(1) is not None:
                buf.append(html.unescape(re.sub(r"<[^>]+>", "", m.group(1))))
            elif buf:
                line = "".join(buf).strip()
                if line:
                    out.append(line)
                buf = []
        if "".join(buf).strip():
            out.append("".join(buf).strip())
    return "\n".join(out)


def doc_blocks(rec):
    """나라장터 첨부(과업지시서·제안요청서 우선)를 내려받아 Claude에 넘길 블록으로."""
    docs = sorted(rec.get("docs") or [], key=lambda d: 0 if re.search(r"과업|제안요청|RFP|지시서", d["name"]) else 1)
    blocks, chars, pdf_bytes = [], 0, 0
    for d in docs[:3]:
        ext = d["name"].rsplit(".", 1)[-1].lower()
        if ext not in ("hwp", "hwpx", "pdf", "txt"):
            continue
        try:
            data = http_get(d["url"], retries=2, raw=True)
        except Exception as e:
            print(f"  첨부 받기 실패 {d['name']}: {e}", file=sys.stderr)
            continue
        try:
            if ext == "pdf" or data[:4] == b"%PDF":
                if len(data) <= 8_000_000 and pdf_bytes + len(data) <= 16_000_000:
                    pdf_bytes += len(data)
                    blocks.append({"type": "document", "title": d["name"], "source": {
                        "type": "base64", "media_type": "application/pdf", "data": base64.b64encode(data).decode()}})
                continue
            text = hwp_text(data) if ext == "hwp" else hwpx_text(data) if ext == "hwpx" else data.decode("utf-8", "ignore")
        except Exception as e:
            print(f"  첨부 읽기 실패 {d['name']}: {e}", file=sys.stderr)
            continue
        if text.strip():
            blocks.append({"type": "text", "text": f"[첨부: {d['name']}]\n{text}"})
            chars += len(text)
        if chars > 60_000:
            break
    return blocks


# ───────────────────────── 3줄 요약 (Claude) ─────────────────────────

SUMMARY_LABELS = {
    "bid": ["무엇을", "규모·기간", "참가 조건"],
    "kmong": ["무엇을", "예산·기간", "요구 사항"],
    "grant": ["지원 내용", "지원 규모", "신청 대상"],
}
SUMMARY_SYSTEM = """너는 웹·앱·AI 개발을 하는 작은 IT 회사의 영업 담당을 돕는다.
공고 원문을 읽고, 팀이 "해볼지 말지"를 10초 안에 판단할 수 있게 세 줄로 정리한다.

- 각 줄은 한국어 한 문장, 45자 이내. 명사형이나 "~함/~임"으로 짧게 끝낸다.
- 숫자(금액·기간·인원·마감)는 원문 그대로 옮긴다.
- 원문에 없는 내용은 지어내지 않는다. 정보가 없으면 "원문에 없음"이라고 쓴다.
- 공고 번호, 기관 주소, 담당자 연락처처럼 판단에 쓸모없는 정보는 뺀다."""
SUMMARY_FIELDS = {
    "bid": ("what: 실제로 만들거나 해야 하는 일(시스템·앱·기능)",
            "scale: 사업 금액, 수행 기간, 규모",
            "terms: 참가 자격, 계약 방법, 꼭 필요한 조건이나 실적"),
    "kmong": ("what: 의뢰인이 원하는 결과물",
              "scale: 예산과 작업 기간",
              "terms: 필요한 기술 스택이나 특별한 요구"),
    "grant": ("what: 무엇을 지원하는지",
              "scale: 지원 금액·기간·선정 규모",
              "terms: 신청 대상과 자격 요건"),
}


def source_of(rec):
    no = rec["no"]
    return "kmong" if no.startswith("KM") else "grant" if no.startswith(("BZ", "KS")) else "bid"


_claude = {}


def summarize(rec, blocks):
    """세 줄 요약을 [{label, text}]로 돌려준다. 실패하면 None."""
    import anthropic
    sc = CFG.get("summary") or {}
    if "client" not in _claude:
        _claude["client"] = anthropic.Anthropic()
    src = source_of(rec)
    f1, f2, f3 = SUMMARY_FIELDS[src]
    head = (f"공고명: {rec['title']}\n기관: {rec['org']}\n금액: {won(rec['price']) if won(rec['price']) != '-' else won(rec['budget'])}\n"
            f"마감: {rec['close'][:16] or '원문 참고'}\n방식: {rec['method']}\n\n"
            f"아래 원문을 읽고 세 필드를 채워라.\n- {f1}\n- {f2}\n- {f3}")
    content = blocks + [{"type": "text", "text": head}]
    try:
        resp = _claude["client"].beta.messages.create(
            model=sc.get("model", "claude-opus-5-5"),
            max_tokens=2000,
            system=SUMMARY_SYSTEM,
            messages=[{"role": "user", "content": content}],
            output_config={"effort": sc.get("effort", "low"), "format": {"type": "json_schema", "schema": {
                "type": "object",
                "properties": {"what": {"type": "string"}, "scale": {"type": "string"}, "terms": {"type": "string"}},
                "required": ["what", "scale", "terms"],
                "additionalProperties": False,
            }}},
            betas=["server-side-fallback-2026-07-01"],
            fallbacks="default",
        )
    except anthropic.APIStatusError as e:
        print(f"  요약 실패 {rec['no']}: {e.status_code} {str(e)[:200]}", file=sys.stderr)
        return None
    except anthropic.APIConnectionError as e:
        print(f"  요약 연결 실패 {rec['no']}: {e}", file=sys.stderr)
        return None
    except Exception as e:  # SDK 버전 차이 등: 요약만 건너뛰고 수집은 계속한다
        print(f"  요약 오류 {rec['no']}: {type(e).__name__} {str(e)[:200]}", file=sys.stderr)
        return None
    if resp.stop_reason in ("refusal", "max_tokens"):
        print(f"  요약 중단 {rec['no']}: {resp.stop_reason}", file=sys.stderr)
        return None
    text = next((b.text for b in resp.content if b.type == "text"), "")
    try:
        d = json.loads(text)
        if not all(isinstance(d.get(k), str) for k in ("what", "scale", "terms")):
            return None
    except (ValueError, AttributeError):
        return None
    labels = SUMMARY_LABELS[src]
    return [{"label": labels[i], "text": d[k].strip()} for i, k in enumerate(("what", "scale", "terms"))]


def summarize_batch(recs, texts):
    """요약이 없는 건만, 한 회차에 max_per_run건까지. 새 알림 대상(recs 앞쪽)이 먼저."""
    sc = CFG.get("summary") or {}
    if not os.environ.get("ANTHROPIC_API_KEY") or not sc.get("enabled", True):
        return 0
    done = tried = 0
    deadline = time.monotonic() + int(sc.get("time_budget_sec", 240))
    for rec in recs:
        if tried >= int(sc.get("max_per_run", 20)) or time.monotonic() > deadline:
            break
        if rec.get("summary") or rec.get("summaryFails", 0) >= 2:
            continue
        try:
            if source_of(rec) == "bid":
                blocks = doc_blocks(rec)
            else:
                t = texts.get(rec["no"], "")
                blocks = [{"type": "text", "text": t}] if len(t) >= 40 else []
        except Exception as e:
            print(f"  첨부 처리 오류 {rec['no']}: {e}", file=sys.stderr)
            blocks = []
        if not blocks:
            continue
        tried += 1
        s = summarize(rec, blocks)
        if s:
            rec["summary"] = s
            rec.pop("summaryFails", None)
            done += 1
        else:
            rec["summaryFails"] = rec.get("summaryFails", 0) + 1
    return done


# ───────────────────────── 알림 보내기 ─────────────────────────

def message(r, update=False):
    head = f"🔁 [{r['kind']}]" if update else ("🆕" if r["kind"] == "등록공고" else f"🆕 [{r['kind']}]")
    price = won(r["price"]) if won(r["price"]) != "-" else won(r["budget"])
    lines = [f"{head} {r['title']}", f"• 기관: {r['org']}", f"• 금액: {price} · {r['method']}",
             f"• 마감: {r['close'][:16] or '-'} · 지역: {', '.join(r['regions'])}"]
    lines += [f"  - {s['label']}: {s['text']}" for s in r.get("summary") or []]
    return "\n".join(lines + [r["url"]])


_g = {}


def google_token():
    """서비스 계정으로 FCM + Firestore 둘 다 쓰는 토큰."""
    if "token" not in _g:
        from google.oauth2 import service_account
        import google.auth.transport.requests
        info = json.loads(os.environ["FCM_SERVICE_ACCOUNT"])
        creds = service_account.Credentials.from_service_account_info(info, scopes=[
            "https://www.googleapis.com/auth/firebase.messaging",
            "https://www.googleapis.com/auth/datastore",
        ])
        creds.refresh(google.auth.transport.requests.Request())
        _g.update(token=creds.token, project=info["project_id"])
    return _g["token"], _g["project"]


def app_kind(rec):
    return "grant" if source_of(rec) == "grant" else "bid"


def close_text(rec):
    try:
        c = datetime.strptime(rec["close"][:16], "%Y-%m-%d %H:%M")
    except ValueError:
        return "마감 미정"
    return f"{c.month}/{c.day}({'월화수목금토일'[c.weekday()]}) {c:%H:%M} 마감"


def slim(rec):
    """푸시에 함께 실어 보내는 공고 한 건. 앱이 목록을 받기 전에도 상세 화면을 바로 그린다."""
    keep = {k: rec[k] for k in ("no", "ord", "kind", "title", "org", "ntceOrg", "price", "budget", "method",
                                "award", "cls", "posted", "close", "open", "regions", "url")}
    if rec.get("summary"):
        keep["summary"] = rec["summary"]
    s = json.dumps(keep, ensure_ascii=False)
    return s if len(s.encode()) < 3000 else json.dumps({k: v for k, v in keep.items() if k != "summary"}, ensure_ascii=False)


def fcm_push(rec, title, subtitle, body, thread):
    token, project = google_token()
    kind = app_kind(rec)
    topic = os.environ.get("FCM_TOPIC", "g2b-bids") if kind == "bid" else "hinow-grant"
    payload = {"message": {
        "topic": topic,
        "notification": {"title": title, "body": f"{subtitle}\n{body}"},
        "data": {"url": rec["url"], "no": rec["no"], "id": rec["no"], "kind": kind, "rec": slim(rec)},
        "apns": {"payload": {"aps": {
            "alert": {"title": title, "subtitle": subtitle, "body": body},
            "sound": "default",
            "thread-id": thread,
            "category": "HINOW_ALERT",
            "mutable-content": 1,
        }}},
    }}
    req = urllib.request.Request(
        f"https://fcm.googleapis.com/v1/projects/{project}/messages:send",
        json.dumps(payload).encode(),
        {"Content-Type": "application/json", "Authorization": f"Bearer {token}"})
    urllib.request.urlopen(req, timeout=30).read()


def fcm_send(rec, update):
    # 잠금화면에서 한눈에: 제목 = 공고명, 부제 = 종류 · 마감 · 금액, 본문 = 요약 첫 줄(없으면 기관 · 지역)
    price = won(rec["price"]) if won(rec["price"]) != "-" else won(rec["budget"])
    src = source_of(rec)
    head = ("정정" if update else "새 입찰" if rec["kind"] == "등록공고" else rec["kind"]) if src == "bid" else rec["kind"]
    subtitle = " · ".join(x for x in [head, close_text(rec), price if price != "-" else ""] if x)
    summ = rec.get("summary") or []
    body = summ[0]["text"] if summ else f"{rec['org']} · {', '.join(rec.get('regions') or []) or '지역 미정'}"
    fcm_push(rec, rec["title"], subtitle, body, f"hinow-{app_kind(rec)}")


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


# ───────────────────────── 고려 건 마감 리마인더 ─────────────────────────

def considered_ids():
    """Firestore assignments 중 verdict == consider 이고 아직 완료가 아닌 문서 id."""
    token, project = google_token()
    q = {"structuredQuery": {"from": [{"collectionId": "assignments"}], "where": {"fieldFilter": {
        "field": {"fieldPath": "verdict"}, "op": "EQUAL", "value": {"stringValue": "consider"}}}}}
    req = urllib.request.Request(
        f"https://firestore.googleapis.com/v1/projects/{project}/databases/(default)/documents:runQuery",
        json.dumps(q).encode(), {"Content-Type": "application/json", "Authorization": f"Bearer {token}"})
    rows = json.load(urllib.request.urlopen(req, timeout=30))
    out = set()
    for r in rows:
        doc = r.get("document")
        if not doc:
            continue
        if (doc.get("fields", {}).get("status", {}).get("stringValue")) == "done":
            continue
        out.add(doc["name"].rsplit("/", 1)[-1])
    return out


def remind(now, by_no):
    """오전 9시~밤 9시 사이, 고려 중인 건이 마감 3일 전·1일 전이면 한 번씩 알린다."""
    rc = CFG.get("remind") or {}
    if not rc.get("enabled", True) or not os.environ.get("FCM_SERVICE_ACCOUNT") or DRY_RUN:
        return
    if not (rc.get("from_hour", 9) <= now.hour < rc.get("to_hour", 21)):
        return
    try:
        ids = considered_ids()
    except Exception as e:  # Firestore를 아직 안 만들었으면 여기서 조용히 넘어간다
        print(f"  리마인더 건너뜀(Firestore): {e}", file=sys.stderr)
        return
    done = json.loads(REMIND_PATH.read_text()) if REMIND_PATH.exists() else {}
    days_list = rc.get("days", [3, 1])
    sent = 0
    for no in ids:
        rec = by_no.get(no)
        if not rec or not rec.get("close"):
            continue
        try:
            close = datetime.strptime(rec["close"][:10], "%Y-%m-%d").date()
        except ValueError:
            continue
        days = (close - now.date()).days
        key = f"{no}:{days}"
        if days not in days_list or key in done:
            continue
        when = "내일 마감" if days == 1 else f"{days}일 뒤 마감"
        try:
            fcm_push(rec, rec["title"], f"고려 중 · {when} · {close_text(rec)}",
                     "팀이 '고려'로 표시한 공고예요. 오늘 진행 여부를 정해 주세요.", "hinow-remind")
            done[key] = now.strftime("%Y-%m-%d %H:%M")
            sent += 1
        except Exception as e:
            print(f"  리마인더 전송 실패 {no}: {e}", file=sys.stderr)
    cutoff = (now - timedelta(days=30)).strftime("%Y-%m-%d")
    done = {k: v for k, v in done.items() if v >= cutoff}
    REMIND_PATH.parent.mkdir(exist_ok=True)
    REMIND_PATH.write_text(json.dumps(done, ensure_ascii=False, indent=0))
    print(f"고려 건 {len(ids)}개 중 마감 리마인더 {sent}건 보냄")


# ───────────────────────── 실행 ─────────────────────────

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
    outbox = []   # (rec, update) — 요약을 붙인 뒤 한꺼번에 보낸다
    texts = {}    # 요약용 원문 (크몽 본문, 지원사업 개요)

    def carry(rec, prev):
        if prev and prev.get("summary") and not rec.get("summary"):
            rec["summary"] = prev["summary"]
        if prev and prev.get("summaryFails") and not rec.get("summary"):
            rec["summaryFails"] = prev["summaryFails"]
        return rec

    # 나라장터가 응답하지 않아도 나머지 수집·기록 저장은 계속한다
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

    for b in sorted(cands, key=lambda x: (x.get("bidNtceDt", ""), x["bidNtceOrd"])):
        no, ord_ = b["bidNtceNo"], b["bidNtceOrd"]
        regions = sorted(region_map.get(no, []))
        if regions and not any(CFG["region"] in g for g in regions):
            continue
        rec = to_record(b, regions)
        if no in seen:
            if ord_ > seen[no]:  # 이미 알린 공고의 변경/취소
                seen[no] = ord_
                by_no[no] = carry(rec, by_no.get(no))
                if not first_run:
                    outbox.append((by_no[no], True))
            continue
        if b.get("ntceKindNm") in CFG["skip_kinds"]:
            continue
        seen[no] = ord_
        by_no[no] = rec
        if not first_run:
            outbox.append((rec, False))

    # 크몽 엔터프라이즈 의뢰
    km_first = not any(k.startswith("KM") for k in seen)
    km = fetch_kmong(now)
    for q in km:
        no = f"KM{q['id']}"
        rec = carry(kmong_record(q, now, by_no.get(no)), by_no.get(no))
        by_no[no] = rec  # 지원자 수·남은 기간은 매번 갱신
        texts[no] = (q.get("content") or "").strip()
        if no in seen:
            continue
        seen[no] = "000"
        if not (first_run or km_first):
            outbox.append((rec, False))
    down = set() if km else {"KM"}  # 이번 회차 응답이 없던 출처: 기록을 지우지 않는다
    if km:
        print(f"크몽 의뢰 {len(km)}건 확인" + (" (첫 실행: 기록만)" if km_first else ""))

    # 정부 지원사업 (기업마당 · K-Startup)
    live_grants = set()
    for prefix, items, make, text_of, region_of in (
        ("BZ", fetch_bizinfo(), bizinfo_record,
         lambda it: clean(it.get("bsnsSumryCn")) + "\n지원대상: " + (it.get("trgetNm") or ""),
         lambda it: ""),
        ("KS", fetch_kstartup(), kstartup_record,
         lambda it: clean(it.get("pbanc_ctnt")) + "\n신청대상: " + clean(it.get("aply_trgt_ctnt")),
         lambda it: (it.get("supt_regin") or "").strip()),
    ):
        if not items:
            down.add(prefix)
            continue
        first = not any(k.startswith(prefix) for k in seen)
        picked = 0
        for it in items:
            rec = make(it, now)
            if rec["no"] == prefix or not rec["title"]:
                continue
            if rec["close"] and rec["close"][:10] < now.strftime("%Y-%m-%d"):
                continue  # 이미 접수가 끝난 공고
            text = text_of(it)
            if not grant_relevant(it.get("pblancNm") or rec["title"], text, region_of(it)):
                continue
            picked += 1
            no = rec["no"]
            live_grants.add(no)
            rec = carry(make(it, now, by_no.get(no)), by_no.get(no))
            by_no[no] = rec
            texts[no] = text
            if no in seen:
                continue
            seen[no] = "000"
            if not (first_run or first):
                outbox.append((rec, False))
        print(f"{'기업마당' if prefix == 'BZ' else 'K-Startup'} {len(items)}건 중 관심 {picked}건" + (" (첫 실행: 기록만)" if first else ""))

    # 새 알림 대상부터 요약한 뒤 보낸다. 남는 여유로 요약 없는 기존 건도 채운다.
    pending = [r for r, _ in outbox] + sorted(by_no.values(), key=lambda r: r["posted"], reverse=True)
    n_sum = summarize_batch(pending, texts)
    if n_sum:
        print(f"3줄 요약 {n_sum}건 생성")
    for rec, update in outbox:
        send(rec, update)

    if first_run:
        print(f"첫 실행: 기존 공고 {len(by_no)}건은 알림 없이 기록만 했습니다.")
    print(f"새 알림 {sum(1 for _, u in outbox if not u)}건, 변경/취소 {sum(1 for _, u in outbox if u)}건")

    remind(now, by_no)

    if DRY_RUN:
        return
    cutoff = (now - timedelta(days=CFG["keep_days"])).strftime("%Y-%m-%d")
    # 한 회차 장애로 기록이 지워지면, 복구 뒤 같은 공고가 '새 공고'로 다시 울린다
    keep = sorted((r for r in by_no.values()
                   if r["posted"][:10] >= cutoff or r["no"] in live_grants or r["no"][:2] in down),
                  key=lambda r: r["posted"], reverse=True)
    keep_nos = {r["no"] for r in keep}
    live = {b["bidNtceNo"] for b in cands} | {f"KM{q['id']}" for q in km} | live_grants
    seen = {k: v for k, v in seen.items() if k in keep_nos or k in live or k[:2] in down}
    SEEN_PATH.parent.mkdir(exist_ok=True)
    SEEN_PATH.write_text(json.dumps(seen, ensure_ascii=False, indent=0))
    BIDS_PATH.write_text(json.dumps(keep, ensure_ascii=False, indent=1), encoding="utf-8")
    (ROOT / "docs" / "updated.txt").write_text(now.strftime("%Y-%m-%d %H:%M"))


if __name__ == "__main__":
    main()
