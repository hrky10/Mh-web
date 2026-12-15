// MH – e-mailové upozornenie na nový dopyt z webu.
// Volá ho databáza (trigger) s { id } nového dopytu. Funkcia si dopyt sama
// načíta (service role), takže sa nedá zneužiť na posielanie ľubovoľných e-mailov.
// Nasadené v Supabase ako „notify-inquiry“ (verify_jwt = false).
// Potrebný secret: RESEND_API_KEY (Supabase → Edge Functions → Secrets).
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { "Content-Type": "application/json" } });
const esc = (v: unknown) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method" }, 405);
  let id = "";
  try { id = String((await req.json()).id || ""); } catch { return json({ error: "body" }, 400); }
  if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ error: "id" }, 400);

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: q, error } = await sb.from("inquiries").select("*").eq("id", id).maybeSingle();
  if (error || !q) return json({ error: "not found" }, 404);
  if (q.notified_at) return json({ ok: true, skipped: "already notified" });
  if (Date.now() - new Date(q.created_at).getTime() > 60 * 60 * 1000) return json({ ok: true, skipped: "too old" });

  const key = Deno.env.get("RESEND_API_KEY");
  // voliteľné: bez kľúča Resend sa nič nedeje (e-mail posiela web cez FormSubmit)
  if (!key) return json({ ok: true, skipped: "no RESEND_API_KEY" });

  // príjemca: e-mail z administrácie (Texty a kontakt → E-mail), inak prvý administrátor
  const { data: t } = await sb.from("texts").select("de").eq("key", "data.email").maybeSingle();
  let to = String(t?.de || "").trim();
  if (!to.includes("@")) { const { data: a } = await sb.from("admins").select("email").order("created_at").limit(1).maybeSingle(); to = a?.email || ""; }
  if (!to) return json({ error: "no recipient" }, 500);

  const when = new Date(q.created_at).toLocaleString("sk-SK", { timeZone: "Europe/Bratislava" });
  const subject = `Nový dopyt z webu: ${q.name}${q.firma ? " – " + q.firma : ""}${q.art ? " (" + q.art + ")" : ""}`;
  const row = (k: string, v: string) => v ? `<tr><td style="padding:6px 14px 6px 0;color:#8A8A8A;font-size:13px;white-space:nowrap;vertical-align:top">${k}</td><td style="padding:6px 0;font-size:15px;color:#1F1F1F">${v}</td></tr>` : "";
  const html = `<div style="font-family:Arial,sans-serif;max-width:560px;margin:0 auto;border:1px solid #E3E5E7;border-radius:14px;overflow:hidden">
    <div style="background:#1F1F1F;color:#fff;padding:18px 22px;font-size:18px;font-weight:bold">Nový dopyt z webu <span style="color:#29ABE2">MH</span></div>
    <div style="padding:20px 22px">
      <table style="border-collapse:collapse;width:100%">
        ${row("Meno", esc(q.name))}${row("Firma", esc(q.firma))}${row("E-mail", `<a href="mailto:${esc(q.email)}" style="color:#17739F">${esc(q.email)}</a>`)}${row("Stroj", esc(q.art))}${row("Jazyk", esc(String(q.lang || "").toUpperCase()))}${row("Čas", esc(when))}
      </table>
      <div style="margin-top:14px;padding:14px;background:#F6F6F5;border-radius:10px;white-space:pre-wrap;font-size:15px;line-height:1.5;color:#1F1F1F">${esc(q.msg)}</div>
      <p style="margin:18px 0 0;font-size:13px;color:#8A8A8A">Stačí odpovedať na tento e-mail – odpoveď pôjde priamo zákazníkovi.</p>
    </div>
    <div style="display:flex;height:4px"><div style="flex:6;background:#343434"></div><div style="flex:1;background:#29ABE2"></div></div>
  </div>`;
  const text = `Nový dopyt z webu MH\n\nMeno: ${q.name}\nFirma: ${q.firma}\nE-mail: ${q.email}\nStroj: ${q.art}\nČas: ${when}\n\n${q.msg}`;

  const r = await fetch("https://api.resend.com/emails", {
    method: "POST",
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: Deno.env.get("MAIL_FROM") || "MH Web <onboarding@resend.dev>", to: [to], reply_to: q.email, subject, html, text }),
  });
  const body = await r.text();
  if (!r.ok) { await sb.from("inquiries").update({ notify_error: `Resend ${r.status}: ${body.slice(0, 300)}` }).eq("id", id); return json({ error: "send failed", status: r.status }, 502); }
  await sb.from("inquiries").update({ notified_at: new Date().toISOString(), notify_error: null }).eq("id", id);
  return json({ ok: true });
});
