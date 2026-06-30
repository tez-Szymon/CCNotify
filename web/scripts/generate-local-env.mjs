import { randomBytes } from "node:crypto";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import webPush from "web-push";

const path = new URL("../.env.local", import.meta.url);
const force = process.argv.includes("--force");
const existing = existsSync(path) ? readFileSync(path, "utf8") : "";
const lines = existing.split(/\r?\n/).filter(Boolean);
const values = new Map(
  lines.map((line) => {
    const separator = line.indexOf("=");
    return separator === -1 ? [line, ""] : [line.slice(0, separator), line.slice(separator + 1)];
  }),
);

const vapid = webPush.generateVAPIDKeys();
const encryptionKey = randomBytes(32).toString("base64");
const generated = {
  NEXT_PUBLIC_VAPID_PUBLIC_KEY: vapid.publicKey,
  VAPID_PRIVATE_KEY: vapid.privateKey,
  VAPID_SUBJECT: "https://github.com/tez-Szymon/CCNotify",
  RELAY_ENCRYPTION_KEY: encryptionKey,
};

for (const [name, value] of Object.entries(generated)) {
  if (force || !values.has(name)) values.set(name, value);
}

const content = `${[...values].map(([name, value]) => `${name}=${value}`).join("\n")}\n`;

writeFileSync(path, content, { mode: 0o600 });
console.log("Ensured .env.local contains VAPID and encryption keys.");
