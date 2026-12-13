// Gemini proxy: the only way the app reaches AI.
//
// Users never hold a Gemini key. The app sends { request } with the user's
// Supabase session token; this function
//   1. checks the session,
//   2. asks use_ai_request() whether this call may go out (AI switched on,
//      account not blocked, and under its caps: Premium's per-minute, daily
//      and monthly caps, or the free monthly allowance of AI-built plans,
//      all set by the admin) — that call also counts it,
//   3. rebuilds the request from an allow-list (text only, no tools, output
//      capped) so the proxy can't be used as a general-purpose Gemini API,
//   4. forwards it with the project's key and records the tokens used.
//      A request that never gets a good answer is handed back.
// Errors keep Google's shape so the app handles them the same way.
//
// The model behind it is picked by an admin (Admin → AI → Provider, stored
// in ai_settings.provider): Google Gemini, or a model on NVIDIA's API. The
// app always speaks Gemini's format; for NVIDIA the request and the answer
// are translated here, so switching needs no app update.
//
// Deploy:
//   supabase secrets set GEMINI_API_KEY=your-key
//   supabase secrets set AI_MODEL=gemini-3.8-flash      # optional
//   supabase secrets set NVIDIA_API_KEY=nvapi-...       # for the NVIDIA provider
//   supabase secrets set NVIDIA_MODEL=moonshotai/kimi-k3.1-pro   # optional
//   supabase functions deploy gemini
import { createClient } from "jsr:@supabase/supabase-js@2";

const MODEL = Deno.env.get("AI_MODEL") ?? "gemini-3.8-flash";
const NVIDIA_MODEL = Deno.env.get("NVIDIA_MODEL") ?? "moonshotai/kimi-k3.1-pro";
// Sent as reasoning_effort; set the secret to "" for a model without it.
const NVIDIA_REASONING = Deno.env.get("NVIDIA_REASONING_EFFORT") ?? "low";
// Reasoning models can take a while; stay inside the function's time limit.
const NVIDIA_TIMEOUT_MS = Number(Deno.env.get("NVIDIA_TIMEOUT_MS") ?? "120000");
// Largest request body accepted, in characters. The app's biggest prompts
// (a pasted plan plus goal context) stay well under this.
const MAX_BODY_CHARS = Number(Deno.env.get("AI_MAX_BODY_CHARS") ?? "60000");

const REFUSALS: Record<string, [number, string, string]> = {
  disabled: [503, "UNAVAILABLE", "AI is switched off for now. Please try again later."],
  blocked: [403, "PERMISSION_DENIED", "AI has been turned off for this account."],
  not_premium: [403, "PERMISSION_DENIED", "AI is part of RoadmapX Premium."],
  free_monthly: [429, "RESOURCE_EXHAUSTED",
    "This month's free AI plans are used. They renew on the 1st. You can still paste a plan or start from a template."],
  per_minute: [429, "RESOURCE_EXHAUSTED", "Slow down a little — try again in a minute."],
  daily: [429, "RESOURCE_EXHAUSTED", "You've used today's AI requests. They reset at midnight UTC."],
  monthly: [429, "RESOURCE_EXHAUSTED", "You've used this month's AI requests. They reset on the 1st."],
};

function geminiError(code: number, status: string, message: string, details: unknown[] = []) {
  return new Response(
    JSON.stringify({ error: { code, status, message, details } }),
    { status: code, headers: { "Content-Type": "application/json" } },
  );
}

/** Keeps only what the app sends: text contents and a few generation knobs. */
function sanitise(raw: unknown, maxOutputTokens: number): Record<string, unknown> | null {
  if (typeof raw !== "object" || raw === null) return null;
  const r = raw as Record<string, unknown>;
  if (!Array.isArray(r.contents) || r.contents.length === 0 || r.contents.length > 40) return null;

  const contents = [];
  for (const c of r.contents) {
    if (typeof c !== "object" || c === null) return null;
    const role = (c as Record<string, unknown>).role === "model" ? "model" : "user";
    const parts = (c as Record<string, unknown>).parts;
    if (!Array.isArray(parts)) return null;
    const textParts = parts
      .filter((p) => typeof p === "object" && p !== null && typeof (p as Record<string, unknown>).text === "string")
      .map((p) => ({ text: (p as Record<string, string>).text }));
    if (textParts.length === 0) return null;
    contents.push({ role, parts: textParts });
  }

  const g = (typeof r.generationConfig === "object" && r.generationConfig !== null)
    ? r.generationConfig as Record<string, unknown>
    : {};
  const num = (v: unknown, lo: number, hi: number, d: number) =>
    typeof v === "number" && Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : d;

  return {
    contents,
    generationConfig: {
      temperature: num(g.temperature, 0, 1.5, 0.7),
      topP: num(g.topP, 0, 1, 0.95),
      maxOutputTokens: num(g.maxOutputTokens, 64, maxOutputTokens, maxOutputTokens),
      candidateCount: 1,
      ...(g.responseMimeType === "application/json" ? { responseMimeType: "application/json" } : {}),
    },
  };
}

type Upstream = { status: number; body: string; tokens?: number; providerFault?: boolean };

async function callGemini(request: Record<string, unknown>): Promise<Upstream | null> {
  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) return null;
  const res = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-goog-api-key": key },
      body: JSON.stringify(request),
    },
  );
  const body = await res.text();
  let tokens: number | undefined;
  if (res.ok) {
    try {
      const t = JSON.parse(body)?.usageMetadata?.totalTokenCount;
      if (typeof t === "number") tokens = t;
    } catch { /* accounting only */ }
  }
  return {
    status: res.status,
    body,
    tokens,
    // Google's own quota or key problems are ours to fix, not the user's.
    providerFault: [400, 403, 404, 429].includes(res.status),
  };
}

/** Drops a model's visible reasoning and any ```json fence around the answer. */
function cleanAnswer(text: string, wantJson: boolean): string {
  let t = text.replace(/<think>[\s\S]*?<\/think>/g, "").trim();
  if (wantJson) {
    const fenced = t.match(/```(?:json)?\s*([\s\S]*?)```/);
    if (fenced) t = fenced[1].trim();
  }
  return t;
}

/** The same request on NVIDIA's OpenAI-style API, answered in Gemini's shape. */
async function callNvidia(request: Record<string, unknown>): Promise<Upstream | null> {
  const key = Deno.env.get("NVIDIA_API_KEY");
  if (!key) return null;
  const g = request.generationConfig as Record<string, unknown>;
  const wantJson = g.responseMimeType === "application/json";
  const contents = request.contents as { role: string; parts: { text: string }[] }[];
  const messages = contents.map((c) => ({
    role: c.role === "model" ? "assistant" : "user",
    content: c.parts.map((p) => p.text).join("\n"),
  }));
  if (wantJson) {
    messages.unshift({
      role: "system",
      content: "Reply with valid JSON only: no markdown, no code fences, no text before or after it.",
    });
  }
  const payload: Record<string, unknown> = {
    model: NVIDIA_MODEL,
    messages,
    max_tokens: g.maxOutputTokens,
    temperature: g.temperature,
    top_p: g.topP,
    stream: false,
  };
  if (NVIDIA_REASONING) payload.reasoning_effort = NVIDIA_REASONING;

  const res = await fetch("https://integrate.api.nvidia.com/v1/chat/completions", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "Accept": "application/json",
      "Authorization": `Bearer ${key}`,
    },
    body: JSON.stringify(payload),
    signal: AbortSignal.timeout(NVIDIA_TIMEOUT_MS),
  });
  const raw = await res.text();
  if (!res.ok) {
    console.error("nvidia upstream", res.status, raw.slice(0, 500));
    return { status: res.status, body: raw, providerFault: true };
  }
  let data: Record<string, unknown>;
  try {
    data = JSON.parse(raw);
  } catch {
    return { status: 502, body: raw, providerFault: true };
  }
  const choice = (data.choices as Record<string, unknown>[] | undefined)?.[0];
  const message = choice?.message as Record<string, unknown> | undefined;
  const content = typeof message?.content === "string" ? message.content : "";
  const text = cleanAnswer(content, wantJson);
  if (!text) return { status: 502, body: raw, providerFault: true };
  const usage = data.usage as Record<string, unknown> | undefined;
  const tokens = typeof usage?.total_tokens === "number" ? usage.total_tokens as number : undefined;
  return {
    status: 200,
    tokens,
    body: JSON.stringify({
      candidates: [{
        content: { role: "model", parts: [{ text }] },
        finishReason: choice?.finish_reason === "length" ? "MAX_TOKENS" : "STOP",
        index: 0,
      }],
      usageMetadata: {
        promptTokenCount: usage?.prompt_tokens,
        candidatesTokenCount: usage?.completion_tokens,
        totalTokenCount: tokens,
      },
      modelVersion: NVIDIA_MODEL,
    }),
  };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return geminiError(405, "INVALID_ARGUMENT", "Use POST.");

  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) {
    return geminiError(401, "UNAUTHENTICATED", "Sign in to use AI.");
  }

  // Read and size-check the body before spending a request from the quota.
  const text = await req.text();
  if (text.length > MAX_BODY_CHARS) {
    return geminiError(413, "INVALID_ARGUMENT", "That's too much text for the AI. Shorten it and try again.");
  }
  let body: { request?: unknown };
  try {
    body = JSON.parse(text);
  } catch {
    return geminiError(400, "INVALID_ARGUMENT", "Body must be JSON.");
  }

  // A client acting as the caller: RLS and auth.uid() apply.
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: auth } } },
  );

  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError || !userData?.user) {
    return geminiError(401, "UNAUTHENTICATED", "Session expired. Sign in again.");
  }

  const { data: gate, error: gateError } = await supabase.rpc("use_ai_request");
  if (gateError || typeof gate !== "object" || gate === null) {
    return geminiError(500, "INTERNAL", "Could not check AI usage.");
  }
  if (gate.ok !== true) {
    const [code, status, message] = REFUSALS[gate.reason as string] ??
      [403, "PERMISSION_DENIED", "AI isn't available right now."];
    return geminiError(code, status, message, [
      { "@type": "type.googleapis.com/google.rpc.QuotaFailure", quotaId: `RoadmapX:${gate.reason}` },
    ]);
  }

  // From here on the request is counted; anything that stops it getting a
  // good answer gives it back, so a server problem never costs the user.
  const userId = userData.user.id;
  const refund = async () => {
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!serviceKey) return;
    try {
      const admin = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey);
      await admin.rpc("refund_ai_request", { target: userId });
    } catch (_) { /* a missed refund must not hide the real error */ }
  };

  const request = sanitise(body.request, Number(gate.max_output_tokens ?? 8192));
  if (!request) {
    await refund();
    return geminiError(400, "INVALID_ARGUMENT", "Unsupported request.");
  }

  // The admin's choice; Gemini if the setting can't be read.
  const { data: settings } = await supabase.from("ai_settings").select("provider").maybeSingle();
  const provider = settings?.provider === "nvidia" ? "nvidia" : "gemini";

  let upstream: Upstream | null;
  try {
    upstream = provider === "nvidia" ? await callNvidia(request) : await callGemini(request);
  } catch (_) {
    await refund();
    return geminiError(503, "UNAVAILABLE", "Could not reach the AI. Try again.");
  }
  if (!upstream) {
    await refund();
    return geminiError(503, "UNAVAILABLE", "AI is not configured on the server yet.");
  }
  const ok = upstream.status >= 200 && upstream.status < 300;
  if (!ok) await refund();

  if (ok) {
    if (typeof upstream.tokens === "number") {
      try {
        await supabase.rpc("record_ai_tokens", { n: upstream.tokens });
      } catch {
        // Usage accounting must never fail the user's request.
      }
    }
  } else if (upstream.providerFault) {
    if (provider === "gemini") console.error("gemini upstream", upstream.status, upstream.body.slice(0, 500));
    return geminiError(503, "UNAVAILABLE", "AI is busy right now. Please try again in a few minutes.");
  }

  const reply = upstream.body;
  return new Response(reply, {
    status: upstream.status,
    headers: { "Content-Type": "application/json" },
  });
});
