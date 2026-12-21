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
