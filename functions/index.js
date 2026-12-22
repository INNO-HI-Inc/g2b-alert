// 하이나우: 팀원이 앱에서 "알림 보내기"를 누르면 pings 문서가 생기고,
// 이 함수가 받는 사람의 토픽(hinow-to-<key>)으로 푸시를 보낸다.
const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { initializeApp } = require("firebase-admin/app");
const { getMessaging } = require("firebase-admin/messaging");

initializeApp();

const MEMBERS = ["minwoo", "junhak", "byungmin", "minsu"];

exports.sendPing = onDocumentCreated(
  { document: "pings/{id}", region: "asia-northeast3" },
  async (event) => {
    const p = event.data?.data();
    if (!p || !MEMBERS.includes(p.to)) return;

    const from = String(p.from || "팀원").slice(0, 20);
    const title = String(p.title || "").slice(0, 120);
    const tag = String(p.tag || "").slice(0, 60);

    await getMessaging().send({
      topic: `hinow-to-${p.to}`,
      notification: { title: `${from}님이 보냈어요`, body: title },
      data: { id: String(p.itemId || ""), kind: String(p.kind || "bid") },
      apns: {
        payload: {
          aps: {
            alert: { title: `${from}님이 보냈어요`, subtitle: tag, body: title },
            sound: "default",
            "thread-id": "hinow-ping",
            category: "HINOW_ALERT",
            "mutable-content": 1,
          },
        },
      },
    });
    await event.data.ref.update({ sentAt: new Date() });
  }
);

// GitHub 예약 실행(cron)은 몇 시간씩 밀리기도 해서, 정시에 직접 깨운다.
// 10분마다 대시보드 모니터, 30분마다 공고 수집. 토큰: firebase functions:secrets:set GH_DISPATCH_TOKEN
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { defineSecret } = require("firebase-functions/params");
const GH_TOKEN = defineSecret("GH_DISPATCH_TOKEN");
const REPO = "INNO-HI-Inc/g2b-alert";

exports.kick = onSchedule(
  { schedule: "every 10 minutes", region: "asia-northeast3", timeZone: "Asia/Seoul", secrets: [GH_TOKEN] },
  async () => {
    const minute = new Date().getMinutes();
    const flows = ["monitor.yml", ...(minute % 30 < 10 ? ["alert.yml"] : [])];
    for (const wf of flows) {
      const r = await fetch(`https://api.github.com/repos/${REPO}/actions/workflows/${wf}/dispatches`, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${GH_TOKEN.value()}`,
          Accept: "application/vnd.github+json",
          "User-Agent": "hinow-kick",
        },
        body: JSON.stringify({ ref: "main" }),
      });
      if (!r.ok) console.error(`${wf} 깨우기 실패: ${r.status} ${await r.text()}`);
    }
  }
);

// 공공데이터포털·나라장터는 해외 IP를 막아서 GitHub 러너에서 조회가 안 된다.
// 서울 리전에서 대신 받아 그대로 돌려주는 중계. 허용 호스트만, 공유 토큰 필수.
const { onRequest } = require("firebase-functions/v2/https");
const { timingSafeEqual } = require("node:crypto");
const PROXY_TOKEN = defineSecret("KR_PROXY_TOKEN");
const KR_HOSTS = ["apis.data.go.kr", "www.g2b.go.kr", "g2b.go.kr"];

exports.krProxy = onRequest(
  { region: "asia-northeast3", secrets: [PROXY_TOKEN], timeoutSeconds: 120, memory: "512MiB" },
  async (req, res) => {
    const given = Buffer.from(String(req.get("x-hinow-token") || ""));
    const want = Buffer.from(PROXY_TOKEN.value());
    if (given.length !== want.length || !timingSafeEqual(given, want)) return res.status(403).send("forbidden");
    let target;
    try {
      // 서비스 키가 요청 로그에 남지 않도록 대상 주소는 헤더로 받는다
      target = new URL(String(req.get("x-hinow-target") || ""));
    } catch {
      return res.status(400).send("bad url");
    }
    if (target.protocol !== "https:" || !KR_HOSTS.includes(target.hostname)) {
      return res.status(400).send("host not allowed");
    }
    try {
      let r = await fetch(target, {
        headers: { "User-Agent": "Mozilla/5.0 (HiNow)" },
        redirect: "manual",
        signal: AbortSignal.timeout(100_000),
      });
      // 첨부 다운로드는 리다이렉트가 흔하다: 허용 호스트 안에서만 최대 3번 따라간다
      for (let hop = 0; hop < 3 && r.status >= 300 && r.status < 400 && r.headers.get("location"); hop++) {
        const next = new URL(r.headers.get("location"), target);
        if (next.protocol !== "https:" || !KR_HOSTS.includes(next.hostname)) {
          return res.status(400).send("redirect host not allowed");
        }
        target = next;
        r = await fetch(target, {
          headers: { "User-Agent": "Mozilla/5.0 (HiNow)" },
          redirect: "manual",
          signal: AbortSignal.timeout(100_000),
        });
      }
      const body = Buffer.from(await r.arrayBuffer());
      res.status(r.status);
      res.set("content-type", r.headers.get("content-type") || "application/octet-stream");
      const cd = r.headers.get("content-disposition");
      if (cd) res.set("content-disposition", cd);
      res.send(body);
    } catch (e) {
      res.status(502).send(`upstream: ${e.message}`);
    }
  }
);
