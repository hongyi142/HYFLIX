// Finds videos in the built-in Chinese VOD catalogues and torrent add-ons.
//   ?page=vod&k=&name=&orig=&year=&kind=&anime=&seasons=&season=&n=&ep=&providers=&preferred=&fresh=
//   ?page=torrents&k=&type=&season=&episode=&imdb=&fresh=
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";
import { ADDONS, type Any, type Hit, type Provider, PROVIDERS, pickStream, rankCandidates, rankTorrents, type Target, torrentsIn, vodQueries } from "./shape.ts";

const TMDB_KEY = Deno.env.get("TMDB_API_KEY") ?? "";
const MIN = 60e3;
const DAY = 24 * 3600e3;
/** Raise when answers change, so saved copies of the old ones are not used. */
const SHAPE = 5;
const UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36";

class Oops extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

// deno-lint-ignore no-explicit-any
type Ctx = { supabaseAdmin: { from: (table: string) => any } };

/** Reads a fresh answer from the cache, or makes one and keeps it when [keep] says so. */
async function cached<T>(ctx: Ctx, key: string, age: number, fresh: boolean, make: () => Promise<T>, keep: (x: T) => boolean = () => true): Promise<T> {
  const table = () => ctx.supabaseAdmin.from("source_cache");
  if (key && !fresh) {
    const { data, error } = await table().select("body, at").eq("key", key).maybeSingle();
    if (error) console.error("cache read", error.message);
    if (data && Date.now() - Date.parse(data.at) < age) return data.body as T;
  }
  const body = await make();
  if (key && keep(body)) {
    const { error } = await table().upsert({ key, body, at: new Date().toISOString() });
    if (error) console.error("cache write", error.message);
    // Now and then, clear out what nobody has asked for in a week.
    if (Math.random() < 0.02) await table().delete().lt("at", new Date(Date.now() - 7 * DAY).toISOString());
  }
  return body;
}

/** Resolves on a confident match, or with the best weaker one once every catalogue has answered. */
function best<T extends { score: number }>(jobs: Promise<T | null>[], confident = 60): Promise<T | null> {
  return new Promise((done) => {
    let left = jobs.length, top: T | null = null, over = false;
    if (!left) return done(null);
    const finish = (x: T | null) => {
      if (!over) {
        over = true;
        done(x);
      }
    };
    for (const j of jobs) {
      j.then((x) => {
        if (!x) return;
        if (!top || x.score > top.score) top = x;
        if (x.score >= confident) finish(x);
      }, () => {}).finally(() => {
        if (--left === 0) finish(top);
      });
    }
  });
}

/** The catalogues a request allows, in the app's order. No list means all of them. */
function chosen(p: URLSearchParams): Provider[] {
  const raw = p.get("providers");
  if (raw === null) return PROVIDERS;
  const out: Provider[] = [];
  for (const id of raw.split(",").map((s) => s.trim()).filter(Boolean)) {
    const found = PROVIDERS.find((x) => x.id === id);
    if (found && !out.includes(found)) out.push(found);
  }
  return out;
}

/** A chosen catalogue answers first; the rest still run, so a miss falls back without waiting long. */
function preferFirst(first: Promise<Hit | null>, rest: Promise<Hit | null>[], grace = 4000): Promise<Hit | null> {
  return new Promise((done) => {
    let over = false;
    const finish = (x: Hit | null) => {
      if (!over) {
        over = true;
        done(x);
      }
    };
    const others = best(rest);
    const timer = setTimeout(() => others.then(finish), grace);
    first.then((x) => {
      clearTimeout(timer);
      if (x) finish(x);
      else others.then(finish);
    }, () => {
      clearTimeout(timer);
      others.then(finish);
    });
  });
}

type Page = { list: Any[]; pages: number };

/** One macCMS search page. Bad answers and web pages count as empty. */
async function searchPage(base: string, q: string, page: number): Promise<Page> {
  try {
    const url = `${base}?ac=videolist&wd=${encodeURIComponent(q)}${page > 1 ? `&pg=${page}` : ""}`;
    const r = await fetch(url, { headers: { "user-agent": UA, accept: "application/json" }, signal: AbortSignal.timeout(7000) });
    if (!r.ok) {
      await r.body?.cancel();
      return { list: [], pages: 1 };
    }
    const text = await r.text();
    if (!text.trimStart().startsWith("{")) return { list: [], pages: 1 };
    const j = JSON.parse(text);
    return { list: Array.isArray(j?.list) ? j.list : [], pages: Math.max(1, Number(j?.pagecount) || 1) };
  } catch {
    return { list: [], pages: 1 };
  }
}

/** The rows one catalogue has for any of [queries]. */
async function searchProvider(ctx: Ctx, provider: Provider, queries: string[], fresh: boolean): Promise<Any[]> {
  const groups = await Promise.all(queries.map(async (q) => {
    const one = await cached(ctx, `vodq:${provider.id}:${q}:1:${SHAPE}`, 30 * MIN, fresh, () => searchPage(provider.base, q, 1), (x) => x.list.length > 0);
    let rows = [...one.list];
    // Only long result sets have a second page.
    if (one.pages > 1 && one.list.length >= 20) {
      const two = await cached(ctx, `vodq:${provider.id}:${q}:2:${SHAPE}`, 30 * MIN, fresh, () => searchPage(provider.base, q, 2), (x) => x.list.length > 0);
      rows = rows.concat(two.list);
    }
    return rows;
  }));
  const seen = new Set<string>();
  const out: Any[] = [];
  for (const r of groups.flat()) {
    const at = `${r?.vod_id ?? ""}:${r?.vod_name ?? ""}`;
    if (seen.add(at)) out.push(r);
  }
  return out;
}

const cjk = /[\u4e00-\u9fff]/;

async function tmdbName(k: string, lang: "en-US" | "zh-CN"): Promise<string> {
  if (!TMDB_KEY || !/^[mt]\d{1,9}$/.test(k)) return "";
  const type = k[0] === "m" ? "movie" : "tv";
  try {
    const r = await fetch(`https://api.themoviedb.org/3/${type}/${k.slice(1)}?${new URLSearchParams({ api_key: TMDB_KEY, language: lang })}`, { signal: AbortSignal.timeout(7000) });
    if (!r.ok) {
      await r.body?.cancel();
      return "";
    }
    const j = await r.json();
    return `${(type === "movie" ? j.title : j.name) ?? ""}`.trim();
  } catch {
    return "";
  }
}

const tmdbZh = (k: string) => tmdbName(k, "zh-CN");

/** The English and Chinese names and release year for a TMDB id, to tell one film from another in a pack. */
async function tmdbMeta(k: string): Promise<{ en: string; zh: string; year: number }> {
  if (!TMDB_KEY || !/^[mt]\d{1,9}$/.test(k)) return { en: "", zh: "", year: 0 };
  const type = k[0] === "m" ? "movie" : "tv";
  try {
    const [en, zh] = await Promise.all(["en-US", "zh-CN"].map(async (language) => {
      const r = await fetch(`https://api.themoviedb.org/3/${type}/${k.slice(1)}?${new URLSearchParams({ api_key: TMDB_KEY, language })}`, { signal: AbortSignal.timeout(7000) });
      if (!r.ok) {
        await r.body?.cancel();
        return null;
      }
      return await r.json();
    }));
    const date = `${en?.release_date ?? en?.first_air_date ?? ""}`;
    return {
      en: `${(type === "movie" ? en?.title : en?.name) ?? ""}`.trim(),
      zh: `${(type === "movie" ? zh?.title : zh?.name) ?? ""}`.trim(),
      year: Number(date.slice(0, 4)) || 0,
    };
  } catch {
    return { en: "", zh: "", year: 0 };
  }
}

/** The best stream for one episode from the VOD catalogues. */
async function vod(p: URLSearchParams, ctx: Ctx, fresh: boolean) {
  const name = (p.get("name") ?? "").trim().slice(0, 80);
  const orig = (p.get("orig") ?? "").trim().slice(0, 80);
  if (!name && !orig) throw new Oops(400, "Nothing to search for");
  const k = p.get("k") ?? "";
  const kind = p.get("kind") ?? "movie";
  const t: Target = {
    name,
    orig,
    year: Number(p.get("year")) || 0,
    movie: kind === "movie",
    anime: p.get("anime") === "1" || kind === "anime" || kind === "donghua",
    seasons: Math.max(1, Number(p.get("seasons")) || 1),
    season: p.get("season") ? Number(p.get("season")) || undefined : undefined,
    n: p.get("n") ? Number(p.get("n")) || undefined : undefined,
    ep: p.get("ep") ? Number(p.get("ep")) || undefined : undefined,
  };
  // English titles need their Chinese name to be found in the catalogues.
  if (/^[mt]\d{1,9}$/.test(k) && !cjk.test(`${name} ${orig}`)) {
    t.zh = await cached(ctx, `zh:${k}:${SHAPE}`, 30 * DAY, false, () => tmdbZh(k), (x) => !!x);
  }
  const queries = vodQueries(name, orig, t.zh);
  const list = chosen(p);
  const prefId = (p.get("preferred") ?? "").trim();
  const pref = list.find((x) => x.id === prefId);
  const pick = `${list.map((x) => x.id).join(",")}${pref ? `@${pref.id}` : ""}`;
  const key = /^[mt]\d{1,9}$/.test(k) ? `vod:${k}:${t.ep ?? 0}:${pick}:${SHAPE}` : "";
  return cached<{ url: string | null; source?: string; title?: string }>(ctx, key, 20 * MIN, fresh, async () => {
    if (!list.length) return { url: null };
    const jobs = list.map((provider, order) => (async (): Promise<Hit | null> => {
      try {
        const rows = await searchProvider(ctx, provider, queries, fresh);
        if (!rows.length) return null;
        return pickStream(rankCandidates(rows.map((raw) => ({ raw, source: provider.name, order })), t), t);
      } catch {
        return null;
      }
    })());
    let hit: Hit | null;
    if (pref) {
      const at = list.indexOf(pref);
      hit = await preferFirst(jobs[at], jobs.filter((_, i) => i !== at));
    } else {
      hit = await best(jobs);
    }
    // Let the slower catalogues finish filling the cache.
    EdgeRuntime.waitUntil(Promise.allSettled(jobs));
    return hit ? { url: hit.url, source: hit.source, title: hit.title } : { url: null };
  }, (x) => !!x.url);
}

/** The IMDb id for a TMDB title, needed by the torrent add-ons. */
async function tmdbImdb(k: string): Promise<string> {
  if (!TMDB_KEY || !/^[mt]\d{1,9}$/.test(k)) return "";
  const type = k[0] === "m" ? "movie" : "tv";
  try {
    const r = await fetch(`https://api.themoviedb.org/3/${type}/${k.slice(1)}/external_ids?${new URLSearchParams({ api_key: TMDB_KEY })}`, { signal: AbortSignal.timeout(7000) });
    if (!r.ok) {
      await r.body?.cancel();
      return "";
    }
    const j = await r.json();
    return typeof j.imdb_id === "string" && /^tt\d{5,9}$/.test(j.imdb_id) ? j.imdb_id : "";
  } catch {
    return "";
  }
}

/** Torrents from the Stremio add-ons for one title or episode. */
async function torrents(p: URLSearchParams, ctx: Ctx, fresh: boolean) {
  const k = p.get("k") ?? "";
  const type = k.startsWith("t") || p.get("type") === "tv" ? "tv" : "movie";
  const s = Number(p.get("season")) || 0, e = Number(p.get("episode")) || 0;
  let imdb = (p.get("imdb") ?? "").trim();
  if (!/^tt\d{5,9}$/.test(imdb)) {
    if (!/^[mt]\d{1,9}$/.test(k)) return { imdb: "", streams: [] };
    imdb = await cached(ctx, `imdb:${k}:${SHAPE}`, 30 * DAY, false, () => tmdbImdb(k), (x) => !!x);
  }
  if (!imdb) return { imdb: "", streams: [] };
  const key = `tor:${imdb}:${type}:${s}:${e}:${SHAPE}:${ADDONS.map((a) => a.name).join(",")}`;
  return cached(ctx, key, 15 * MIN, fresh, async () => {
    const info = /^[mt]\d{1,9}$/.test(k)
      ? await cached(ctx, `meta:${k}:${SHAPE}`, 30 * DAY, false, () => tmdbMeta(k), (x) => !!(x.en || x.zh))
      : { en: "", zh: "", year: 0 };
    const titles = [info.en, info.zh, (p.get("name") ?? "").trim(), (p.get("orig") ?? "").trim()].filter(Boolean);
    const path = type === "tv" && s > 0 && e > 0 ? `/stream/series/${imdb}:${s}:${e}.json` : `/stream/movie/${imdb}.json`;
    const lists = await Promise.all(ADDONS.map(async (a) => {
      try {
        const r = await fetch(`${a.base}${path}`, { headers: { "user-agent": UA, accept: "application/json" }, signal: AbortSignal.timeout(8000) });
        if (!r.ok) {
          await r.body?.cancel();
          return [];
        }
        const text = await r.text();
        if (!text.trimStart().startsWith("{")) return [];
        return torrentsIn(JSON.parse(text), a.name);
      } catch {
        return [];
      }
    }));
    return { imdb, streams: rankTorrents(lists.flat(), titles, type === "movie", info.year) };
  }, (x) => x.streams.length > 0);
}

export default {
  fetch: withSupabase({ auth: ["publishable"] }, async (req, ctx) => {
    try {
      const p = new URL(req.url).searchParams;
      const tree = ctx as unknown as Ctx;
      const fresh = p.get("fresh") === "1";
      if (p.get("page") === "vod") return Response.json(await vod(p, tree, fresh));
      if (p.get("page") === "torrents") return Response.json(await torrents(p, tree, fresh));
      throw new Oops(400, "Unknown page");
    } catch (e) {
      const status = e instanceof Oops ? e.status : 502;
      if (status >= 500) console.error(e);
      return Response.json({ error: status >= 500 ? "Sources are not answering" : (e as Error).message }, { status });
    }
  }),
};
