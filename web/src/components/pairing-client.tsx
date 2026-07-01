"use client";

import { useCallback, useEffect, useState } from "react";

type Phase =
  | "checking"
  | "needs-install"
  | "ready"
  | "enabling"
  | "pairing"
  | "paired"
  | "unsupported"
  | "error";

type PairingState = {
  code: string;
  pairingId: string;
  viewerToken: string;
  expiresAt: string;
};

type PairedCredentials = { channelId: string; viewerToken: string };
type ActiveAlert = {
  id: string;
  projectName: string;
  eventType: "permission_prompt" | "idle_prompt" | "unknown";
  message: string;
  timestamp: string;
};

const STORAGE_KEY = "ccnotify-pairing";
const PAIRED_STORAGE_KEY = "ccnotify-paired";

function isStandalone() {
  const navigatorWithStandalone = navigator as Navigator & {
    standalone?: boolean;
  };
  return (
    window.matchMedia("(display-mode: standalone)").matches ||
    navigatorWithStandalone.standalone === true
  );
}

function urlBase64ToUint8Array(value: string) {
  const padding = "=".repeat((4 - (value.length % 4)) % 4);
  const base64 = (value + padding).replaceAll("-", "+").replaceAll("_", "/");
  const raw = window.atob(base64);
  return Uint8Array.from(raw, (character) => character.charCodeAt(0));
}

async function readError(response: Response) {
  const payload = (await response.json().catch(() => null)) as {
    error?: string;
  } | null;
  return payload?.error ?? `Request failed (${response.status})`;
}

export function PairingClient() {
  const [phase, setPhase] = useState<Phase>("checking");
  const [pairing, setPairing] = useState<PairingState | null>(null);
  const [credentials, setCredentials] = useState<PairedCredentials | null>(null);
  const [alerts, setAlerts] = useState<ActiveAlert[]>([]);
  const [alertsLoading, setAlertsLoading] = useState(false);
  const [message, setMessage] = useState("");

  useEffect(() => {
    let cancelled = false;

    const restoreState = async () => {
      if (
        !("Notification" in window) ||
        !("serviceWorker" in navigator) ||
        !("PushManager" in window)
      ) {
        setPhase("unsupported");
        return;
      }

      const stored = window.localStorage.getItem(STORAGE_KEY);
      if (stored) {
        try {
          const parsed = JSON.parse(stored) as PairingState;
          if (new Date(parsed.expiresAt) > new Date()) {
            if (cancelled) return;
            setPairing(parsed);
            setPhase("pairing");
            return;
          }
        } catch {
          window.localStorage.removeItem(STORAGE_KEY);
        }
      }

      if (Notification.permission === "granted") {
        const registration = await navigator.serviceWorker.getRegistration();
        const subscription = await registration?.pushManager.getSubscription();
        const pairedValue = window.localStorage.getItem(PAIRED_STORAGE_KEY);
        if (subscription && pairedValue) {
          try {
            const paired = JSON.parse(pairedValue) as PairedCredentials;
            if (paired.channelId && paired.viewerToken) {
              if (!cancelled) {
                setCredentials(paired);
                setPhase("paired");
              }
              return;
            }
          } catch {
            // Legacy pairings did not include inbox credentials.
          }
          window.localStorage.removeItem(PAIRED_STORAGE_KEY);
          setMessage("Pair this iPhone again to enable the notification inbox.");
        }
      }

      if (!cancelled) setPhase(isStandalone() ? "ready" : "needs-install");
    };

    void restoreState().catch(() => {
      if (!cancelled) setPhase(isStandalone() ? "ready" : "needs-install");
    });

    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    if (phase !== "pairing" || !pairing) return;

    const checkStatus = async () => {
      const response = await fetch(
        `/api/pairing/status?id=${encodeURIComponent(pairing.pairingId)}`,
        { cache: "no-store" },
      );
      if (!response.ok) return;
      const payload = (await response.json()) as { status: string; channelId?: string };
      if (payload.status === "paired" && payload.channelId) {
        const paired = { channelId: payload.channelId, viewerToken: pairing.viewerToken };
        window.localStorage.removeItem(STORAGE_KEY);
        window.localStorage.setItem(PAIRED_STORAGE_KEY, JSON.stringify(paired));
        setCredentials(paired);
        setPhase("paired");
      } else if (payload.status === "expired") {
        window.localStorage.removeItem(STORAGE_KEY);
        setPairing(null);
        setMessage("That pairing code expired. Generate a new one to continue.");
        setPhase("error");
      }
    };

    void checkStatus();
    const timer = window.setInterval(() => void checkStatus(), 3000);
    return () => window.clearInterval(timer);
  }, [pairing, phase]);

  useEffect(() => {
    if (phase !== "paired" || !credentials) return;
    let cancelled = false;

    const loadAlerts = async () => {
      setAlertsLoading(true);
      const response = await fetch(`/api/channels/${credentials.channelId}/alerts`, {
        cache: "no-store",
        headers: { authorization: `Bearer ${credentials.viewerToken}` },
      });
      if (response.status === 401) {
        window.localStorage.removeItem(PAIRED_STORAGE_KEY);
        if (!cancelled) {
          setCredentials(null);
          setMessage("Pair this iPhone again to access its notification inbox.");
          setPhase("ready");
        }
        return;
      }
      if (!response.ok) return;
      const payload = (await response.json()) as { alerts: ActiveAlert[] };
      if (cancelled) return;
      setAlerts(payload.alerts);
      setAlertsLoading(false);

      const registration = await navigator.serviceWorker.getRegistration();
      const activeIds = new Set(payload.alerts.map((alert) => alert.id));
      const notifications = await registration?.getNotifications();
      notifications?.forEach((notification) => {
        const alertId = notification.data?.alertId as string | undefined;
        if (alertId && !activeIds.has(alertId)) notification.close();
      });
    };

    void loadAlerts();
    const timer = window.setInterval(() => void loadAlerts(), 5000);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [credentials, phase]);

  const enableNotifications = useCallback(async () => {
    setPhase("enabling");
    setMessage("");

    try {
      const permission = await Notification.requestPermission();
      if (permission !== "granted") {
        throw new Error("Notification permission was not granted.");
      }

      const registration = await navigator.serviceWorker.register("/sw.js");
      await navigator.serviceWorker.ready;

      const configResponse = await fetch("/api/config", { cache: "no-store" });
      if (!configResponse.ok) throw new Error(await readError(configResponse));
      const { vapidPublicKey } = (await configResponse.json()) as {
        vapidPublicKey: string;
      };

      const existing = await registration.pushManager.getSubscription();
      const subscription =
        existing ??
        (await registration.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: urlBase64ToUint8Array(vapidPublicKey),
        }));

      const response = await fetch("/api/pairing/start", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ subscription: subscription.toJSON() }),
      });
      if (!response.ok) throw new Error(await readError(response));

      const state = (await response.json()) as PairingState;
      window.localStorage.removeItem(PAIRED_STORAGE_KEY);
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
      setPairing(state);
      setPhase("pairing");
    } catch (error) {
      setMessage(error instanceof Error ? error.message : "Something went wrong.");
      setPhase("error");
    }
  }, []);

  const sendTest = useCallback(async () => {
    if (!pairing) return;
    setMessage("Sending a test notification…");
    const response = await fetch("/api/pairing/test", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ pairingId: pairing.pairingId }),
    });
    setMessage(response.ok ? "Test sent." : await readError(response));
  }, [pairing]);

  const restart = useCallback(() => {
    window.localStorage.removeItem(STORAGE_KEY);
    window.localStorage.removeItem(PAIRED_STORAGE_KEY);
    setPairing(null);
    setMessage("");
    setPhase(isStandalone() ? "ready" : "needs-install");
  }, []);

  return (
    <section className="setup-card" aria-live="polite">
      <div className="card-topline">
        <span className="status-pulse" />
        <span>Secure pairing</span>
      </div>

      {phase === "checking" && <p className="muted">Checking this device…</p>}

      {phase === "needs-install" && (
        <div className="step-content">
          <span className="step-number">1</span>
          <h2>Add CCNotify to your Home Screen</h2>
          <p>
            In Safari, tap <strong>Share</strong>, then choose{" "}
            <strong>Add to Home Screen</strong>. Open CCNotify from the new icon
            to enable push notifications.
          </p>
          <div className="instruction-strip">
            <span>Share</span><span className="chevron">›</span>
            <span>Add to Home Screen</span><span className="chevron">›</span>
            <span>Open</span>
          </div>
        </div>
      )}

      {(phase === "ready" || phase === "error") && (
        <div className="step-content">
          <span className="step-number">2</span>
          <h2>Enable notifications</h2>
          <p>
            iOS will ask for permission once. CCNotify only sends alerts from
            Macs you explicitly pair.
          </p>
          <button className="primary-button" onClick={enableNotifications}>
            Enable notifications
          </button>
          {message && <p className="error-message">{message}</p>}
        </div>
      )}

      {phase === "enabling" && (
        <div className="step-content centered">
          <span className="loader" />
          <h2>Preparing secure notifications…</h2>
        </div>
      )}

      {phase === "pairing" && pairing && (
        <div className="step-content">
          <span className="step-number">3</span>
          <h2>Enter this code on your Mac</h2>
          <p>Open CCNotify → Settings → Mobile notifications, then enter:</p>
          <div className="pairing-code" aria-label={`Pairing code ${pairing.code}`}>
            {pairing.code.slice(0, 4)} <span>{pairing.code.slice(4)}</span>
          </div>
          <p className="expiry">This one-time code expires in 10 minutes.</p>
          <div className="button-row">
            <button className="secondary-button" onClick={sendTest}>
              Send test
            </button>
            <button className="text-button" onClick={restart}>
              Start over
            </button>
          </div>
          {message && <p className="success-message">{message}</p>}
        </div>
      )}

      {phase === "paired" && (
        <div className="step-content inbox-content">
          <div className="inbox-heading">
            <div>
              <p className="eyebrow">Live inbox</p>
              <h2>Active notifications</h2>
            </div>
            <span className="alert-count">{alerts.length}</span>
          </div>
          {alertsLoading && alerts.length === 0 ? (
            <div className="inbox-empty"><span className="loader" />Checking your Mac…</div>
          ) : alerts.length === 0 ? (
            <div className="inbox-empty">
              <div className="success-icon">✓</div>
              <strong>All caught up</strong>
              <span>New Claude Code alerts will appear here.</span>
            </div>
          ) : (
            <div className="alert-list">
              {alerts.map((alert) => (
                <article className="alert-item" key={alert.id}>
                  <span className={`alert-symbol ${alert.eventType}`}>
                    {alert.eventType === "permission_prompt" ? "!" : "›"}
                  </span>
                  <div>
                    <div className="alert-meta">
                      <strong>{alert.projectName}</strong>
                      <time dateTime={alert.timestamp}>
                        {new Date(alert.timestamp).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}
                      </time>
                    </div>
                    <p>{alert.message}</p>
                  </div>
                </article>
              ))}
            </div>
          )}
        </div>
      )}

      {phase === "unsupported" && (
        <div className="step-content">
          <h2>Web Push is unavailable here</h2>
          <p>Use Safari on iOS 16.4 or newer and add this app to your Home Screen.</p>
        </div>
      )}
    </section>
  );
}
