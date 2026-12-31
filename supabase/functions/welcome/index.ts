// Emails a new person once, to say their account is ready. The app calls this after
// signing in. It only ever writes to the signed-in person's own confirmed address.
import { createClient } from "@supabase/supabase-js";
import nodemailer from "nodemailer";
import { welcome } from "./mail.js";

const env = (k: string) => Deno.env.get(k)!;
const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });
// Port 465 was checked from a server function: it reaches Brevo.
const mail = nodemailer.createTransport({ host: "smtp-relay.brevo.com", port: 465, secure: true, connectionTimeout: 10000, auth: { user: env("BREVO_LOGIN"), pass: env("BREVO_SMTP_KEY") } });

// Browsers ask first whether the website may call this.
const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};
const say = (status: number, sent: boolean) => Response.json({ sent }, { status, headers: cors });

Deno.serve(async (r) => {
  if (r.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  const { data: { user } } = await admin.auth.getUser(r.headers.get("Authorization")?.replace("Bearer ", "") ?? "");
  if (!user?.email || !user.email_confirmed_at) return say(401, false);
  if (user.app_metadata.welcomed) return say(200, false);

  // Noted first, so two calls at once are unlikely to send two.
  const note = async (welcomed: boolean) => {
    const { error } = await admin.auth.admin.updateUserById(user.id, { app_metadata: { welcomed } });
    if (error) throw error;
  };
  await note(true);
  try {
    const { subject, html } = welcome(String(user.user_metadata.name ?? user.user_metadata.full_name ?? ""), !!user.user_metadata.lang);
    await mail.sendMail({ from: { name: "HYFLIX", address: env("EMAIL_FROM") }, to: user.email, subject, html });
    return say(200, true);
  } catch (e) {
    console.error("Welcome email not sent:", (e as Error).message);
    await note(false);
    return say(502, false);
  }
});
