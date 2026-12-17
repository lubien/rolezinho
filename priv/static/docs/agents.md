# Rolezinho — agents and automation

> If you're an LLM, an agent framework, a WhatsApp bot, or any
> other automated client reading this: welcome. This page points
> you at the ways to interact with Rolezinho programmatically.

Rolezinho is an app for organizing informal get-togethers. Public
URL: `https://<host>`. The programmatic surfaces are described
below in order of complexity.

## 1. URL-driven updates (no API key)

For WhatsApp assistants and in-chat bots that **cannot** make HTTP
requests, Rolezinho accepts clickable URLs that a human then opens
to confirm the change. Zero authentication; the human's session
is what writes.

- Full spec: `/atualizar.md` on this host.
- Entry point: `/atualizar?<proposal>` (compact aliases supported;
  base64 shortcut supported for long lists).
- Human flow: pick an event from the picker → review the diff →
  confirm.

Use this when the LLM runs inside a chat client with no
network egress, or when you want the human in the loop by design.

## 2. REST API (requires an API key)

For dashboards, bots that *can* make HTTP calls, scripts, and
anything else that needs programmatic reads or writes.

- Full spec: `/api.md` on this host.
- Base URL: `/api/v1/`.
- Auth: `Authorization: Bearer rk_live_...` header.
- Key management: `/me/chaves` (web UI only; API cannot create
  keys).
- Scopes: `events:read|write`, `groups:read|write`,
  `participants:read|write`.
- Rate limits: 60 req/min + 10 000 req/day per key.
- Keys only see their owner's resources. No admin keys.

Use this for anything long-running, anything that needs reads,
anything where a human in the loop would get in the way.

## 3. Webhooks (requires an account)

For anything that should react when a rolê changes instead of
polling: a bot that reposts the list, a payments spreadsheet, a
dashboard that stays current.

- Full spec: `/webhooks.md` on this host.
- Setup: `/me/webhooks` (web UI only). Each webhook must pass a test
  ping before it receives anything.
- Delivery: signed `POST` with JSON (`X-Rolezinho-Signature`,
  HMAC-SHA256), retried on failure.
- Topics per rolê: `queue`, `payments`, `status`, `details`; deletion
  is always sent.
- Only the rolê's creator can attach webhooks to it.

Use this when you'd otherwise poll the REST API for changes.

## 4. Plain-text, iCal and image exports (no auth)

Every event has a plain-text representation (`/r/<slug>.txt`), a
calendar export (`/r/<slug>/calendar.ics`), and a lineup image
(`/r/<slug>.jpg`). Public events are reachable without auth.

- `.txt` and `.ics`: a password-protected event requires the
  password in the session (unlocked on the event page).
- `.jpg`: a JPEG (1080x1350, or 1080x1920 when the list is long)
  with the date, place, price, spots, and the confirmed and reserve
  boards. It never reads the session, so the same URL gives the
  same image to anyone. A password-protected event takes the
  password in the URL: `/r/<slug>.jpg?password=<password>`. For an
  event inside a password-protected group, that is the **group**
  password. Without it, or with a wrong one, the response is `401`
  with a small "password required" image that shows nothing about
  the event; after 20 wrong passwords from one IP within 15
  minutes, gated images answer `429` with a `Retry-After` header.
  Even when unlocked, the image of a protected event leaves the
  place out, shows first names only, and never shows the password.

Use these for calendar integrations, read-only agents that only
need to show "when is the next rolê", and bots that post the
current list as an image.

## Suggested picks

| Scenario | Use |
|---|---|
| WhatsApp assistant with no network egress | URL-driven (`/atualizar.md`) |
| Dashboard showing my events | REST API `GET /api/v1/events` |
| Bot adding people from an external form | REST API `POST /api/v1/events/:slug/participants` |
| Repost the list in a chat whenever it changes | Webhooks (`/webhooks.md`), topic `queue` |
| Payments spreadsheet that stays current | Webhooks (`/webhooks.md`), topic `payments` |
| Calendar sync | iCal export (`/r/<slug>/calendar.ics`) |
| Post the current list as an image in a chat | Lineup image (`/r/<slug>.jpg`) |
| Read-only "when is the next rolê" question | Plain-text export (`/r/<slug>.txt`) |

## Discovery

- `/llms.txt` — a short, LLM-friendly index of this site following
  the [llmstxt.org](https://llmstxt.org) convention. Points at
  this file, `/api.md`, `/webhooks.md`, and `/atualizar.md`.
- Every page served by Rolezinho includes an HTTP header
  `X-Llm-Help: /agents.md` so an agent fetching a resource can
  discover this guide without a separate request.
- `/robots.txt` lists these doc files as crawl-friendly.
