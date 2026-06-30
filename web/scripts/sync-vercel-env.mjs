import { readFileSync } from "node:fs";
import { spawnSync } from "node:child_process";

const source = readFileSync(new URL("../.env.local", import.meta.url), "utf8");
const values = new Map(
  source
    .split(/\r?\n/)
    .filter(Boolean)
    .map((line) => {
      const separator = line.indexOf("=");
      return [line.slice(0, separator), line.slice(separator + 1)];
    }),
);

const names = [
  "NEXT_PUBLIC_VAPID_PUBLIC_KEY",
  "VAPID_PRIVATE_KEY",
  "VAPID_SUBJECT",
  "RELAY_ENCRYPTION_KEY",
];

for (const target of ["preview", "production"]) {
  for (const name of names) {
    const value = values.get(name);
    if (!value) throw new Error(`${name} is missing from .env.local`);

    const result = spawnSync(
      "npx",
      ["vercel", "env", "add", name, target, "--force", "--sensitive", "--yes"],
      { input: value, encoding: "utf8", stdio: ["pipe", "inherit", "inherit"] },
    );
    if (result.status !== 0) process.exit(result.status ?? 1);
  }
}

console.log("Synced CCNotify relay secrets to Vercel preview and production.");
