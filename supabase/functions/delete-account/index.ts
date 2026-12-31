// Deletes whoever is asking, and with them their library, settings and TorBox key.
import { createClient } from "@supabase/supabase-js";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
// Browsers ask first whether the website may call this.
const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => Response.json(body, { status, headers: cors });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return new Response(null, { status: 405, headers: cors });
  const token = req.headers.get("authorization")?.replace(/^Bearer /i, "") ?? "";
  const { data: { user } } = await db.auth.getUser(token);
  if (!user) return json({ error: "sign in first" }, 401);
  // The app signs in again with the password first. Without that, a stolen session can't delete the account.
  const byPassword = user.app_metadata.providers?.includes("email");
  if (byPassword && Date.now() - Date.parse(user.last_sign_in_at ?? "") > 10 * 60_000) return json({ error: "sign in again" }, 403);
  const { error } = await db.auth.admin.deleteUser(user.id);
  if (error) {
    console.error(error.message);
    return json({ error: "try again" }, 500);
  }
  return json({ ok: true });
});
