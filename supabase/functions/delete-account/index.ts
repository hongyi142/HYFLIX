// Deletes whoever is asking, and with them their library, settings and TorBox key.
import { createClient } from "@supabase/supabase-js";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(null, { status: 405 });
  const token = req.headers.get("authorization")?.replace(/^Bearer /i, "") ?? "";
  const { data: { user } } = await db.auth.getUser(token);
  if (!user) return Response.json({ error: "sign in first" }, { status: 401 });
  // The app signs in again with the password first. Without that, a stolen session can't delete the account.
  const byPassword = user.app_metadata.providers?.includes("email");
  if (byPassword && Date.now() - Date.parse(user.last_sign_in_at ?? "") > 10 * 60_000) return Response.json({ error: "sign in again" }, { status: 403 });
  const { error } = await db.auth.admin.deleteUser(user.id);
  if (error) {
    console.error(error.message);
    return Response.json({ error: "try again" }, { status: 500 });
  }
  return Response.json({ ok: true });
});
