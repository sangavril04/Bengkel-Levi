import { createClient } from "jsr:@supabase/supabase-js@2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
  auth: { persistSession: false },
});

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

async function sendOne(row: any) {
  const provider = Deno.env.get("EMAIL_PROVIDER") || "resend";
  const to = row.recipient;
  const subject = String(row.payload?.subject || "Notifikasi Bengkel Levi");
  const text = String(row.payload?.text || row.payload?.html || "");
  const html = row.payload?.html || text;

  if (provider === "resend") {
    const apiKey = Deno.env.get("RESEND_API_KEY");
    if (!apiKey) throw new Error("RESEND_API_KEY belum dikonfigurasi");
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: Deno.env.get("EMAIL_FROM") || "Bengkel Levi <notifications@example.com>",
        to: [to],
        subject,
        text,
        html,
      }),
    });
    if (!res.ok) throw new Error(`Resend ${res.status}: ${await res.text()}`);
    return;
  }

  if (provider === "brevo") {
    const apiKey = Deno.env.get("BREVO_API_KEY");
    if (!apiKey) throw new Error("BREVO_API_KEY belum dikonfigurasi");
    const res = await fetch("https://api.brevo.com/v3/smtp/email", {
      method: "POST",
      headers: {
        "api-key": apiKey,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        sender: { email: Deno.env.get("EMAIL_FROM") || "notifications@example.com", name: "Bengkel Levi" },
        to: [{ email: to }],
        subject,
        textContent: text,
        htmlContent: html,
      }),
    });
    if (!res.ok) throw new Error(`Brevo ${res.status}: ${await res.text()}`);
    return;
  }

  throw new Error(`EMAIL_PROVIDER tidak dikenal: ${provider}`);
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const { data: rows, error } = await admin
    .from("notification_outbox")
    .select("id,recipient,payload,status,attempts,last_error")
    .eq("status", "pending")
    .lt("attempts", 3)
    .order("created_at")
    .limit(10);

  if (error) return json({ error: "Gagal membaca outbox" }, 500);

  const results: Array<{ id: number; status: string; error?: string }> = [];
  for (const row of rows || []) {
    try {
      await sendOne(row);
      await admin
        .from("notification_outbox")
        .update({ status: "sent", last_error: null, updated_at: new Date().toISOString() })
        .eq("id", row.id);
      results.push({ id: row.id, status: "sent" });
    } catch (e) {
      const message = String(e?.message || e);
      await admin
        .from("notification_outbox")
        .update({
          status: "failed",
          attempts: (row.attempts || 0) + 1,
          last_error: message,
          updated_at: new Date().toISOString(),
        })
        .eq("id", row.id);
      results.push({ id: row.id, status: "failed", error: message });
    }
  }

  // Berhenti sebelum 3 percobaan; dispatcher/cron akan memanggil ulang.
  return json({ results });
});