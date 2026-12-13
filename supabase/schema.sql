-- RoadmapX sync backend
-- Paste into the Supabase SQL editor (Dashboard → SQL Editor → New query).
-- Safe to re-run: every statement is idempotent.

-- ─────────────────────────────────────────────────────────────
-- profiles — one row per account, and the premium switch
-- ─────────────────────────────────────────────────────────────
-- is_premium is flipped by hand from the Supabase table editor. It is
-- deliberately NOT user-writable: the RLS policies below grant the account
-- holder read access only, so a patched client cannot promote itself.

create table if not exists public.profiles (
  id            uuid primary key references auth.users on delete cascade,
  email         text,
  is_premium    boolean     not null default false,
  premium_until timestamptz,                    -- null = no expiry
  note          text,                           -- free-text: who they are, what they paid
  created_at    timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "read own profile" on public.profiles;
create policy "read own profile" on public.profiles
  for select using (auth.uid() = id);

-- No insert/update/delete policies: only the service role (the dashboard, and
-- the trigger below, which is security definer) can write this table.

-- Create the profile row automatically on signup so there is always something
-- to flip when the user asks for premium.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, email)
  values (new.id, new.email)
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Backfill for accounts that already existed when this schema was applied.
-- Without a profiles row there is nothing to flip, so such a user could never
-- be activated no matter what they paid.
insert into public.profiles (id, email)
select id, email from auth.users
on conflict (id) do nothing;

-- ─────────────────────────────────────────────────────────────
-- is_premium() — the single gate the sync table is guarded by
-- ─────────────────────────────────────────────────────────────
create or replace function public.is_premium(uid uuid)
returns boolean
language sql
security definer set search_path = public
stable
as $$
  select coalesce(
    (select p.is_premium
            and (p.premium_until is null or p.premium_until > now())
     from public.profiles p
     where p.id = uid),
    false);
$$;

-- ─────────────────────────────────────────────────────────────
-- records — every synced row, from every collection
-- ─────────────────────────────────────────────────────────────
-- One generic table rather than one table per model. The client already
-- serializes each row to JSON for file backup, so reusing that shape means
-- adding a field to a Dart model needs no migration here, one RLS policy
-- covers everything, and one realtime subscription carries all collections.
--
--   updated_at        — the device's clock. The merge key (last-writer-wins).
--   server_updated_at — Postgres's clock, set by trigger. The *pull cursor*,
--                       so a device with a skewed clock cannot make its rows
--                       invisible to peers by dating them in the past.

create table if not exists public.records (
  user_id           uuid        not null references auth.users on delete cascade,
  collection        text        not null,
  uid               text        not null,
  data              jsonb       not null,
  updated_at        timestamptz not null,
  deleted_at        timestamptz,
  server_updated_at timestamptz not null default now(),
  primary key (user_id, collection, uid)
);

create index if not exists records_pull_idx
  on public.records (user_id, server_updated_at);

create or replace function public.touch_server_updated_at()
returns trigger
language plpgsql
as $$
begin
  -- Last writer wins by the client's updated_at: a device pushing an older
  -- row (e.g. after restoring an old backup) must not overwrite a newer one.
  if tg_op = 'UPDATE' and new.updated_at < old.updated_at then
    return old;
  end if;
  new.server_updated_at := now();
  return new;
end $$;

drop trigger if exists records_touch on public.records;
create trigger records_touch
  before insert or update on public.records
  for each row execute function public.touch_server_updated_at();

alter table public.records enable row level security;

-- Every policy carries the premium check as well as the ownership check, so
-- lapsing a subscription stops sync server-side rather than relying on the
-- client to disable itself.
drop policy if exists "own records read" on public.records;
create policy "own records read" on public.records
  for select using (auth.uid() = user_id and public.is_premium(auth.uid()));

drop policy if exists "own records insert" on public.records;
create policy "own records insert" on public.records
  for insert with check (auth.uid() = user_id and public.is_premium(auth.uid()));

drop policy if exists "own records update" on public.records;
create policy "own records update" on public.records
  for update using (auth.uid() = user_id and public.is_premium(auth.uid()))
         with check (auth.uid() = user_id and public.is_premium(auth.uid()));

-- No delete policy. Rows are tombstoned (deleted_at), never removed — a peer
-- that has not synced yet still needs to learn that the row went away.

-- ─────────────────────────────────────────────────────────────
-- Realtime
-- ─────────────────────────────────────────────────────────────
-- Broadcasts row changes to subscribed clients. RLS is enforced on the
-- realtime stream too, so each device only receives its own rows.
--
-- Postgres has no "add table if not exists" for publications, and a plain
-- ALTER errors once the table is already a member. Since this file is applied
-- as one implicit transaction, that error would roll back everything else in
-- it — so the membership is checked first.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'records'
  ) then
    alter publication supabase_realtime add table public.records;
  end if;
end $$;

-- Needed for realtime to report which row changed on an update.
alter table public.records replica identity full;

-- ─────────────────────────────────────────────────────────────
-- admins — who may activate other people's accounts
-- ─────────────────────────────────────────────────────────────
-- Membership is granted by hand from the table editor, exactly like premium.
-- There is deliberately no way to add yourself from the client.

create table if not exists public.admins (
  user_id    uuid primary key references auth.users on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.admins enable row level security;

drop policy if exists "read own admin row" on public.admins;
create policy "read own admin row" on public.admins
  for select using (auth.uid() = user_id);

create or replace function public.is_admin(uid uuid)
returns boolean
language sql
security definer set search_path = public
stable
as $$
  select exists (select 1 from public.admins a where a.user_id = uid);
$$;

-- Admins can see and edit every profile. Ordinary users keep their existing
-- read-own-row policy and still cannot write their own premium flag.
drop policy if exists "admins read all profiles" on public.profiles;
create policy "admins read all profiles" on public.profiles
  for select using (public.is_admin(auth.uid()));

drop policy if exists "admins update profiles" on public.profiles;
create policy "admins update profiles" on public.profiles
  for update using (public.is_admin(auth.uid()))
         with check (public.is_admin(auth.uid()));

-- ─────────────────────────────────────────────────────────────
-- grant_premium() — the one operation the admin screen performs
-- ─────────────────────────────────────────────────────────────
-- A function rather than a bare UPDATE so the *extension* rule lives on the
-- server: granting a month to someone with two weeks left gives them six
-- weeks, not four. Doing that arithmetic in the client would let two admins
-- racing each other silently shorten a subscription.
--
-- months = 0 revokes. A null premium_until means no expiry.

create or replace function public.grant_premium(
  target_email text,
  months int
)
returns table (email text, is_premium boolean, premium_until timestamptz)
language plpgsql
security definer set search_path = public
as $$
declare
  target       uuid;
  cur_premium  boolean;
  cur_until    timestamptz;
  base         timestamptz;
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'not authorised';
  end if;

  select p.id, p.is_premium, p.premium_until
    into target, cur_premium, cur_until
  from public.profiles p
  where p.email = target_email;

  if target is null then
    raise exception 'no account for %', target_email;
  end if;

  if months <= 0 then
    -- premium_until is left as it stands: it is a record of when access
    -- lapsed, and the admin screen shows it as "Expired <date>".
    update public.profiles p set is_premium = false where p.id = target;

  elsif cur_premium and cur_until is null then
    -- Already unlimited. Stamping an expiry here would silently downgrade a
    -- lifetime account into a fixed term.
    update public.profiles p set is_premium = true where p.id = target;

  else
    -- Extend only from time the account still actually holds. A period that
    -- was revoked, or that has already elapsed, must not be carried forward:
    -- granting one month after a revoke has to mean one month from today.
    base := case
              when cur_premium and cur_until is not null and cur_until > now()
                then cur_until
              else now()
            end;

    update public.profiles p
      set is_premium = true,
          premium_until = base + make_interval(months => months)
      where p.id = target;
  end if;

  return query
    select p.email, p.is_premium, p.premium_until
    from public.profiles p where p.id = target;
end $$;

revoke all on function public.grant_premium(text, int) from public;
grant execute on function public.grant_premium(text, int) to authenticated;

-- ─────────────────────────────────────────────────────────────
-- AI — shared Gemini key, admin-set limits, per-user usage
-- ─────────────────────────────────────────────────────────────
-- Users never supply a key. Every AI request goes through the `gemini` Edge
-- Function, which holds the project's key as a secret and asks
-- use_ai_request() first. That one function decides whether the call may
-- go out: AI switched on, account not blocked, and under the caps —
--   Premium: per-minute, daily and monthly caps;
--   Free (signed in): a small monthly allowance of AI-built plans.
-- A request Gemini fails is handed back (refund_ai_request). Admins change
-- the caps from the app (Admin → AI limits) through set_ai_settings() and
-- set_user_ai(), which re-check is_admin() on the server.

-- One row of global settings.
create table if not exists public.ai_settings (
  id                boolean primary key default true check (id),
  enabled           boolean not null default true,  -- the kill switch
  daily_limit       int not null default 20  check (daily_limit >= 0),
  monthly_limit     int not null default 300 check (monthly_limit >= 0),
  per_minute_limit  int not null default 5   check (per_minute_limit between 1 and 60),
  max_output_tokens int not null default 8192 check (max_output_tokens between 512 and 16384),
  updated_at        timestamptz not null default now()
);
insert into public.ai_settings (id) values (true) on conflict do nothing;
-- AI-built plans a free, signed-in account gets each calendar month.
-- 0 turns AI off for free accounts.
alter table public.ai_settings add column if not exists free_monthly_limit int
  not null default 3 check (free_monthly_limit >= 0);

alter table public.ai_settings enable row level security;

-- Anyone signed in may read the limits (the app shows them); nobody writes
-- directly — admins go through set_ai_settings().
drop policy if exists "signed in read ai settings" on public.ai_settings;
create policy "signed in read ai settings" on public.ai_settings
  for select to authenticated using (true);

-- Per-account overrides. Null daily limit = the global one.
alter table public.profiles add column if not exists ai_daily_limit int
  check (ai_daily_limit is null or ai_daily_limit >= 0);
alter table public.profiles add column if not exists ai_blocked boolean
  not null default false;

-- One row per account per UTC day.
create table if not exists public.ai_usage (
  user_id uuid not null references auth.users on delete cascade,
  day     date not null default (now() at time zone 'utc')::date,
  count   int  not null default 0,
  primary key (user_id, day)
);
alter table public.ai_usage add column if not exists tokens bigint not null default 0;
alter table public.ai_usage add column if not exists minute_start timestamptz;
alter table public.ai_usage add column if not exists minute_count int not null default 0;

alter table public.ai_usage enable row level security;

drop policy if exists "read own ai usage" on public.ai_usage;
create policy "read own ai usage" on public.ai_usage
  for select using (auth.uid() = user_id);

drop policy if exists "admins read ai usage" on public.ai_usage;
create policy "admins read ai usage" on public.ai_usage
  for select using (public.is_admin(auth.uid()));

-- The old version took the cap from the caller; the cap now lives here.
drop function if exists public.use_ai_request(int);

-- An earlier build had a separate free-plan counter; it is folded in here.
drop function if exists public.use_free_ai_request(int);

-- Counts one request for the caller if every check passes. Returns
-- { ok, reason, premium, used, limit, max_output_tokens }. reason is one of
-- disabled, blocked, not_premium, free_monthly, per_minute, daily, monthly.
create or replace function public.use_ai_request()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid        uuid := auth.uid();
  today      date := (now() at time zone 'utc')::date;
  s          public.ai_settings;
  p          public.profiles;
  u          public.ai_usage;
  day_limit  int;
  month_used int;
  is_paid    boolean;
begin
  if uid is null then
    raise exception 'not signed in';
  end if;

  select * into s from public.ai_settings where id;
  if not coalesce(s.enabled, false) then
    return jsonb_build_object('ok', false, 'reason', 'disabled');
  end if;

  select * into p from public.profiles where id = uid;
  if p.ai_blocked then
    return jsonb_build_object('ok', false, 'reason', 'blocked');
  end if;

  is_paid := public.is_premium(uid);
  if not is_paid and s.free_monthly_limit = 0 then
    return jsonb_build_object('ok', false, 'reason', 'not_premium');
  end if;

  day_limit := coalesce(p.ai_daily_limit, s.daily_limit);

  insert into public.ai_usage (user_id, day) values (uid, today)
    on conflict (user_id, day) do nothing;
  -- Locking today's row makes concurrent calls from one user queue up.
  select * into u from public.ai_usage
    where user_id = uid and day = today for update;

  if not is_paid then
    select coalesce(sum(a.count), 0) into month_used from public.ai_usage a
      where a.user_id = uid and a.day >= date_trunc('month', today)::date;
    if month_used >= s.free_monthly_limit then
      return jsonb_build_object('ok', false, 'reason', 'free_monthly',
                                'used', month_used,
                                'limit', s.free_monthly_limit);
    end if;
    update public.ai_usage set count = count + 1
      where user_id = uid and day = today;
    return jsonb_build_object('ok', true, 'premium', false,
                              'used', month_used + 1,
                              'limit', s.free_monthly_limit,
                              'max_output_tokens', s.max_output_tokens);
  end if;

  if u.count >= day_limit then
    return jsonb_build_object('ok', false, 'reason', 'daily',
                              'used', u.count, 'limit', day_limit);
  end if;

  select coalesce(sum(a.count), 0) into month_used from public.ai_usage a
    where a.user_id = uid and a.day >= date_trunc('month', today)::date;
  if month_used >= s.monthly_limit then
    return jsonb_build_object('ok', false, 'reason', 'monthly',
                              'used', month_used, 'limit', s.monthly_limit);
  end if;

  if u.minute_start is not null and u.minute_start > now() - interval '1 minute' then
    if u.minute_count >= s.per_minute_limit then
      return jsonb_build_object('ok', false, 'reason', 'per_minute');
    end if;
    update public.ai_usage
      set count = count + 1, minute_count = minute_count + 1
      where user_id = uid and day = today;
  else
    update public.ai_usage
      set count = count + 1, minute_start = now(), minute_count = 1
      where user_id = uid and day = today;
  end if;

  return jsonb_build_object('ok', true, 'premium', true, 'used', u.count + 1,
                            'limit', day_limit,
                            'max_output_tokens', s.max_output_tokens);
end $$;

revoke all on function public.use_ai_request() from public;
grant execute on function public.use_ai_request() to authenticated;

-- Adds the tokens Gemini reports for a finished request to today's row, so
-- admins can see what each account actually costs.
create or replace function public.record_ai_tokens(n int)
returns void
language sql
security definer
set search_path = public
as $$
  update public.ai_usage set tokens = tokens + greatest(n, 0)
  where user_id = auth.uid() and day = (now() at time zone 'utc')::date;
$$;

revoke all on function public.record_ai_tokens(int) from public;
grant execute on function public.record_ai_tokens(int) to authenticated;

-- Gives a request back when Gemini failed, so a server error doesn't cost
-- anyone a request. Only the Edge Function (service role) may call it;
-- otherwise anyone could refund themselves forever.
create or replace function public.refund_ai_request(target uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.ai_usage set count = greatest(count - 1, 0)
    where user_id = target and day = (now() at time zone 'utc')::date;
$$;

revoke all on function public.refund_ai_request(uuid) from public;
revoke all on function public.refund_ai_request(uuid) from authenticated;
grant execute on function public.refund_ai_request(uuid) to service_role;

-- How many AI requests the caller has made this calendar month (UTC).
create or replace function public.ai_requests_this_month()
returns int
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(sum(count), 0)::int from public.ai_usage
    where user_id = auth.uid()
      and day >= date_trunc('month', now() at time zone 'utc')::date;
$$;

revoke all on function public.ai_requests_this_month() from public;
grant execute on function public.ai_requests_this_month() to authenticated;

-- What the app shows the user: used and allowed, today and this month.
create or replace function public.ai_usage_status()
returns jsonb
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  uid   uuid := auth.uid();
  today date := (now() at time zone 'utc')::date;
  s     public.ai_settings;
  p     public.profiles;
begin
  if uid is null then
    raise exception 'not signed in';
  end if;
  select * into s from public.ai_settings where id;
  select * into p from public.profiles where id = uid;
  return jsonb_build_object(
    'enabled',       s.enabled and not coalesce(p.ai_blocked, false),
    'is_premium',    public.is_premium(uid),
    'free_monthly_limit', s.free_monthly_limit,
    'used_today',    coalesce((select a.count from public.ai_usage a
                               where a.user_id = uid and a.day = today), 0),
    'daily_limit',   coalesce(p.ai_daily_limit, s.daily_limit),
    'used_month',    coalesce((select sum(a.count) from public.ai_usage a
                               where a.user_id = uid
                                 and a.day >= date_trunc('month', today)::date), 0),
    'monthly_limit', s.monthly_limit
  );
end $$;

revoke all on function public.ai_usage_status() from public;
grant execute on function public.ai_usage_status() to authenticated;

-- Admin: change the global settings.
drop function if exists public.set_ai_settings(boolean, int, int, int, int);
create or replace function public.set_ai_settings(
  enabled boolean,
  daily_limit int,
  monthly_limit int,
  per_minute_limit int,
  max_output_tokens int,
  free_monthly_limit int
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'not authorised';
  end if;
  update public.ai_settings s set
    enabled = set_ai_settings.enabled,
    daily_limit = set_ai_settings.daily_limit,
    monthly_limit = set_ai_settings.monthly_limit,
    per_minute_limit = set_ai_settings.per_minute_limit,
    max_output_tokens = set_ai_settings.max_output_tokens,
    free_monthly_limit = set_ai_settings.free_monthly_limit,
    updated_at = now()
  where s.id;
end $$;

revoke all on function public.set_ai_settings(boolean, int, int, int, int, int) from public;
grant execute on function public.set_ai_settings(boolean, int, int, int, int, int) to authenticated;

-- Admin: one account's daily limit (null = the global one) and block switch.
create or replace function public.set_user_ai(
  target_email text,
  daily_limit int,
  blocked boolean
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'not authorised';
  end if;
  update public.profiles p
    set ai_daily_limit = set_user_ai.daily_limit,
        ai_blocked = set_user_ai.blocked
    where p.email = target_email;
  if not found then
    raise exception 'no account for %', target_email;
  end if;
end $$;

revoke all on function public.set_user_ai(text, int, boolean) from public;
grant execute on function public.set_user_ai(text, int, boolean) to authenticated;

-- Admin: every account's AI use, heaviest this month first.
create or replace function public.admin_ai_usage()
returns table (
  email          text,
  is_premium     boolean,
  ai_daily_limit int,
  ai_blocked     boolean,
  used_today     int,
  used_month     int,
  tokens_month   bigint
)
language plpgsql
security definer
stable
set search_path = public
as $$
declare
  today date := (now() at time zone 'utc')::date;
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'not authorised';
  end if;
  return query
    select p.email,
           public.is_premium(p.id),
           p.ai_daily_limit,
           p.ai_blocked,
           coalesce(sum(a.count) filter (where a.day = today), 0)::int,
           coalesce(sum(a.count), 0)::int,
           coalesce(sum(a.tokens), 0)::bigint
    from public.profiles p
    left join public.ai_usage a
      on a.user_id = p.id and a.day >= date_trunc('month', today)::date
    group by p.id
    order by 6 desc, p.email;
end $$;

revoke all on function public.admin_ai_usage() from public;
grant execute on function public.admin_ai_usage() to authenticated;

-- ─────────────────────────────────────────────────────────────
-- Google Play subscriptions
-- ─────────────────────────────────────────────────────────────
-- The app never sets premium itself. After a purchase it sends the Play
-- purchase token to the play-billing Edge Function, which asks Google for the
-- subscription's real state and, if it is paid, extends profiles.premium_until
-- to Google's expiry time. Everything else (sync RLS, AI caps) keeps reading
-- is_premium() exactly as it did for hand-granted accounts.
--
-- One row per purchase token. The token is the primary key, so one purchase
-- can never be attached to two accounts.

create table if not exists public.play_subscriptions (
  purchase_token text primary key,
  user_id        uuid not null references auth.users on delete cascade,
  product_id     text not null,
  base_plan_id   text,
  state          text not null,          -- Google's SUBSCRIPTION_STATE_*
  expires_at     timestamptz,
  auto_renewing  boolean,
  updated_at     timestamptz not null default now()
);

create index if not exists play_subscriptions_user on public.play_subscriptions (user_id);

alter table public.play_subscriptions enable row level security;

-- Users may see their own purchases (the Premium screen shows the plan);
-- only the Edge Function, with the service role, writes.
drop policy if exists "read own play subscriptions" on public.play_subscriptions;
create policy "read own play subscriptions" on public.play_subscriptions
  for select using (auth.uid() = user_id);

drop policy if exists "admins read play subscriptions" on public.play_subscriptions;
create policy "admins read play subscriptions" on public.play_subscriptions
  for select using (public.is_admin(auth.uid()));

-- ── AI provider switch ─────────────────────────────────────
-- Which model answers the app's AI requests: Google Gemini or a model on
-- NVIDIA's API (build.nvidia.com). Picked by an admin in Admin → AI. The
-- gemini Edge Function reads it on every request, so a switch applies at
-- once, with no app update. Each provider needs its own server secret
-- (GEMINI_API_KEY / NVIDIA_API_KEY).
alter table public.ai_settings add column if not exists provider text
  not null default 'gemini' check (provider in ('gemini', 'nvidia'));

create or replace function public.set_ai_provider(provider text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'not authorised';
  end if;
  if set_ai_provider.provider not in ('gemini', 'nvidia') then
    raise exception 'unknown provider';
  end if;
  update public.ai_settings s set
    provider = set_ai_provider.provider,
    updated_at = now()
  where s.id;
end $$;

revoke all on function public.set_ai_provider(text) from public;
grant execute on function public.set_ai_provider(text) to authenticated;
