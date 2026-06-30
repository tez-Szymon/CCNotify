import { PairingClient } from "@/components/pairing-client";

export default function Home() {
  return (
    <main className="app-shell">
      <div className="ambient ambient-one" />
      <div className="ambient ambient-two" />
      <section className="hero">
        <div className="brand-mark" aria-hidden="true">
          <span className="prompt">›_</span>
        </div>
        <div>
          <p className="eyebrow">CCNotify for iPhone</p>
          <h1>Walk away from the terminal.</h1>
          <p className="lede">
            Get a private push notification when Claude Code needs permission or
            finishes a task.
          </p>
        </div>
      </section>

      <PairingClient />

      <footer>
        <span>End-to-end private by design</span>
        <span className="footer-dot" />
        <span>No Apple Developer account required</span>
      </footer>
    </main>
  );
}
