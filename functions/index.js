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
