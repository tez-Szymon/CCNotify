const baseURL = process.env.CCNOTIFY_TEST_URL ?? "http://localhost:3001";

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

async function readJSON(response) {
  return response.json().catch(() => ({}));
}

const subscription = {
  endpoint: "https://push.example.test/subscription",
  keys: {
    p256dh: "B".repeat(88),
    auth: "A".repeat(24),
  },
};

const start = await fetch(`${baseURL}/api/pairing/start`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify({ subscription }),
});
const pairing = await readJSON(start);
assert(start.ok, `Pairing start failed (${start.status})`);
assert(/^[A-Z2-9]{8}$/.test(pairing.code), "Pairing code has an invalid format");
assert(pairing.viewerToken, "Pairing did not return PWA inbox credentials");

const pending = await fetch(
  `${baseURL}/api/pairing/status?id=${encodeURIComponent(pairing.pairingId)}`,
);
assert(pending.ok, `Pairing status failed (${pending.status})`);
assert((await readJSON(pending)).status === "pending", "Pairing should be pending");

const complete = await fetch(`${baseURL}/api/pairing/complete`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify({ code: pairing.code }),
});
const channel = await readJSON(complete);
assert(complete.ok, `Pairing completion failed (${complete.status})`);
assert(channel.channelId && channel.token, "Pairing did not return credentials");

const paired = await fetch(
  `${baseURL}/api/pairing/status?id=${encodeURIComponent(pairing.pairingId)}`,
);
const pairedStatus = await readJSON(paired);
assert(pairedStatus.status === "paired", "Pairing should be complete");
assert(pairedStatus.channelId === channel.channelId, "Pairing status did not return the channel");

const replay = await fetch(`${baseURL}/api/pairing/complete`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify({ code: pairing.code }),
});
assert(replay.status === 404, "A one-time pairing code was accepted twice");

const notificationURL = `${baseURL}/api/channels/${channel.channelId}/notify`;
const unauthorized = await fetch(notificationURL, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: "{}",
});
assert(unauthorized.status === 401, "Notification endpoint accepted no token");

const invalidPayload = await fetch(notificationURL, {
  method: "POST",
  headers: {
    authorization: `Bearer ${channel.token}`,
    "content-type": "application/json",
  },
  body: "{}",
});
assert(invalidPayload.status === 400, "Notification endpoint accepted an empty payload");

const alertsURL = `${baseURL}/api/channels/${channel.channelId}/alerts`;
const unauthorizedAlerts = await fetch(alertsURL);
assert(unauthorizedAlerts.status === 401, "Alert inbox accepted no viewer token");

const alerts = await fetch(alertsURL, {
  headers: { authorization: `Bearer ${pairing.viewerToken}` },
});
assert(alerts.ok, `Alert inbox failed (${alerts.status})`);
assert((await readJSON(alerts)).alerts.length === 0, "A new alert inbox should be empty");

const unknownAlertId = "00000000-0000-4000-8000-000000000000";
const resolved = await fetch(`${alertsURL}/${unknownAlertId}`, {
  method: "DELETE",
  headers: { authorization: `Bearer ${channel.token}` },
});
assert(resolved.ok, `Alert resolution failed (${resolved.status})`);

console.log("Relay API verification passed: pairing, inbox auth, resolution, and validation.");
