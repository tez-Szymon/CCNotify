import { Redis } from "@upstash/redis";

type MemoryValue = { value: unknown; expiresAt: number | null };

const globalStore = globalThis as typeof globalThis & {
  ccNotifyMemoryStore?: Map<string, MemoryValue>;
};

let redis: Redis | null = null;

function getRedis() {
  const url = process.env.UPSTASH_REDIS_REST_URL ?? process.env.KV_REST_API_URL;
  const token = process.env.UPSTASH_REDIS_REST_TOKEN ?? process.env.KV_REST_API_TOKEN;
  if (!url || !token) {
    if (process.env.NODE_ENV === "production") {
      throw new Error("Upstash Redis is not configured");
    }
    return null;
  }
  redis ??= new Redis({ url, token });
  return redis;
}

function memoryStore() {
  globalStore.ccNotifyMemoryStore ??= new Map();
  return globalStore.ccNotifyMemoryStore;
}

export async function storeSet(
  key: string,
  value: unknown,
  options: { expiresIn?: number; onlyIfMissing?: boolean } = {},
) {
  const client = getRedis();
  if (client) {
    const expiration = options.expiresIn ? { ex: options.expiresIn } : {};
    const result = options.onlyIfMissing
      ? await client.set(key, value, { ...expiration, nx: true })
      : await client.set(key, value, expiration);
    return result === "OK";
  }

  const store = memoryStore();
  if (options.onlyIfMissing && store.has(key)) return false;
  store.set(key, {
    value,
    expiresAt: options.expiresIn ? Date.now() + options.expiresIn * 1000 : null,
  });
  return true;
}

export async function storeGet<T>(key: string): Promise<T | null> {
  const client = getRedis();
  if (client) return client.get<T>(key);

  const item = memoryStore().get(key);
  if (!item) return null;
  if (item.expiresAt && item.expiresAt <= Date.now()) {
    memoryStore().delete(key);
    return null;
  }
  return item.value as T;
}

export async function storeDelete(...keys: string[]) {
  const client = getRedis();
  if (client) {
    await client.del(...keys);
    return;
  }
  for (const key of keys) memoryStore().delete(key);
}

export async function incrementWithExpiry(key: string, seconds: number) {
  const client = getRedis();
  if (client) {
    const count = await client.incr(key);
    if (count === 1) await client.expire(key, seconds);
    return count;
  }

  const current = (await storeGet<number>(key)) ?? 0;
  await storeSet(key, current + 1, { expiresIn: seconds });
  return current + 1;
}
