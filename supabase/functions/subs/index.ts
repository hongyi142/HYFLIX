// Subtitles from SubDL, then OpenSubtitles. Finds the right file and answers with its text, so the keys stay here.
//   ?k=m157336&lang=en | ?k=t1396&lang=zh&season=2&episode=3
// Add &from= with the last answer's `next` for another one.
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";
import { unzipSync } from "fflate";
import { type Any, fileIn, isExact, ranked, rankedOpen, textOf, type Tongue, type Want } from "./shape.ts";

const KEY = Deno.env.get("SUBDL_API_KEY")!;
const OPEN = Deno.env.get("OPENSUBTITLES_API_KEY") ?? "";
const DAY = 86400e3, BIG = 3e6;
/** Places from here on are in OpenSubtitles' list. */
const SECOND = 1000;

class Oops extends Error {}

/** Never lets a key into an error or a log. */
async function get(url: string, more: RequestInit = {}): Promise<Response> {
  const r = await fetch(url, { ...more, signal: AbortSignal.timeout(12000) }).catch(() => null);
  if (r?.ok) return r;
  await r?.body?.cancel();
  throw new Error(`${new URL(url).host} answered ${r?.status ?? "nothing"}`);
}

/** Only 100 downloads a day for everyone together, so it is asked last and tries few. */
async function open(w: Want, k: string, from: number) {
  const headers = { "api-key": OPEN, "user-agent": "HYFLIX v2.0", accept: "application/json", "content-type": "application/json" }, api = "https://api.opensubtitles.com/api/v1";
  // Sorted by name, or it answers with a redirect.
  const q = new URLSearchParams(w.episode === undefined
    ? { languages: w.lang === "en" ? "en" : "zh-cn,zh-tw", tmdb_id: k.slice(1) }
    : { episode_number: String(w.episode), languages: w.lang === "en" ? "en" : "zh-cn,zh-tw", parent_tmdb_id: k.slice(1), season_number: String(w.season) });
  const l = rankedOpen((await (await get(`${api}/subtitles?${q}`, { headers })).json()).data ?? [], w);
  for (let i = from; i < Math.min(l.length, from + 3); i++) {
    const { link } = await (await get(`${api}/download`, { method: "POST", headers, body: JSON.stringify({ file_id: l[i].id }) })).json();
    const got = textOf(new Uint8Array(await (await get(link)).arrayBuffer()), l[i].name, w.lang);
    if (got) return { ...got, next: i + 1 < l.length ? SECOND + i + 1 : null };
  }
  return { text: null, ext: null, next: null };
}

async function find(k: string, w: Want, from: number) {
  if (from >= SECOND) return open(w, k, from - SECOND);
  const q: Record<string, string> = { api_key: KEY, tmdb_id: k.slice(1), type: k[0] === "m" ? "movie" : "tv", languages: w.lang === "en" ? "EN" : "ZH,ZH_BG", subs_per_page: "30" };
  const ask = async (extra: Record<string, string>) => (await (await get(`https://api.subdl.com/api/v1/subtitles?${new URLSearchParams({ ...q, ...extra })}`)).json()).subtitles ?? [];
  // Packs are often filed under their first episode or without a season, so the season and the show are asked for too.
  const season = { season_number: String(w.season) };
  const lists: Any[][] = await Promise.all(w.episode === undefined ? [ask({})] : [ask({ ...season, episode_number: String(w.episode) }), ask(season), ask({ ...season, full_season: "1" }), ask({})]);
  const seen = new Set<string>();
  const l = ranked(lists.flat().filter((x) => !seen.has(x.url) && seen.add(x.url)), w);
  let broken: unknown;
  // A few that don't fit are passed over, but not the whole list in one go.
  for (let i = from; i < Math.min(l.length, from + 10); i++) {
    let zip: Uint8Array;
    try {
      zip = new Uint8Array(await (await get(`https://dl.subdl.com${l[i].url}`)).arrayBuffer());
    } catch (e) {
      broken = e;
      continue;
    }
    if (zip.length > BIG) continue;
    try {
      const names: string[] = [];
      unzipSync(zip, { filter: (f) => (f.originalSize < BIG && names.push(f.name), false) });
      const name = fileIn(names, w, isExact(l[i], w));
      if (!name) continue;
      const got = textOf(unzipSync(zip, { filter: (f) => f.name === name })[name], `${name} ${l[i].release_name} ${l[i].language === "ZH_BG" ? "big5" : ""}`, w.lang);
      if (got) return { ...got, next: i + 1 < l.length ? i + 1 : OPEN ? SECOND : null };
    } catch {
      // Damaged, or packed as something other than zip.
    }
  }
  // Nothing found because of a fault must not be remembered as "there is none".
  if (broken) throw broken;
  return OPEN ? open(w, k, 0) : { text: null, ext: null, next: null };
}

export default {
  fetch: withSupabase({ auth: ["publishable"] }, async (req, ctx) => {
    const table = () => ctx.supabaseAdmin.from("tmdb_cache");
    try {
      const p = new URL(req.url).searchParams, k = p.get("k") ?? "", lang = p.get("lang") as Tongue;
      const num = (name: string, max: number) => {
        const n = Number(p.get(name) ?? NaN);
        if (!Number.isInteger(n) || n < 0 || n > max) throw new Oops(`Wrong ${name}`);
        return n;
      };
      if (!/^[mt]\d{1,9}$/.test(k) || !["en", "zh"].includes(lang)) throw new Oops("Unknown title or language");
      const w: Want = k[0] === "m" ? { lang } : { lang, season: num("season", 999), episode: num("episode", 9999) }, from = p.has("from") ? num("from", 2000) : 0;

      // Shares the table with the titles, which also clears out old answers.
      const key = `subs4:${k}:${lang}:${w.season ?? 0}:${w.episode ?? 0}:${from}`;
      const { data: old } = await table().select("body, at").eq("key", key).maybeSingle();
      // New episodes get their subtitles later, so "none" is asked again sooner.
      if (old && Date.now() - Date.parse(old.at) < (old.body.text ? 29 : .25) * DAY) return Response.json(old.body);
      const body = await find(k, w, from);
      const { error } = await table().upsert({ key, body, at: new Date().toISOString() });
      if (error) console.error("cache write", error.message);
      return Response.json(body);
    } catch (e) {
      if (e instanceof Oops) return Response.json({ error: e.message }, { status: 400 });
      console.error((e as Error).message);
      return Response.json({ error: "Subtitles are not answering" }, { status: 502 });
    }
  }),
};
