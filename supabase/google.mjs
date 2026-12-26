// Turns on Google sign-in for the hosted project. Changes nothing else.
// Needs GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET in .env.local, from Google Cloud: a "Web application"
// OAuth client whose redirect URI is https://gpyibgnovezzrquymbim.supabase.co/auth/v1/callback
// Run: node --env-file=.env.local supabase/google.mjs
const url = "https://api.supabase.com/v1/projects/gpyibgnovezzrquymbim/config/auth";
const headers = { Authorization: `Bearer ${process.env.SUPABASE_ACCESS_TOKEN}`, "Content-Type": "application/json" };
const { GOOGLE_CLIENT_ID: id, GOOGLE_CLIENT_SECRET: secret } = process.env;
if (!id?.endsWith(".apps.googleusercontent.com") || !secret) throw new Error("Fill in GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET in .env.local first.");

const was = await (await fetch(url, { headers })).json();
// Where the browser may hand the sign-in back: computers listen on themselves, phones open the app, the web version is its own page.
const back = ["http://127.0.0.1:*/**", "hyflix://login", "https://hyflix.netlify.app/"];
const allow = [...new Set([...(was.uri_allow_list ?? "").split(",").filter(Boolean), ...back])].join(",");
const r = await fetch(url, { method: "PATCH", headers, body: JSON.stringify({ external_google_enabled: true, external_google_client_id: id, external_google_secret: secret, uri_allow_list: allow }) });
if (!r.ok) {
  console.error(`Supabase said no (${r.status}): ${await r.text()}`);
  process.exitCode = 1;
} else {
  const now = await r.json();
  console.log(now.external_google_enabled ? "Google sign-in is on." : "Google sign-in is still off.");
}
