# RoadmapX sync backend

The schema in [`schema.sql`](schema.sql) is already applied to the live
project. Re-running it is safe — every statement is idempotent, and it has been
verified by applying it twice in a row.

## Credentials

`SUPABASE_URL` and `SUPABASE_ANON_KEY` reach the app as build-time defines. The
real values live in `dart_defines.json` at the repository root, which is
**gitignored**: this repository is public, and while the anon key grants nothing
on its own (RLS is what protects the data), publishing it invites strangers to
burn the project's free-tier signup and email quota. Copy
`dart_defines.example.json` to `dart_defines.json` on a new machine.

```sh
flutter run   --dart-define-from-file=dart_defines.json
flutter build apk --release --dart-define-from-file=dart_defines.json
```

In VS Code, pick **RoadmapX (sync enabled)** from the run menu —
[`.vscode/launch.json`](../.vscode/launch.json) passes the file for you.

Without the defines the app still builds and runs; it stays local-only and the
Premium screen reports that sync is unavailable.

## Before you ship: turn off email confirmation

The project currently has **Confirm email ON** with Supabase's built-in SMTP,
which is rate limited to a handful of messages per hour and is meant for
development only. Testing hit that limit immediately
(`over_email_send_rate_limit`), and real users would hit it too — they would
create an account and then never receive the confirmation mail.

Two ways out, and for this product the first is better:

1. **Authentication → Sign In / Providers → Email → turn off "Confirm email".**
   Verification buys little here: an account is worthless until you activate it
   by hand, and you are already exchanging email with the user to do that.
2. Configure custom SMTP (Resend, SendGrid, Postmark) under **Project Settings
   → Authentication → SMTP Settings**, if you want verified addresses.

## Google Play subscriptions (how Premium is sold)

Premium is the Play subscription `roadmapx_premium` with two base plans,
`monthly` and `yearly`. The app buys it with the user's account id attached,
then sends the purchase token to the `play-billing` Edge Function. That
function asks Google for the real subscription state, stores it in
`play_subscriptions`, acknowledges it, and sets `profiles.premium_until` to
Google's expiry. On every launch the app asks the function to re-check the
account's tokens, which is how renewals, cancellations and refunds arrive.

One-time setup:

1. Run the latest `schema.sql` (adds `play_subscriptions`).
2. Google Cloud console, in the project linked to Play Console: create a
   service account and a JSON key for it.
3. Play Console → Users and permissions → invite the service account's email
   with **View financial data** and **Manage orders and subscriptions**
   (app-level access to RoadmapX is enough). It can take up to a day to work.
4. Store the key and deploy (run these yourself; do not paste the key
   anywhere else):

   ```sh
   supabase secrets set GOOGLE_PLAY_SERVICE_ACCOUNT="$(cat path/to/key.json)"
   supabase functions deploy play-billing
   ```

Hand-granted Premium (the admin panel or the table editor, below) still works
and is never shortened by Play: Play only extends `premium_until`, and only
withdraws time it granted itself.

## Activating a paying user by hand

1. They tap **Settings → Sync → Premium**, create an account, and send you the
   account email shown on that screen.
2. Once they have paid: **Table Editor → `profiles`** → find the row by `email`
   → set `is_premium` to `true`. Optionally set `premium_until` to the end of
   the billing period and note who they are in `note`.
3. Their app picks it up on the next foreground, or immediately if they tap
   "I have paid — check again". Nothing to deploy, no admin site to maintain.

To revoke, set `is_premium` back to `false`. The policies read it live, so
access stops on the next request. Their local data is untouched and the app
keeps working offline.

## What the gate actually enforces

Verified end to end against this project, with two throwaway accounts:

| Check | Result |
| --- | --- |
| Signup trigger creates a `profiles` row | pass |
| New accounts default to not premium | pass |
| Unactivated account cannot write | pass — HTTP 403 |
| Activated account can write | pass — HTTP 201 |
| Activated account reads its own rows | pass |
| A different activated account sees nothing | pass |
| Revoking `is_premium` cuts reads off immediately | pass |
| An elapsed `premium_until` counts as lapsed | pass |
| Clients cannot hard-delete rows (tombstones survive) | pass |

The important consequence: entitlement is enforced by Postgres, not by the
client. A patched build that forces the premium flag locally still receives
nothing, because every policy on `records` calls `public.is_premium()`.

## Checking on a user

```sql
-- Who is active?
select email, is_premium, premium_until, note, created_at
from profiles
where is_premium
order by created_at desc;

-- How much is one account storing?
select collection, count(*), max(server_updated_at) as last_write
from records
where user_id = (select id from profiles where email = 'them@example.com')
group by collection;
```

## Schema notes

`public` holds exactly two tables:

- **`profiles`** — one row per account plus the manually flipped premium
  switch. Readable by its owner, writable only by the service role, so a client
  cannot promote itself.
- **`records`** — every synced row from every collection, as `jsonb`. One
  generic table rather than one per model, so adding a field to a Dart model
  needs no migration here, one set of policies covers everything, and one
  realtime subscription carries all collections.

Earlier experimental tables (`goals`, `milestones`, `tasks`, `roadmap_items`)
were dropped along with their triggers and the `touch_updated_at` function.
`auth.schema_migrations` and `realtime.schema_migrations` are Supabase's own
internals and were left alone.

## Admin panel

**Settings → Account → Manage subscriptions** (visible only to admins) lists
every account with its status and grants **1 month / 6 months / 1 year**, or
revokes.

Periods **extend** rather than reset: granting a month to someone with two
weeks left leaves them six weeks. A period that was revoked or has already
elapsed is *not* carried forward — a grant after either starts from today. A
lifetime account (`premium_until` null) is never downgraded to a fixed term.
That arithmetic lives in `public.grant_premium()` so two admins acting at once
cannot silently shorten a subscription.

### Making someone an admin

There is deliberately no way to do this from the app. In the SQL editor:

```sql
insert into public.admins (user_id)
select id from auth.users where email = 'them@example.com'
on conflict do nothing;
```

To remove: `delete from public.admins where user_id = (select id from auth.users where email = '...');`

The screen is hidden from non-admins, but that is convenience, not the
boundary: `grant_premium()` re-checks `is_admin()` before every write, and the
`profiles` policies refuse reads of other people's rows. A patched client gets
nothing.

### Why the panel is in the app and not a web page

It needs to write `profiles`, which RLS only allows for admins — so it must run
as a signed-in admin. A static hosted page could only do that by embedding a
`service_role` key, which bypasses every policy in the database and is unsafe
to ship in any client.

## AI (one shared Gemini key, admin-controlled limits)

Users never enter a Gemini key — the app has no field for it any more, and
any key saved by an older build is deleted on startup. Every AI request goes
to the `gemini` Edge Function with the user's session. The function:

1. checks the session;
2. calls `use_ai_request()`, which allows the request only if AI is switched
   on, the account isn't blocked, and it is under its limits — and counts it:

   | Plan | Limit | Used for |
   |---|---|---|
   | Free (signed in) | a few requests a month (default 3) | AI-built plans only |
   | Premium | per-minute, daily and monthly caps (defaults 5 / 20 / 300) | Plans and the AI coach |

3. rebuilds the request from an allow-list (text only, no tools or search,
   one candidate, answer length capped, body at most 60,000 characters), so a
   patched app can't use the proxy as a general-purpose Gemini API;
4. calls Gemini with the project's key (a secret, never in the app) and
   records the tokens used. A request that fails is given back
   (`refund_ai_request`, callable only by the function).

Google-side failures (your key, your quota, a bad model name) are logged and
shown to users only as "AI is busy right now".

### One-time setup

```sh
# 1. Run the latest schema.sql in the SQL editor
#    (adds ai_settings, per-account limits, usage, refunds and the admin
#    functions). It is safe to re-run.
# 2. Store the key and deploy the function — in this order, after step 1:
supabase secrets set GEMINI_API_KEY=your-gemini-key
supabase secrets set AI_MODEL=gemini-3.8-flash     # optional
supabase functions deploy gemini
```

Use a key from a billing-enabled Google project, and set a **budget alert**
on it in Google Cloud (Billing → Budgets & alerts) as a last line of defence.

### Controlling cost

**Me → Manage subscriptions → AI limits** (admins only):

- **AI switched on** — the kill switch; off refuses every request at once.
- **Free AI plans per month** — the allowance for signed-in free accounts
  (default 3; 0 turns AI off for them).
- **Requests per day / month / minute** per account. Defaults: 20 a day,
  300 a month, 5 a minute.
- **Max answer length** — output tokens per request (thinking included).
- **Use this month** — every account's requests and tokens; tap one to give
  it a custom daily limit or **block** it.

Worst-case monthly spend ≈ (Premium accounts × monthly limit + free
accounts × free plans per month) × cost per request. Lower the monthly limit if that number is too high.

The same can be done in SQL:

```sql
update ai_settings set daily_limit = 10, monthly_limit = 150;
update profiles set ai_blocked = true where email = 'them@example.com';
-- Requests and tokens per account this month:
select p.email, sum(a.count) as requests, sum(a.tokens) as tokens
from ai_usage a join profiles p on p.id = a.user_id
where a.day >= date_trunc('month', now())
group by p.email order by requests desc;
```

## Switching the AI model (Gemini or NVIDIA)

The `gemini` Edge Function can answer with Google Gemini or with a model on
NVIDIA's API (build.nvidia.com). An admin picks one in the app under
Admin → AI usage & limits → **AI model**. The switch applies to the next
request; no app update is needed, and older app versions keep working.

One-time setup:

1. Run the latest `schema.sql` (adds `ai_settings.provider` and
   `set_ai_provider()`).
2. Set the key for each provider you want to use. Keys live only on the
   server, never in the app:
   ```
   npx supabase secrets set NVIDIA_API_KEY=nvapi-... --project-ref xaolpbqnkuemrpjsbdio
   ```
   Optional: `NVIDIA_MODEL` (default `moonshotai/kimi-k3.1-pro`),
   `NVIDIA_REASONING_EFFORT` (default `low`; set to an empty value for a
   model that doesn't support it), `NVIDIA_TIMEOUT_MS` (default 120000).
3. Redeploy the function:
   ```
   npx supabase functions deploy gemini --project-ref xaolpbqnkuemrpjsbdio --use-api
   ```

If the selected provider has no key set, AI requests fail with "AI is not
configured on the server yet" and the user's request is refunded.
