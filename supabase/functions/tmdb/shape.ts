// Turns TMDB answers into what the app shows, and app filters into TMDB queries.

// deno-lint-ignore no-explicit-any
export type Any = any;
export type Lang = "en-US" | "zh-CN";

const GENRES: Record<number, string> = {
  28: "Action", 12: "Adventure", 16: "Animation", 35: "Comedy", 80: "Crime", 99: "Documentary", 18: "Drama",
  10751: "Family", 14: "Fantasy", 36: "History", 27: "Horror", 10402: "Music", 9648: "Mystery", 10749: "Romance",
  878: "Sci-Fi", 53: "Thriller", 10752: "War", 37: "Western", 10759: "Action", 10762: "Kids", 10763: "News",
  10764: "Reality", 10765: "Sci-Fi", 10766: "Soap", 10767: "Talk", 10768: "War",
};

export const REGIONS: Record<string, string> = {
  "Western": "US|GB|CA|AU|IE|NZ", "Mainland China": "CN", "United States": "US", "Hong Kong": "HK", "Taiwan": "TW", "Japan": "JP", "South Korea": "KR",
  "United Kingdom": "GB", "France": "FR", "Germany": "DE", "Italy": "IT", "Spain": "ES", "India": "IN", "Thailand": "TH", "Russia": "RU",
};

export const today = (plus = 0) => new Date(Date.now() + plus * 864e5).toISOString().slice(0, 10);

/** One title as the app knows it. Lists leave out length, which only the details have. */
export function item(x: Any, media?: string) {
  const movie = (media ?? x.media_type ?? (x.title ? "movie" : "tv")) === "movie";
  const ids: number[] = x.genre_ids ?? x.genres?.map((g: Any) => g.id) ?? [];
  const lang = x.original_language, drawn = ids.includes(16);
  const kind = movie ? "movie" : drawn && lang === "ja" ? "anime" : drawn && lang === "zh" ? "donghua" : "show";
  const name = x.title ?? x.name ?? "", orig = x.original_title ?? x.original_name ?? "";
  // "Animation" says nothing on an anime page.
  const tags = [...new Set(ids.map((g) => GENRES[g]).filter((g) => g && !(g === "Animation" && kind !== "movie" && kind !== "show")))];
  const date: string = x.release_date ?? x.first_air_date ?? "";
  return {
    k: (movie ? "m" : "t") + x.id,
    name,
    orig: orig.toLowerCase() === name.toLowerCase() ? "" : orig,
    kind,
    year: Number(date.slice(0, 4)) || 0,
    date,
    tags,
    rating: Math.round((x.vote_average ?? 0) * 10) / 10,
    pop: x.popularity ?? 0,
    blurb: x.overview ?? "",
    poster: x.poster_path ?? "",
    wide: x.backdrop_path ?? "",
  };
}

/** Worth showing in a list: released, with both pictures. */
export const good = (x: Any) => x.poster_path && x.backdrop_path && !x.adult && (x.release_date ?? x.first_air_date ?? "9") <= today();

const spot = (e: Any) => e ? { s: e.season_number, n: e.episode_number, date: e.air_date ?? "" } : null;

/** What airs next, from the seasons' own pages. Starts a day early, since it can still be yesterday where the person is. */
export const soon = (eps: Any[]) =>
  eps.filter((e) => e.air_date && e.air_date >= today(-1)).map(spot).sort((a, b) => a!.date.localeCompare(b!.date)).slice(0, 40);

/** The parts only a details call knows: length, and which episode is out. */
export function facts(d: Any) {
  const seasons = (d.seasons ?? []).filter((s: Any) => s.season_number > 0 && s.episode_count > 0);
  return {
    size: d.title ? d.runtime || 0 : seasons.reduce((n: number, s: Any) => n + s.episode_count, 0),
    seasons: d.title ? 1 : Math.max(1, seasons.length),
    last: spot(d.last_episode_to_air),
    next: spot(d.next_episode_to_air),
    ended: ["Ended", "Canceled"].includes(d.status),
  };
}

export type Filter = { type: string; genre: string; region: string; year: string; sort: string };

const MOVIE: Record<string, string> = {
  Drama: "18", Comedy: "35", Romance: "10749", Action: "28", Thriller: "53", Crime: "80", Suspense: "9648", Mystery: "9648", Horror: "27", "Sci-Fi": "878",
  Fantasy: "14", Documentary: "99", War: "10752", Family: "10751", Adventure: "12", History: "36", Historical: "36",
};
const TV: Record<string, string> = {
  Drama: "18", Comedy: "35", Action: "10759", Adventure: "10759", Crime: "80", Mystery: "9648", Suspense: "9648", "Sci-Fi": "10765", Fantasy: "10765",
  Documentary: "99", War: "10768", Family: "10751",
};
// TMDB has no such genre for series, or for movies at all, so these go by keyword.
const WORDS: Record<string, string> = { Romance: "9840", Thriller: "316362|288394", Horror: "315058", Historical: "192772|15060", History: "192772|15060", Youth: "10683" };
const LANGS: Record<string, string> = { Chinese: "zh", Korean: "ko", Western: "en", Japanese: "ja", Donghua: "zh" };

/** The TMDB list calls that answer a filter. More than one when movies and series mix. */
export function queries(f: Filter): { path: string; media: "movie" | "tv"; q: Record<string, string> }[] {
  if (f.type === "All") return [...queries({ ...f, type: "Movies" }), ...queries({ ...f, type: "Series" })];
  const movie = f.type === "Movies", drawn = f.type === "Anime" || f.type === "Donghua";
  const q: Record<string, string> = { include_adult: "false" };
  const date = movie ? "primary_release_date" : "first_air_date";
  const genres: string[] = [];
  if (drawn) genres.push("16");
  if (f.type === "Shows") q.without_genres = "16,10762,10763,10764,10766,10767";
  // Daily news, soaps and young children's shows would otherwise top every popular list.
  if (f.type === "Series") q.without_genres = "10762,10763,10766,10767";
  if (drawn) q.without_genres = "10762";
  if (f.type === "Variety") genres.push("10764|10767");
  if (drawn) q.with_original_language = f.type === "Donghua" ? "zh" : "ja|zh";

  if (f.genre !== "All") {
    if (LANGS[f.genre]) q.with_original_language = LANGS[f.genre];
    else {
      const g = (movie ? MOVIE : TV)[f.genre];
      if (g) genres.push(g);
      else if (WORDS[f.genre]) q.with_keywords = WORDS[f.genre];
    }
  }
  // TMDB takes either "all of" or "any of", never both.
  if (genres.length) q.with_genres = genres.length > 1 && genres.some((g) => g.includes("|")) ? genres.filter((g) => !g.includes("|")).join(",") : genres.join(",");
  if (REGIONS[f.region]) q.with_origin_country = REGIONS[f.region];

  q[`${date}.lte`] = today();
  if (/^\d{4}$/.test(f.year)) q[movie ? "primary_release_year" : "first_air_date_year"] = f.year;
  if (f.year === "Earlier") q[`${date}.lte`] = "2009-12-31";

  const narrow = drawn || f.region !== "All" || !!q.with_original_language;
  if (f.sort === "Newest") {
    q.sort_by = `${date}.desc`;
    q["vote_count.gte"] = "2";
  } else if (f.sort === "Top rated") {
    q.sort_by = "vote_average.desc";
    q["vote_count.gte"] = narrow ? "50" : movie ? "500" : "200";
  } else {
    q.sort_by = "popularity.desc";
    q["vote_count.gte"] = narrow ? "3" : "20";
  }
  return [{ path: movie ? "/discover/movie" : "/discover/tv", media: movie ? "movie" : "tv", q }];
}

/** Takes one from each list in turn, skipping repeats. */
export function mix<T extends { k: string }>(...lists: T[][]): T[] {
  const seen = new Set<string>(), out: T[] = [];
  for (let i = 0; i < Math.max(...lists.map((l) => l.length)); i++) {
    for (const l of lists) if (l[i] && !seen.has(l[i].k)) seen.add(l[i].k), out.push(l[i]);
  }
  return out;
}

/** The YouTube key of the trailer to show, or "". A full trailer beats a teaser, then the viewer's language, then English. */
export function trailer(all: Any[], lang: string): string {
  const own = lang.slice(0, 2);
  const score = (v: Any) => (v.type === "Trailer" ? 100 : 0) + (v.iso_639_1 === own ? 20 : v.iso_639_1 === "en" ? 10 : 0) + (v.official ? 5 : 0);
  return all.filter((v) => v.site === "YouTube" && /^[\w-]{11}$/.test(v.key) && (v.type === "Trailer" || v.type === "Teaser")).sort((a, b) => score(b) - score(a))[0]?.key ?? "";
}

const plain = (s: string) => s.toLowerCase().replace(/[\s·:：!！?？,，.。\-—~～《》]/g, "");
const PART = /\s*(第[一二三四五六七八九十\d]+[季部期].*|最终季.*|完结季.*|part\s*\d+.*|[ⅡⅢⅣⅤⅥ].*|[贰叁肆伍陆柒捌玖拾]|\d{1,2}(\s.*)?)$/i;

/** A Bangumi entry's names, without the season: it lists every season apart, TMDB keeps them together. */
export function names(x: Any): string[] {
  const all = [x.name_cn, x.name].filter(Boolean) as string[];
  return [...new Set(all.flatMap((n) => [n, n.replace(PART, "")]).map((n) => n.trim()).filter((n) => n.length > 1))];
}

/** The Chinese animated series among TMDB's [found] with exactly this name, so a drama or film of the same story is never taken for it. */
export const same = (name: string, found: Any[]) =>
  found.find((t) => t.poster_path && !t.adult && t.original_language === "zh" && t.genre_ids?.includes(16) && [t.name, t.original_name].some((n) => n && plain(n) === plain(name)));
