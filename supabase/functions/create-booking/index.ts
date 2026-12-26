import { createClient } from "jsr:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const TURNSTILE_SECRET = Deno.env.get("TURNSTILE_SECRET")!;
const RATE_LIMIT_HMAC_SECRET = Deno.env.get("RATE_LIMIT_HMAC_SECRET")!;

const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
  auth: { persistSession: false },
});

// Produksi, alias branch, dan preview deployment. Dipakai oleh OPTIONS dan respons biasa.
const isAllowedOrigin = (origin: string) =>
  origin === "https://bengkellevi.vercel.app" ||
  origin === "https://bengkellevi-git-feat-migration-v0-5-draft.vercel.app" ||
  /^https:\/\/bengkellevi-[a-z0-9]+-sangavril\.vercel\.app$/.test(origin);

const json = (body: unknown, status = 200, req?: Request) => {
  const origin = req?.headers.get("origin") ?? "";
  const allowed = isAllowedOrigin(origin);
  const cors: Record<string, string> = {
    "Content-Type": "application/json",
    "Access-Control-Allow-Origin": allowed ? origin : "",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type, x-supabase-api-version",
    "Vary": "Origin",
  };
  return new Response(JSON.stringify(body), { status, headers: cors });
};

async function hmacSha256Hex(secret: string, value: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(value));
  return [...new Uint8Array(signature)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function checkRateLimit(ipHash: string) {
  // 3 attempts per 10 minutes per IP, 10 per 24 hours per IP.
  for (const windowSeconds of [600, 86400]) {
    const windowStart = new Date(Math.floor(Date.now() / (windowSeconds * 1000)) * windowSeconds * 1000);
    const { data, error } = await admin.rpc("increment_booking_rate_limit", {
      p_ip_hash: ipHash,
      p_window_seconds: windowSeconds,
      p_window_start: windowStart.toISOString(),
    });
    if (error) throw error;
    if (data === false) return false;
  }
  return true;
}

Deno.serve(async (req: Request) => {
  try {
  if (req.method === "OPTIONS") {
    const origin = req.headers.get("origin") ?? "";
    const allowed = isAllowedOrigin(origin);
    return new Response(null, {
      status: allowed ? 204 : 403,
      headers: {
        "Access-Control-Allow-Origin": allowed ? origin : "",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type, x-supabase-api-version",
        "Vary": "Origin",
      },
    });
  }

  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405, req);
  if (!TURNSTILE_SECRET) return json({ error: "Turnstile belum dikonfigurasi" }, 503, req);

  let body: any;
  try {
    body = await req.json();
  } catch {
    return json({ error: "JSON tidak valid" }, 400, req);
  }

  const token = body.turnstile_token || body.p?.turnstile_token;
  if (!token) return json({ error: "Token Turnstile diperlukan" }, 400, req);

  // Jangan pakai x-forwarded-for: nilai pertamanya bisa dikirim klien.
  const ip = req.headers.get("cf-connecting-ip")?.trim() || "unknown";
  const ipHash = await hmacSha256Hex(RATE_LIMIT_HMAC_SECRET, ip);

  const verify = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
    method: "POST",
    body: new URLSearchParams({ secret: TURNSTILE_SECRET, response: token }),
  });
  const verification = await verify.json().catch(() => ({ success: false }));
  if (!verification.success) return json({ error: "Verifikasi Turnstile gagal" }, 400, req);

  try {
    if (!(await checkRateLimit(ipHash))) {
      return json({ error: "Terlalu banyak permintaan. Coba lagi nanti." }, 429, req);
    }
  } catch (e) {
    return json({ error: "Rate limit belum siap. Coba lagi." }, 503, req);
  }

  const { data, error } = await admin.rpc("create_booking_v2", {
    p: body.p ?? body,
  });
  if (error) {
    const message = String(error.message || "");
    if (message.indexOf("Kuota harian") !== -1) {
      return json({ error: "Kuota permintaan hari ini sudah penuh." }, 429, req);
    }
    if (message.indexOf("Batas 5 permintaan") !== -1) {
      return json({ error: "Anda sudah mengirim 5 permintaan hari ini." }, 429, req);
    }
    return json({ error: "Permintaan gagal diproses." }, 400, req);
  }

  return json(data, 200, req);
  } catch (e) {
    return json({ error: "Kesalahan server. Coba lagi atau hubungi WhatsApp." }, 500, req);
  }
});