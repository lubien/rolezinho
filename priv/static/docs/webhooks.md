# Rolezinho webhooks

> Audience: humans and LLMs building something that reacts when a
> rolê changes: a bot that posts the updated list in a chat, a
> spreadsheet that tracks payments, a dashboard. This document is
> the full contract.

A webhook is an HTTPS URL of yours. When a rolê you created changes,
Rolezinho sends a signed `POST` with JSON to that URL. No polling, no
API key.

## Who can use them

Only the person who created the rolê, signed in with their account.
Holding the organizer link of a rolê is not enough: a webhook sends
the rolê's data (names, form answers) to an address of your choice,
so only the owner can attach one. If a rolê moves to another owner,
the previous owner's webhooks stop receiving it.

## Setup

1. Sign in and open **Preferências → Webhooks**
   (`https://<host>/me/webhooks`). Create a webhook with a name and
   a URL.
2. Press **Testar**. Rolezinho sends a `ping`. When your URL answers
   with a `2xx`, the webhook is ready. An untested webhook receives
   nothing and can't be attached. Changing the URL requires a new
   test.
3. Open the edit page of one of your rolês, then **Webhooks**
   (`https://<host>/admin/r/<slug>/webhooks`). Press **Ligar** on a
   ready webhook and pick the topics it should hear about.

One webhook can be attached to as many of your rolês as you like.
You can pause a webhook everywhere (in Preferências) or only for one
rolê (on that rolê's webhooks page). Deleting a webhook removes it
from every rolê. When you clone one of your rolês, the copy keeps
the same webhooks and topics.

Limits: 20 webhooks per account; one test per webhook every 10
seconds.

## URL requirements

- `https://` only. No username or password in the URL.
- The host must resolve to public addresses only. Private, loopback,
  link-local, and other reserved addresses are refused, both when you
  save the URL and on every delivery.
- Redirects are not followed: a `3xx` counts as a failure.
- Your endpoint must answer within 5 seconds. Reply `2xx` first, and
  do slow work afterwards.

## Topics

Each rolê's attachment picks any of these topics:

| Topic | Sent when |
|---|---|
| `queue` | Someone joins, leaves, or is promoted; answers to the join form change; list sizes or auto-promotion change. |
| `payments` | A payment mark or a contribution changes on someone's row. |
| `status` | The rolê's status changes (`active`, `maybe`, `payments_only`, `done`), or it is hidden or shown. |
| `details` | Anything else: title, description, date, place, slug, password, join form fields, price, split method, Pix key. |

Deletion is not a topic: every attached webhook hears about it.

## Event types

The type is in the `X-Rolezinho-Event` header and in the body's
`type` field.

| Type | When |
|---|---|
| `ping` | The test button. |
| `event.changed` | A rolê changed in at least one of the topics the attachment listens to. |
| `event.deleted` | The rolê was deleted. Sent to every attached webhook, whatever its topics. |

## Request

```
POST /your/path HTTP/1.1
Content-Type: application/json
User-Agent: Rolezinho-Webhooks/1
X-Rolezinho-Delivery: 4821
X-Rolezinho-Event: event.changed
X-Rolezinho-Signature: t=1765800000,v1=5f2c...e1
```

### `event.changed`

```json
{
  "id": 4821,
  "type": "event.changed",
  "occurred_at": "2026-12-15T21:04:11Z",
  "changes": ["queue", "payments"],
  "event": {
    "slug": "pelada-quinta",
    "title": "Pelada de quinta",
    "status": "active",
    "hidden": false,
    "category": "Futebol",
    "local": "Quadra do Parque",
    "starts_at": "2026-12-17T22:00:00Z",
    "ends_at": null,
    "main_capacity": 14,
    "wait_enabled": true,
    "filled_count": 9,
    "price_cents": 1500,
    "pix_key": "pelada@example.com",
    "pix_key_type": "email",
    "group_slug": "turma-da-quinta",
    "role": null,
    "created_at": "2026-12-10T18:30:00Z",
    "updated_at": "2026-12-15T21:04:11Z",
    "url": "https://<host>/r/pelada-quinta",
    "header": "...",
    "footer": "",
    "wait_intro": "Lista de reserva",
    "form_fields": [
      {"id": "name", "label": "Nome", "type": "text", "required": true, "locked": true, "placeholder": "Como te chamam no grupo"}
    ],
    "main": [
      {"index": 1, "name": "Ana", "paid": true, "values": {}, "joined_at": "2026-12-10T18:31:02Z"},
      {"index": 2, "name": "", "paid": false, "values": {}, "joined_at": null}
    ],
    "wait": []
  }
}
```

- `changes` lists the topics that changed **and** that this
  attachment listens to. It is never empty.
- `event` is the rolê's full state right after the change: the same
  object `GET /api/v1/events/:slug` returns (see `/api.md`). The
  rolê's password and its organizer link are never included.
- `main` always has `main_capacity` rows; an empty slot has
  `"name": ""`.

### `event.deleted`

```json
{
  "id": 4822,
  "type": "event.deleted",
  "occurred_at": "2026-12-15T21:10:00Z",
  "event": {"slug": "pelada-quinta", "...": "the last state before deletion"}
}
```

### `ping`

```json
{"id": 4800, "type": "ping", "occurred_at": "2026-12-15T20:59:00Z"}
```

## Verifying the signature

Every request carries `X-Rolezinho-Signature: t=<unix seconds>,v1=<hex>`.
`<hex>` is HMAC-SHA256, in lowercase hex, of the string
`<t>.<raw body>`, keyed with the webhook's signing secret (shown on
the webhook's page; use the whole value, including the `whsec_`
prefix).

To verify:

1. Read the **raw** request body, before any JSON parsing.
2. Recompute the HMAC over `<t>.<raw body>` and compare it with `v1`
   in constant time.
3. Reject requests whose `t` is more than 5 minutes from your clock,
   so a captured request can't be replayed later.

Node.js:

```js
import crypto from "node:crypto";

export function verifyRolezinho(rawBody, header, secret, toleranceSeconds = 300) {
  const parts = Object.fromEntries(header.split(",").map((part) => part.split("=")));
  const timestamp = Number(parts.t);
  if (!Number.isInteger(timestamp)) return false;
  if (Math.abs(Date.now() / 1000 - timestamp) > toleranceSeconds) return false;

  const expected = crypto
    .createHmac("sha256", secret)
    .update(`${timestamp}.`)
    .update(rawBody)
    .digest("hex");

  const received = Buffer.from(parts.v1 ?? "", "utf8");
  const wanted = Buffer.from(expected, "utf8");
  return received.length === wanted.length && crypto.timingSafeEqual(received, wanted);
}
```

Python:

```python
import hashlib
import hmac
import time


def verify_rolezinho(raw_body: bytes, header: str, secret: str, tolerance: int = 300) -> bool:
    parts = dict(part.split("=", 1) for part in header.split(",") if "=" in part)
    try:
        timestamp = int(parts["t"])
    except (KeyError, ValueError):
        return False
    if abs(time.time() - timestamp) > tolerance:
        return False

    expected = hmac.new(
        secret.encode(), f"{timestamp}.".encode() + raw_body, hashlib.sha256
    ).hexdigest()
    return hmac.compare_digest(expected, parts.get("v1", ""))
```

## Delivery

- A delivery succeeds when your endpoint answers `2xx` within 5
  seconds. Anything else is a failed attempt.
- A failed delivery is retried, up to 5 attempts in total, over a
  few minutes. Every attempt is signed again with a fresh `t`.
- **Retries keep the same `id`** (and the same
  `X-Rolezinho-Delivery` header). Store the ids you have processed
  and skip repeats.
- **Order is not guaranteed.** Two quick changes can arrive in either
  order. Each payload carries the full state, so keep the one with
  the latest `occurred_at` and ignore older ones.
- A paused webhook or attachment receives nothing for as long as it
  is paused; changes made meanwhile are not replayed later.

## Automatic disabling

When 100 deliveries **in a row** fail (each one after all its
retries), the webhook disables itself. Its page shows it as
disabled. Fix your endpoint, then press **Testar** again: a `2xx`
turns it back on. Any successful delivery resets the count. Its page
also lists the last 20 deliveries with their outcome, which is the
first place to look when something isn't arriving.
