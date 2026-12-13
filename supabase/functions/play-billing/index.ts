// Google Play subscription check: the only way a purchase turns into Premium.
//
// The app sends the signed-in user's session plus one of:
//   { action: "verify", purchaseToken, productId }  right after a purchase
//                                                   (or a restore)
//   { action: "refresh" }                           re-checks every token this
//                                                   account has, so renewals,
//                                                   cancellations and refunds
//                                                   reach the profile
// For each token the function asks Google's Play Developer API for the real
// subscription state, stores it in play_subscriptions, acknowledges new
// purchases (Google refunds unacknowledged ones after 3 days), and then
// recomputes profiles.is_premium / premium_until from what Google said.
//
// A token is accepted only if the purchase was made for this account (the
// app passes the user id as the obfuscated account id) and is not already
// attached to another account.
//
// Deploy:
//   supabase secrets set GOOGLE_PLAY_SERVICE_ACCOUNT="$(cat service-account.json)"
//   supabase secrets set PLAY_PACKAGE_NAME=com.naviwix.roadmapx      # optional
//   supabase secrets set PLAY_PRODUCT_IDS=roadmapx_premium            # optional
//   supabase functions deploy play-billing
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";

const PACKAGE = Deno.env.get("PLAY_PACKAGE_NAME") ?? "com.naviwix.roadmapx";
const PRODUCTS = (Deno.env.get("PLAY_PRODUCT_IDS") ?? "roadmapx_premium")
  .split(",").map((s) => s.trim()).filter(Boolean);
const API = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications";

// Subscription states that still give access until expiryTime. CANCELED
// means auto-renew was turned off: the paid period still runs to its end.
const ENTITLED = new Set([
  "SUBSCRIPTION_STATE_ACTIVE",
  "SUBSCRIPTION_STATE_IN_GRACE_PERIOD",
  "SUBSCRIPTION_STATE_CANCELED",
]);

function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

// ── Google auth: a service-account JWT exchanged for an access token ──

let cachedToken: { value: string; until: number } | null = null;

function b64url(data: ArrayBuffer | Uint8Array | string): string {
  const bytes = typeof data === "string"
    ? new TextEncoder().encode(data)
    : new Uint8Array(data instanceof Uint8Array ? data : new Uint8Array(data));
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function googleAccessToken(): Promise<string> {
  if (cachedToken && cachedToken.until > Date.now() + 60_000) return cachedToken.value;

  const raw = Deno.env.get("GOOGLE_PLAY_SERVICE_ACCOUNT");
  if (!raw) throw new Error("GOOGLE_PLAY_SERVICE_ACCOUNT is not set");
  const sa = JSON.parse(raw) as { client_email: string; private_key: string; token_uri?: string };
  const tokenUri = sa.token_uri ?? "https://oauth2.googleapis.com/token";

  const pem = sa.private_key.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const now = Math.floor(Date.now() / 1000);
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/androidpublisher",
    aud: tokenUri,
    iat: now,
    exp: now + 3600,
  }));
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(`${header}.${claims}`),
  );
  const jwt = `${header}.${claims}.${b64url(signature)}`;

  const res = await fetch(tokenUri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!res.ok) throw new Error(`Google token exchange failed: ${res.status}`);
  const json = await res.json() as { access_token: string; expires_in: number };
  cachedToken = { value: json.access_token, until: Date.now() + json.expires_in * 1000 };
  return json.access_token;
}

// ── Play Developer API ──

type LineItem = {
  productId?: string;
  expiryTime?: string;
  autoRenewingPlan?: { autoRenewEnabled?: boolean };
  offerDetails?: { basePlanId?: string };
};

type SubscriptionV2 = {
  subscriptionState?: string;
  acknowledgementState?: string;
  lineItems?: LineItem[];
  externalAccountIdentifiers?: { obfuscatedExternalAccountId?: string };
  testPurchase?: Record<string, never>;
};

async function fetchSubscription(token: string, purchaseToken: string): Promise<SubscriptionV2 | null> {
  const res = await fetch(
    `${API}/${PACKAGE}/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`,
    { headers: { Authorization: `Bearer ${token}` } },
  );
  // 404 / 410: not a token Google knows for this app.
  if (res.status === 404 || res.status === 410 || res.status === 400) return null;
  if (!res.ok) throw new Error(`Play API ${res.status}: ${await res.text()}`);
  return await res.json() as SubscriptionV2;
}

async function acknowledge(token: string, productId: string, purchaseToken: string) {
  const res = await fetch(
    `${API}/${PACKAGE}/purchases/subscriptions/${encodeURIComponent(productId)}` +
      `/tokens/${encodeURIComponent(purchaseToken)}:acknowledge`,
    { method: "POST", headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" }, body: "{}" },
  );
  // Already acknowledged (by the app's own completePurchase) is fine.
  if (!res.ok && res.status !== 400) {
    console.warn("acknowledge failed", res.status, await res.text());
  }
}

/** The line item for one of our products, with the latest expiry. */
function ourLine(sub: SubscriptionV2): LineItem | null {
  const lines = (sub.lineItems ?? []).filter((l) => l.productId && PRODUCTS.includes(l.productId));
  if (lines.length === 0) return null;
  return lines.reduce((a, b) =>
    Date.parse(b.expiryTime ?? "0") > Date.parse(a.expiryTime ?? "0") ? b : a
  );
}

// ── Profile ──

/**
 * Recomputes the profile from every stored Play subscription.
 *
 * Paid time from Play only ever extends premium_until. When Play says nothing
 * is paid any more, access is cut only if premium_until is still the expiry
 * Play gave us: a longer grant made by hand from the admin panel is left alone.
 */
async function applyToProfile(admin: SupabaseClient, userId: string, previousPlayExpiry: number) {
  const { data: subs } = await admin
    .from("play_subscriptions")
    .select("state, expires_at")
    .eq("user_id", userId);

  const now = Date.now();
  let paidUntil = 0;
  for (const s of subs ?? []) {
    const exp = Date.parse(s.expires_at ?? "0");
    if (ENTITLED.has(s.state) && exp > now) paidUntil = Math.max(paidUntil, exp);
  }

  const { data: profile } = await admin
    .from("profiles")
    .select("is_premium, premium_until")
    .eq("id", userId)
    .maybeSingle();
  if (!profile) return;

  const currentUntil = profile.premium_until ? Date.parse(profile.premium_until) : null;
  const lifetime = profile.is_premium && currentUntil === null;
  if (lifetime) return;

  if (paidUntil > 0) {
    if (!profile.is_premium || currentUntil === null || paidUntil > currentUntil) {
      await admin.from("profiles").update({
        is_premium: true,
        premium_until: new Date(paidUntil).toISOString(),
      }).eq("id", userId);
    }
    return;
  }

  // Nothing paid. Withdraw only what Play itself granted.
  if (profile.is_premium && currentUntil !== null && currentUntil > now &&
      previousPlayExpiry > 0 && currentUntil <= previousPlayExpiry + 1000) {
    await admin.from("profiles").update({
      premium_until: new Date(now).toISOString(),
    }).eq("id", userId);
  }
}

/** Checks one token with Google and stores the result. Returns an error code or null. */
async function checkToken(
  admin: SupabaseClient,
  googleToken: string,
  userId: string,
  purchaseToken: string,
): Promise<{ error?: string; previousExpiry: number }> {
  const { data: existing } = await admin
    .from("play_subscriptions")
    .select("user_id, expires_at")
    .eq("purchase_token", purchaseToken)
    .maybeSingle();
  const previousExpiry = Date.parse(existing?.expires_at ?? "0") || 0;
  if (existing && existing.user_id !== userId) {
    return { error: "other_account", previousExpiry };
  }

  const sub = await fetchSubscription(googleToken, purchaseToken);
  if (!sub) return { error: "unknown_token", previousExpiry };

  const owner = sub.externalAccountIdentifiers?.obfuscatedExternalAccountId;
  if (owner && owner !== userId) return { error: "other_account", previousExpiry };

  const line = ourLine(sub);
  if (!line) return { error: "unknown_product", previousExpiry };

  await admin.from("play_subscriptions").upsert({
    purchase_token: purchaseToken,
    user_id: userId,
    product_id: line.productId,
    base_plan_id: line.offerDetails?.basePlanId ?? null,
    state: sub.subscriptionState ?? "SUBSCRIPTION_STATE_UNSPECIFIED",
    expires_at: line.expiryTime ?? null,
    auto_renewing: line.autoRenewingPlan?.autoRenewEnabled ?? null,
    updated_at: new Date().toISOString(),
  });

  if (sub.acknowledgementState === "ACKNOWLEDGEMENT_STATE_PENDING" &&
      ENTITLED.has(sub.subscriptionState ?? "")) {
    await acknowledge(googleToken, line.productId!, purchaseToken);
  }
  return { previousExpiry };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return reply(405, { error: "method" });

  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return reply(401, { error: "signed_out" });

  let body: { action?: string; purchaseToken?: string; productId?: string };
  try {
    body = await req.json();
  } catch {
    return reply(400, { error: "bad_request" });
  }

  const caller = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: auth } } },
  );
  const { data: userData, error: userError } = await caller.auth.getUser();
  if (userError || !userData?.user) return reply(401, { error: "signed_out" });
  const userId = userData.user.id;

  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );

  let googleToken: string;
  try {
    googleToken = await googleAccessToken();
  } catch (e) {
    console.error(e);
    return reply(503, { error: "billing_unconfigured" });
  }

  try {
    if (body.action === "verify") {
      const purchaseToken = (body.purchaseToken ?? "").trim();
      if (!purchaseToken || purchaseToken.length > 4096) {
        return reply(400, { error: "bad_request" });
      }
      if (body.productId && !PRODUCTS.includes(body.productId)) {
        return reply(400, { error: "unknown_product" });
      }
      const result = await checkToken(admin, googleToken, userId, purchaseToken);
      if (result.error) {
        return reply(result.error === "other_account" ? 409 : 400, { error: result.error });
      }
      await applyToProfile(admin, userId, result.previousExpiry);
    } else if (body.action === "refresh") {
      const { data: subs } = await admin
        .from("play_subscriptions")
        .select("purchase_token, expires_at")
        .eq("user_id", userId);
      let previous = 0;
      for (const s of subs ?? []) {
        const r = await checkToken(admin, googleToken, userId, s.purchase_token);
        previous = Math.max(previous, r.previousExpiry);
      }
      if ((subs ?? []).length > 0) await applyToProfile(admin, userId, previous);
    } else {
      return reply(400, { error: "bad_request" });
    }
  } catch (e) {
    console.error(e);
    return reply(502, { error: "google_unreachable" });
  }

  const { data: profile } = await admin
    .from("profiles")
    .select("is_premium, premium_until")
    .eq("id", userId)
    .maybeSingle();
  const until = profile?.premium_until ? Date.parse(profile.premium_until) : null;
  const premium = !!profile?.is_premium && (until === null || until > Date.now());
  return reply(200, { premium, premium_until: profile?.premium_until ?? null });
});
