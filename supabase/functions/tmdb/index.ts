// Titles, pictures and lists from TMDB, shaped for the app.
//   ?page=home | browse&type= | list&type=&genre=&region=&year=&sort=&n= | search&q= | title&k= | bangumi
// Add &lang=zh for Chinese titles and descriptions.
import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";
import { type Any, facts, type Filter, good, item, type Lang, mix, names, queries, REGIONS, same, soon, today, trailer } from "./shape.ts";

const KEY = Deno.env.get("TMDB_API_KEY")!;
const HOUR = 3600e3;
/** Raise when answers change, so saved copies of the old ones are not used. */
const SHAPE = 7;

class Oops extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

async function tmdb(path: string, lang: Lang, q: Record<string, string> = {}): Promise<Any> {
  const url = `https://api.themoviedb.org/3${path}?${new URLSearchParams({ api_key: KEY, language: lang, ...q })}`;
  for (let i = 0;; i++) {
    const r = await fetch(url, { signal: AbortSignal.timeout(8000) });
    if (r.ok) return r.json();
    await r.body?.cancel();
    // Too many at once: wait as told and try again.
    if (r.status === 429 && i < 2) {
      await new Promise((ok) => setTimeout(ok, 1000 * (Number(r.headers.get("retry-after")) || 1)));
      continue;
    }
    throw new Oops(r.status === 404 ? 404 : 502, `TMDB answered ${r.status} for ${path}`);
  }
}

/** Without an English name TMDB gives the original one. English lists leave those out; search and filters still find them. */
const readable = (lang: Lang) => (x: Any) => lang === "zh-CN" || !/[\p{Script=Han}\p{Script=Hangul}\p{Script=Hiragana}\p{Script=Katakana}]/u.test(x.title ?? x.name ?? "");

const list = async (path: string, lang: Lang, q: Record<string, string> = {}, media?: string) =>
  (await tmdb(path, lang, q)).results.filter(good).filter(readable(lang)).map((x: Any) => item(x, media));

/** A filter's first page. */
const pick = (f: Partial<Filter>, lang: Lang, extra: Record<string, string> = {}) => {
  const [x] = queries({ type: "Movies", genre: "All", region: "All", year: "All", sort: "Popular", ...f });
  return list(x.path, lang, { ...x.q, ...extra }, x.media);
};

/** Adds length and air dates. A title that fails keeps what it had. */
const full = (l: Any[], lang: Lang) =>
  Promise.all(l.map(async (t) => {
    try {
      return { ...t, ...facts(await tmdb(`/${t.k[0] === "m" ? "movie" : "tv"}/${t.k.slice(1)}`, lang)) };
    } catch {
      return t;
    }
  }));

const airing = (days: number) => ({ "air_date.gte": today(-days), "air_date.lte": today() });
const byLast = (a: Any, b: Any) => (b.last?.date ?? "").localeCompare(a.last?.date ?? "");
const newMovies = (lang: Lang) => pick({}, lang, { "primary_release_date.gte": today(-75), "vote_count.gte": "10" });
const isAnime = (t: Any) => t.kind === "anime" || t.kind === "donghua";

const HOT = ["Top Trending Series", "Top Trending Chinese Series", "Top Trending Korean Series", "Top Trending Chinese Animation", "Top Trending Hong Kong Series"];

/** The ten most popular series with an episode in the last two months. [from] checks where a title was made. */
const hot = async (f: Partial<Filter>, lang: Lang, from: (made: string[]) => boolean = () => true) => {
  const [x] = queries({ type: "Shows", genre: "All", region: "All", year: "All", sort: "Popular", ...f });
  const r = await tmdb(x.path, lang, { ...x.q, ...airing(60), "vote_count.gte": "0" });
  return r.results.filter(readable(lang)).filter((t: Any) => t.poster_path && !t.adult && from(t.origin_country ?? [])).slice(0, 10).map((t: Any) => item(t, "tv"));
};
// Hong Kong has a shelf of its own.
const mainland = (made: string[]) => !made.includes("HK") && !made.includes("TW");

async function home(lang: Lang) {
  const shelves = Promise.all([
    list("/trending/tv/week", lang, {}, "tv").then((l) => l.filter((t: Any) => !isAnime(t)).slice(0, 10)),
    hot({ genre: "Chinese" }, lang, mainland),
    hot({ genre: "Korean" }, lang),
    hot({ type: "Donghua" }, lang, mainland),
    hot({ region: "Hong Kong" }, lang, (made) => !made.includes("CN")),
  ]);
  const [week, zh, ko, zhNew, koNew, enNew, anime, fresh] = await Promise.all([
    list("/trending/all/week", lang),
    pick({ type: "Shows", genre: "Chinese" }, lang, { "first_air_date.gte": today(-540) }),
    pick({ type: "Shows", genre: "Korean" }, lang, { "first_air_date.gte": today(-540) }),
    pick({ type: "Shows", genre: "Chinese" }, lang, airing(10)),
    pick({ type: "Shows", genre: "Korean" }, lang, airing(10)),
    pick({ type: "Shows", genre: "Western" }, lang, airing(10)),
    pick({ type: "Anime" }, lang, airing(10)),
    newMovies(lang),
  ]);
  const series = week.filter((t: Any) => t.kind !== "movie"), movies = week.filter((t: Any) => t.kind === "movie");
  const [popular, eps, banner] = await Promise.all([
    full(mix<Any>(zh, movies, ko, series, anime).slice(0, 10), lang),
    full(mix<Any>(zhNew, koNew, enNew, anime).slice(0, 16), lang),
    full(fresh.slice(0, 1), lang),
  ]);
  return { popular, episodes: eps.filter((t) => t.last?.date).sort(byLast).slice(0, 12), top: week.slice(0, 10), movies: fresh.slice(0, 14), banner: banner[0] ?? null, shelves: (await shelves).map((items, i) => ({ name: HOT[i], items })) };
}

/** New Chinese animated series from Bangumi, most followed first. TMDB has the pictures, so what it doesn't know is left out. */
async function bangumi(lang: Lang) {
  const r = await fetch("https://api.bgm.tv/v0/search/subjects?limit=20", {
    method: "POST",
    headers: { "content-type": "application/json", "user-agent": "HYFLIX/2 (streaming catalogue)" },
    body: JSON.stringify({ keyword: "", sort: "heat", filter: { type: [2], meta_tags: ["中国", "WEB"], air_date: [`>=${today(-180)}`, `<=${today()}`] } }),
    signal: AbortSignal.timeout(8000),
  });
  if (!r.ok) throw new Oops(502, `Bangumi answered ${r.status}`);
  const found = await Promise.all((await r.json()).data.filter((x: Any) => !x.nsfw && x.eps !== 1).map(async (x: Any) => {
    for (const name of names(x)) {
      const hit = same(name, (await tmdb("/search/tv", lang, { query: name })).results);
      if (hit) return item(hit, "tv");
    }
    return null;
  }));
  return { items: mix<Any>(found.filter((t) => t)) };
}

const SHELVES: Record<string, string[]> = { Movies: ["Thriller", "Action", "Drama"], Shows: ["Chinese", "Korean", "Western"], Anime: ["Japanese", "Donghua"] };

async function browse(type: string, lang: Lang) {
  if (!SHELVES[type]) throw new Oops(400, "Unknown type");
  const shelves = Promise.all(SHELVES[type].map((genre) => pick({ type, genre }, lang, type === "Movies" ? {} : { "first_air_date.gte": today(-900) })));
  let top: Any[], fresh: Any[], lead: Any[];
  if (type === "Movies") {
    [top, fresh] = await Promise.all([list("/trending/movie/week", lang, {}, "movie"), newMovies(lang)]);
    fresh = await full(fresh.slice(0, 12), lang);
    lead = fresh.slice(0, 4);
  } else if (type === "Shows") {
    const [week, a, b, c] = await Promise.all([list("/trending/tv/week", lang, {}, "tv"), ...["Chinese", "Korean", "Western"].map((genre) => pick({ type, genre }, lang, airing(10)))]);
    top = week.filter((t: Any) => !isAnime(t));
    fresh = (await full(mix<Any>(a, b, c).slice(0, 15), lang)).filter((t) => t.last?.date);
    lead = fresh.slice(0, 4);
    fresh = [...fresh].sort(byLast);
  } else {
    // Everything that airs from a week ago to a week ahead, so the app can sort it by day.
    const near = { "air_date.gte": today(-7), "air_date.lte": today(7) };
    const [ja, zh] = await Promise.all(["Japanese", "Donghua"].map((genre) => pick({ type, genre }, lang, near)));
    fresh = await full(mix<Any>(ja, zh).slice(0, 32), lang);
    top = mix<Any>(ja, zh).sort((a, b) => b.pop - a.pop);
    lead = fresh.slice(0, 4);
  }
  return { featured: lead, fresh, top: top.slice(0, 10), shelves: (await shelves).map((items, i) => ({ name: SHELVES[type][i], items: items.slice(0, 16) })) };
}

async function grid(f: Filter, n: number, lang: Lang) {
  const got = await Promise.all(queries(f).map(async (x) => {
    const r = await tmdb(x.path, lang, { ...x.q, page: String(n) }).catch((e) => {
      // One half can run out of pages before the other.
      if (n > 1) return { results: [], total_results: 0, total_pages: 0 };
      throw e;
    });
    return { total: r.total_results as number, pages: r.total_pages as number, items: r.results.filter((t: Any) => t.poster_path && !t.adult).map((t: Any) => item(t, x.media)) };
  }));
  return { items: mix<Any>(...got.map((g) => g.items)), total: got.reduce((s, g) => s + g.total, 0), more: n < Math.min(500, Math.max(...got.map((g) => g.pages))) };
}

async function search(q: string, lang: Lang) {
  const r = await tmdb("/search/multi", lang, { query: q, include_adult: "false" });
  const seen = (l: Any[]) => l.filter((x) => x.media_type !== "person" && x.poster_path && !x.adult);
  // A name finds what that person is known for.
  const who = r.results[0]?.media_type === "person" ? r.results[0] : null;
  let known: Any[] = [];
  if (who) {
    const c = await tmdb(`/person/${who.id}/combined_credits`, lang);
    known = seen(who.known_for_department === "Directing" ? c.crew.filter((x: Any) => x.job === "Director") : c.cast)
      .filter((x) => !(x.genre_ids ?? []).some((g: number) => g === 10767 || g === 10763))
      .sort((a, b) => b.vote_count - a.vote_count).slice(0, 20);
  }
  return { items: mix<Any>([...known, ...seen(r.results)].map((x) => item(x))) };
}

/** A language or country in words, or "" when the code is TMDB's own ("cn" is Cantonese there). */
function called(type: "language" | "region", code: string, lang: Lang) {
  try {
    return new Intl.DisplayNames([lang], { type, fallback: "none" }).of(code) ?? "";
  } catch {
    return "";
  }
}

async function title(k: string, lang: Lang) {
  const movie = k[0] === "m", path = `/${movie ? "movie" : "tv"}/${k.slice(1)}`;
  const d = await tmdb(path, lang, { append_to_response: `${movie ? "credits" : "aggregate_credits"},recommendations,translations,videos`, include_video_language: "zh,en,ko,ja,null" });
  // Chinese descriptions are often missing; English beats nothing.
  if (!d.overview) d.overview = d.translations?.translations?.find((x: Any) => x.iso_639_1 === "en")?.data?.overview ?? "";
  const numbers: number[] = movie ? [] : d.seasons.filter((s: Any) => s.season_number > 0 && s.episode_count > 0).map((s: Any) => s.season_number);
  // TMDB hands over up to 20 seasons in one go.
  const parts: number[][] = [];
  for (let i = 0; i < numbers.length; i += 20) parts.push(numbers.slice(i, i + 20));
  const seasons = Object.assign({}, ...await Promise.all(parts.map((p) => tmdb(path, lang, { append_to_response: p.map((s) => `season/${s}`).join(",") }))));
  const usual = d.episode_run_time?.[0] || d.last_episode_to_air?.runtime || 0;
  const eps = numbers.flatMap((s) =>
    (seasons[`season/${s}`]?.episodes ?? []).filter((e: Any) => e.air_date && e.air_date <= today())
      .map((e: Any) => ({ s, n: e.episode_number, name: e.name ?? "", blurb: (e.overview ?? "").slice(0, 220), still: e.still_path ?? "", min: e.runtime || usual, date: e.air_date }))
  );
  const cast = (d.credits ?? d.aggregate_credits).cast.slice(0, 12).map((c: Any) => ({ name: c.name, role: c.character ?? c.roles?.[0]?.character ?? "", photo: c.profile_path ?? "" }));
  const base = item(d, movie ? "movie" : "tv");
  let similar = d.recommendations.results.filter(good).filter(readable(lang)).map((x: Any) => item(x));
  if (similar.length < 6 && base.tags[0]) {
    const type = movie ? "Movies" : isAnime(base) ? "Anime" : "Shows";
    similar = [...similar, ...await pick({ type, genre: base.tags[0] }, lang).catch(() => [])];
  }
  return {
    ...base,
    ...facts(d),
    eps,
    soon: soon(numbers.flatMap((s) => seasons[`season/${s}`]?.episodes ?? [])),
    cast,
    trailer: trailer(d.videos?.results ?? [], lang),
    by: movie ? d.credits.crew.filter((c: Any) => c.job === "Director").map((c: Any) => c.name).slice(0, 2) : d.created_by.map((c: Any) => c.name).slice(0, 2),
    langs: d.spoken_languages.map((l: Any) => (lang === "zh-CN" && called("language", l.iso_639_1, lang)) || l.name || l.english_name).slice(0, 3),
    places: (d.origin_country ?? d.production_countries?.map((c: Any) => c.iso_3166_1) ?? []).slice(0, 2).map((c: string) => Object.keys(REGIONS).find((n) => REGIONS[n] === c) ?? (called("region", c, lang) || c)),
    similar: mix<Any>(similar.filter((t: Any) => t.k !== k)).slice(0, 12),
  };
}

const known = (v: string | null, ok: (v: string) => boolean, or: string) => (v && ok(v) ? v : or);

/** What was asked, a name to save it under, and how long it stays fresh. */
function route(p: URLSearchParams): { key: string | null; age: number; get: () => Promise<Any> } {
  const lang: Lang = p.get("lang") === "zh" ? "zh-CN" : "en-US", page = p.get("page");
  // Lists depend on the date, so a new day never starts with yesterday's.
  const day = `${lang}:${today()}:${SHAPE}`;
  if (page === "home") return { key: `home:${day}`, age: 3 * HOUR, get: () => home(lang) };
  if (page === "browse") {
    const type = p.get("type") ?? "";
    return { key: SHELVES[type] ? `browse:${type}:${day}` : null, age: 3 * HOUR, get: () => browse(type, lang) };
  }
  if (page === "list") {
    const f: Filter = {
      type: known(p.get("type"), (v) => ["Movies", "Shows", "Anime", "Donghua", "Variety"].includes(v), "All"),
      genre: known(p.get("genre"), (v) => /^[A-Za-z-]{2,12}$/.test(v), "All"),
      region: known(p.get("region"), (v) => v in REGIONS, "All"),
      year: known(p.get("year"), (v) => /^(20\d\d|Earlier)$/.test(v), "All"),
      sort: known(p.get("sort"), (v) => ["Newest", "Top rated"].includes(v), "Popular"),
    };
    const n = Math.min(500, Math.max(1, Math.trunc(Number(p.get("n"))) || 1));
    // Only first pages are asked for often enough to keep.
    return { key: n === 1 ? `list:${Object.values(f).join(":")}:${day}` : null, age: 6 * HOUR, get: () => grid(f, n, lang) };
  }
  if (page === "bangumi") return { key: `bangumi:${day}`, age: 6 * HOUR, get: () => bangumi(lang) };
  if (page === "search") {
    const q = (p.get("q") ?? "").trim().slice(0, 80);
    if (!q) throw new Oops(400, "Nothing to search for");
    return { key: null, age: 0, get: () => search(q, lang) };
  }
  if (page === "title") {
    const k = p.get("k") ?? "";
    if (!/^[mt]\d{1,9}$/.test(k)) throw new Oops(400, "Unknown title");
    return { key: `title:${k}:${lang}:${SHAPE}`, age: 12 * HOUR, get: () => title(k, lang) };
  }
  throw new Oops(400, "Unknown page");
}

export default {
  fetch: withSupabase({ auth: ["publishable"] }, async (req, ctx) => {
    const table = () => ctx.supabaseAdmin.from("tmdb_cache");
    try {
      const r = route(new URL(req.url).searchParams);
      if (!r.key) return Response.json(await r.get());

      const { data: old, error } = await table().select("body, at").eq("key", r.key).maybeSingle();
      if (error) console.error("cache read", error.message);
      const renew = async () => {
        const body = await r.get();
        const { error } = await table().upsert({ key: r.key, body, at: new Date().toISOString() });
        if (error) console.error("cache write", error.message);
        // Now and then, clear out what nobody has asked for in a month.
        if (Math.random() < .02) await table().delete().lt("at", today(-30));
        return body;
      };
      if (!old) return Response.json(await renew());
      // Late answers go out at once and are refreshed for the next person.
      if (Date.now() - Date.parse(old.at) > r.age) EdgeRuntime.waitUntil(renew().catch((e) => console.error("refresh", e.message)));
      return Response.json(old.body);
    } catch (e) {
      const status = e instanceof Oops ? e.status : 502;
      if (status >= 500) console.error(e);
      return Response.json({ error: status >= 500 ? "TMDB is not answering" : (e as Error).message }, { status });
    }
  }),
};
