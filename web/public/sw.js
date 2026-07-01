self.addEventListener("push", (event) => {
  const fallback = {
    title: "Claude Code needs attention",
    body: "Open CCNotify for details.",
    tag: "ccnotify",
    url: "/",
  };

  let payload = fallback;
  try {
    payload = { ...fallback, ...event.data.json() };
  } catch {
    // Use the safe fallback for malformed or empty payloads.
  }

  event.waitUntil(
    self.registration.showNotification(payload.title, {
      body: payload.body,
      icon: "/icon-192.png",
      badge: "/badge-96.png",
      tag: payload.tag,
      renotify: true,
      data: { url: payload.url, alertId: payload.alertId },
    }),
  );
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const target = new URL(event.notification.data?.url ?? "/", self.location.origin).href;

  event.waitUntil(
    clients.matchAll({ type: "window", includeUncontrolled: true }).then((windows) => {
      const existing = windows.find((client) => client.url.startsWith(self.location.origin));
      if (existing) {
        existing.navigate(target);
        return existing.focus();
      }
      return clients.openWindow(target);
    }),
  );
});
