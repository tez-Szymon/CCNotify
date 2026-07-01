# CCNotify web companion

This Next.js app is an installable iPhone PWA and a small Web Push relay for the CCNotify macOS app.

## Local development

```bash
npm install
npm run setup:env
npm run dev
```

`setup:env` generates local VAPID and encryption keys while preserving any Redis variables already present in `.env.local`. Development falls back to an in-memory store when Redis is absent.

## Verification

```bash
npm run lint
npm run build
npm run test:relay
```

The relay test defaults to `http://localhost:3001`. Set `CCNOTIFY_TEST_URL` to verify another deployment.

## Deployment

The production deployment uses Vercel and the official Upstash Redis integration. Run `npm run sync:vercel-env` after linking a Vercel project to copy VAPID and encryption values from `.env.local` to Preview and Production. Secret values are never printed.

The canonical production domain is [ccnotify.pl](https://ccnotify.pl). The additional [ccnotify.cloud](https://ccnotify.cloud) domain should redirect to `https://ccnotify.pl`; desktop clients also use the canonical domain as their relay base URL. Keep both domains assigned to the same Vercel project and configure the redirect at the platform level.
