// Comments that fly over the video, from the danmu_api we run ourselves. Its address holds a password, so it stays here.
//   ?k=m157336 | ?k=t1396&season=2&episode=3
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";
import { type Any, lines, tries } from "./shape.ts";

/** Like https://name.vercel.app/password */
const API = (Deno.env.get("DANMU_API") ?? "").replace(/\/+$/, "");
const KEY = Deno.env.get("TMDB_API_KEY")!;
const DAY = 86400e3;

class Oops extends Error {}

/** Never lets an address with a key into an error or a log. */
async function get(url: string, limit: number, more: RequestInit = {}): Promise<Any> {
  const r = await fetch(url, { ...more, signal: AbortSignal.timeout(limit) }).catch(() => null);
  const d = r?.ok ? await r.json().catch(() => null) : null;
  if (d) return d;
  throw new Error(`${new URL(url).host} answered ${r?.status ?? "nothing"}`);
}

async function find(k: string, season?: number, episode?: number) {
  const movie = k[0] === "m";
  const t = await get(`https://api.themoviedb.org/3/${movie ? "movie" : "tv"}/${k.slice(1)}?${new URLSearchParams({ api_key: KEY, language: "zh-CN" })}`, 8000);
  for (const name of tries(t, season, episode)) {
    const m = await get(`${API}/api/v2/match`, 30000, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ fileName: name }) });
    const id = m.isMatched && m.matches?.[0]?.episodeId;
    if (id) return { lines: lines((await get(`${API}/api/v2/comment/${id}?format=json`, 20000)).comments ?? []) };
  }
  return { lines: [] };
}

export default {
  fetch: withSupabase({ auth: ["publishable"] }, async (req, ctx) => {
    const table = () => ctx.supabaseAdmin.from("tmdb_cache");
    try {
      const p = new URL(req.url).searchParams, k = p.get("k") ?? "";
      const num = (name: string, max: number) => {
        const n = Number(p.get(name) ?? NaN);
        if (!Number.isInteger(n) || n < 0 || n > max) throw new Oops(`Wrong ${name}`);
        return n;
      };
      if (!/^[mt]\d{1,9}$/.test(k)) throw new Oops("Unknown title");
      const at = k[0] === "m" ? [] : [num("season", 999), num("episode", 9999)];
      if (!API) throw new Error("DANMU_API is not set");

      // Shares the table with the titles, which also clears out old answers.
      const key = `danmu1:${k}:${at.join(":")}`;
      const { data: old } = await table().select("body, at").eq("key", key).maybeSingle();
      // New episodes gather comments for a while, so "none" is asked again sooner.
      if (old && Date.now() - Date.parse(old.at) < (old.body.lines.length ? 3 : .1) * DAY) return Response.json(old.body);
      const body = await find(k, at[0], at[1]);
      const { error } = await table().upsert({ key, body, at: new Date().toISOString() });
      if (error) console.error("cache write", error.message);
      return Response.json(body);
    } catch (e) {
      if (e instanceof Oops) return Response.json({ error: e.message }, { status: 400 });
      console.error((e as Error).message);
      return Response.json({ error: "Comments are not answering" }, { status: 502 });
    }
  }),
};
