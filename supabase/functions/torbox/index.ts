// Turns a TorBox key into playable links for the browser.
// Browsers can't call TorBox directly (its CORS refuses other sites), so this asks on the signed-in
// person's behalf, using the key already saved in their account. The key never reaches the browser.
//   POST {op:"check", key?}             -> {ok:true}
//   POST {op:"add", src:"magnet:?..."}  -> {id}
//   POST {op:"list", id}                -> {ready, files:[{id,name,size}]}
//   POST {op:"link", id, fileId, audio?} -> {url, hls, audios?:[{lang,title,main}]}  audio is a place in audios, 0 without it
//   POST {op:"cached", hashes:[...]}    -> {cached:[hash,...]}
import { createClient } from "@supabase/supabase-js";
import { audiosOf, cachedOf, directOf, hlsOf, isHash, isMagnet, itemOf, magnetHash, presignedOf, statusOf, torrentId, whyNot } from "./shape.ts";

const TB = "https://api.torbox.app/v1/api";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const cors = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "authorization, x-client-info, apikey, content-type",
  "access-control-allow-methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) => Response.json(body, { status, headers: cors });

type Answer = { status: number; body: unknown };

/** One call to TorBox with the person's key. Never logs the key or puts it in an error. */
async function box(key: string, path: string, opts: { method?: string; query?: Record<string, string>; body?: BodyInit; type?: string; wait?: number } = {}): Promise<Answer> {
  try {
    const q = opts.query ? `?${new URLSearchParams(opts.query)}` : "";
    const r = await fetch(`${TB}/${path}${q}`, {
      method: opts.method ?? "GET",
      headers: { authorization: `Bearer ${key}`, accept: "application/json", ...(opts.type ? { "content-type": opts.type } : {}) },
      body: opts.body,
      signal: AbortSignal.timeout(opts.wait ?? 30000),
    });
    const text = await r.text();
    let body: unknown = null;
    try {
      body = JSON.parse(text);
    } catch {
      // Some refusals are plain text.
    }
    return { status: r.status, body };
  } catch {
    return { status: 0, body: null };
  }
}

async function keyFor(userId: string): Promise<string> {
  const { data, error } = await db.from("torbox_keys").select("key").eq("user_id", userId).maybeSingle();
  if (error) console.error("torbox key read", error.message);
  return typeof data?.key === "string" ? data.key.trim() : "";
}

const refuse = (err: ReturnType<typeof whyNot>) => json({ error: err }, statusOf(err));

/** A link the browser can play: TorBox's HLS stream when the key has it, otherwise the file itself. */
async function playable(key: string, id: number, fileId: number, audio: number): Promise<{ url: string; hls: boolean; audios?: ReturnType<typeof audiosOf> } | { error: ReturnType<typeof whyNot> }> {
  // Web streaming turns any video into HLS. It is a Pro feature, so any miss falls back to the file link.
  const s = await box(key, "stream/createstream", { wait: 12000, query: { id: String(id), file_id: String(fileId), type: "torrent", chosen_audio_index: String(audio) } });
  let hls = hlsOf(s.body), audios = audiosOf(s.body);
  if (!hls) {
    const presigned = presignedOf(s.body);
    if (presigned) {
      const g = await box(key, "stream/getstreamdata", { wait: 12000, query: { token: key, presigned_token: presigned, chosen_audio_index: String(audio) } });
      hls = hlsOf(g.body);
      if (!audios.length) audios = audiosOf(g.body);
    }
  }
  if (hls) return { url: hls, hls: true, audios };
  // The file itself always plays its first sound in a browser.
  if (audio) return { error: whyNot(s.status, s.body) };

  const d = await box(key, "torrents/requestdl", { query: { token: key, torrent_id: String(id), file_id: String(fileId) } });
  const url = directOf(d.body);
  if (url) return { url, hls: /\.m3u8(\?|$)/i.test(url) };
  return { error: whyNot(d.status, d.body) };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return json({ error: "method" }, 405);
  try {
    const token = req.headers.get("authorization")?.replace(/^Bearer /i, "").trim() ?? "";
    const {
      data: { user },
      error: bad,
    } = await db.auth.getUser(token);
    if (bad || !user) return json({ error: "sign_in" }, 401);

    let body: Record<string, unknown>;
    try {
      body = (await req.json()) as Record<string, unknown>;
    } catch {
      return json({ error: "bad_request" }, 400);
    }
    const op = typeof body?.op === "string" ? body.op : "";
    const key = await keyFor(user.id);

    if (op === "check") {
      // Settings checks a new key before saving it, so a key can come along with this one call.
      const given = typeof body?.key === "string" ? body.key.trim() : "";
      const use = given || key;
      if (!use || use.length > 200) return json({ error: "no_key" }, 400);
      const r = await box(use, "user/me");
      if (r.status === 200 && (r.body as { success?: unknown } | null)?.success === true) return json({ ok: true });
      return refuse(whyNot(r.status, r.body));
    }
    if (op === "cached") {
      const hashes = (Array.isArray(body?.hashes) ? body.hashes : []).map((x) => `${x}`.trim()).filter(isHash).slice(0, 30);
      if (!key || !hashes.length) return json({ cached: [] });
      const r = await box(key, "torrents/checkcached", { method: "POST", query: { format: "list" }, body: JSON.stringify({ hashes }), type: "application/json" });
      return json({ cached: cachedOf(r.body) });
    }
    if (!key) return json({ error: "no_key" }, 400);

    if (op === "add") {
      const src = typeof body?.src === "string" ? body.src.trim() : "";
      if (!isMagnet(src)) return json({ error: "bad_src" }, 400);
      const form = new FormData();
      form.append("magnet", src);
      const r = await box(key, "torrents/createtorrent", { method: "POST", body: form });
      const id = r.status === 200 ? torrentId((r.body as { data?: unknown } | null)?.data) : null;
      if (id != null) return json({ id });
      // Adding one the account already has can be refused; find it in the list instead.
      const hash = magnetHash(src);
      if (hash) {
        const l = await box(key, "torrents/mylist", { query: { limit: "1000", files: "false", bypass_cache: "true" } });
        const lj = l.body as { success?: unknown; data?: unknown } | null;
        const list: unknown[] = lj?.success === true && Array.isArray(lj.data) ? lj.data : [];
        const found = list.find((t) => `${(t as { hash?: unknown } | null)?.hash ?? ""}`.toLowerCase() === hash);
        const old = Number((found as { id?: unknown } | null)?.id ?? (found as { torrent_id?: unknown } | null)?.torrent_id);
        if (Number.isInteger(old) && old > 0) return json({ id: old });
      }
      return refuse(whyNot(r.status, r.body));
    }
    if (op === "list") {
      const id = Number(body?.id);
      if (!Number.isInteger(id) || id <= 0) return json({ error: "bad_id" }, 400);
      const r = await box(key, "torrents/myitem", { query: { id: String(id), bypass_cache: "true" } });
      const item = r.status === 200 ? itemOf(r.body) : null;
      if (item) return json(item);
      if (r.status === 200) return json({ ready: false, files: [] });
      return refuse(whyNot(r.status, r.body));
    }
    if (op === "link") {
      const id = Number(body?.id), fileId = Number(body?.fileId), audio = Number(body?.audio ?? 0);
      if (!Number.isInteger(audio) || audio < 0 || audio > 99) return json({ error: "bad_audio" }, 400);
      if (!Number.isInteger(id) || id <= 0 || !Number.isInteger(fileId) || fileId < 0) return json({ error: "bad_id" }, 400);
      const got = await playable(key, id, fileId, audio);
      if ("url" in got) return json(got);
      return refuse(got.error);
    }
    return json({ error: "unknown_op" }, 400);
  } catch (e) {
    console.error("torbox failed", e instanceof Error ? e.message : e);
    return json({ error: "failed" }, 502);
  }
});
