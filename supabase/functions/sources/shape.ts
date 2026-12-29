// Finds playable videos in the built-in Chinese VOD catalogues and torrent add-ons.

// deno-lint-ignore no-explicit-any
export type Any = any;

/** One macCMS catalogue. Order is the order ties go in. Ids match the app's settings. */
export type Provider = { id: string; name: string; base: string };
export const PROVIDERS: Provider[] = [
  { id: "hhzy", name: "Luxury", base: "https://hhzyapi.com/api.php/provide/vod/" },
  { id: "jszy", name: "Jisu", base: "https://jszyapi.com/api.php/provide/vod/" },
  { id: "lziapi", name: "Liangzi", base: "https://cj.lziapi.com/api.php/provide/vod/" },
  { id: "lzcaiji", name: "Liangzi 2", base: "https://cj.lzcaiji.com/api.php/provide/vod/" },
  { id: "ffzyapi", name: "Feifan", base: "https://cj.ffzyapi.com/api.php/provide/vod/" },
  { id: "guangsuapi", name: "Guangsu", base: "https://api.guangsuapi.com/api.php/provide/vod/" },
  { id: "hongniuzy2", name: "Hongniu", base: "https://www.hongniuzy2.com/api.php/provide/vod/" },
  { id: "zuidapi", name: "Zuida", base: "https://api.zuidapi.com/api.php/provide/vod/" },
  { id: "jinyingzy", name: "Jinying", base: "https://www.jinyingzy.com/api.php/provide/vod/" },
  { id: "bfzyapi", name: "BaoFeng", base: "https://bfzyapi.com/api.php/provide/vod/" },
  { id: "bdzy", name: "BDZY", base: "https://api.apibdzy.com/api.php/provide/vod/" },
  { id: "maoyanapi", name: "Maoyan", base: "https://api.maoyanapi.top/api.php/provide/vod/" },
  { id: "wujinapi", name: "Wujin", base: "https://api.wujinapi.cc/api.php/provide/vod/" },
];

/** Torrent catalogues that speak the Stremio add-on protocol. */
export type Addon = { name: string; base: string };
export const ADDONS: Addon[] = [
  { name: "Torrentio", base: "https://torrentio.strem.fun" },
  { name: "TorrentsDB", base: "https://torrentsdb.com" },
  { name: "Comet", base: "https://comet.feels.legal" },
];

/** What the app is looking for: one title, and the episode of it. */
export type Target = {
  name: string;
  orig: string;
  zh?: string;
  year: number;
  movie: boolean;
  anime: boolean;
  seasons: number;
  season?: number;
  n?: number;
  ep?: number;
};

export const clean = (s: string) => s.toLowerCase().replace(/[^a-z0-9\u4e00-\u9fff\uac00-\ud7af]/g, "");

/** Searches to try for a title, Chinese names first as the catalogues use them. */
export function vodQueries(name: string, orig: string, zh = ""): string[] {
  const out: string[] = [];
  for (const q of [orig, zh, name]) {
    const x = q.trim();
    if (x && !out.some((y) => y.toLowerCase() === x.toLowerCase())) out.push(x);
  }
  return out;
}

const CN: Record<string, number> = { 一: 1, 二: 2, 三: 3, 四: 4, 五: 5, 六: 6, 七: 7, 八: 8, 九: 9, 十: 10, 十一: 11, 十二: 12 };

/** The season a catalogue entry stands for, from its name or remarks. Null when it doesn't say. */
export function seasonOf(name: string, remarks = "", query = ""): number | null {
  const text = `${name} ${remarks}`;
  const cn = text.match(/第\s*([一二三四五六七八九十\d]+)\s*季/);
  if (cn) {
    const n = Number(cn[1]);
    if (Number.isFinite(n) && n > 0) return n;
    if (CN[cn[1]]) return CN[cn[1]];
  }
  const lat = text.match(/(?:^|[^A-Za-z])S(\d{1,2})(?!\d)/i) ?? text.match(/Season\s*(\d{1,2})/i);
  if (lat) return Number(lat[1]);
  // "庆余年2" is the second season when the show is 庆余年.
  const q = clean(query);
  if (q) {
    const m = clean(name).match(new RegExp(`^${q}(\\d)$`));
    if (m) return Number(m[1]);
  }
  return null;
}

/** A catalogue name without season, language or version words, for comparing titles. */
export function baseName(name: string): string {
  return clean(
    name
      .replace(/[（(【[][^）)】\]]*(国语|粤语|普通话|原声|中字|字幕|高清|蓝光|完整|未删减|加长|导演剪辑|抢先|版)[^）)】\]]*[）)】\]]/g, "")
      .replace(/第\s*[一二三四五六七八九十\d]+\s*季/g, "")
      .replace(/(?:^|[^A-Za-z])S\d{1,2}(?!\d)/gi, "")
      .replace(/Season\s*\d{1,2}/gi, "")
      .replace(/特别版|粤语|国语|普通话|原声|中字|中文字幕|完结|全集|正片|高清|蓝光/g, ""),
  );
}

const NOT_SERIES = new Set(["剧情", "喜剧", "悲剧", "闹剧"]);

/** What kind of entry a catalogue row is, using the words in its class. */
export function typeOf(raw: Any): { movie: boolean; series: boolean; drawn: boolean } {
  const text = `${raw.vod_class ?? ""} ${raw.vod_tag ?? ""}`;
  const tokens = text.split(/[,，/|\s]+/).filter(Boolean);
  const drawn = /(动漫|动画|国漫|日漫|番剧)/.test(text);
  const series = tokens.some((s) => s.endsWith("剧") && !NOT_SERIES.has(s)) || /(综艺|真人秀|脱口秀|连续剧|番剧)/.test(text);
  const movie = !series && (tokens.some((s) => s.endsWith("片") || s === "电影") || /电影/.test(text));
  return { movie, series, drawn };
}

/** How well a catalogue row fits the title. Below 35 means a different title. */
export function vodScore(raw: Any, t: Target, query: string): number {
  const name = `${raw.vod_name ?? ""}`;
  const base = baseName(name), q = clean(query);
  if (!base || !q) return -999;
  let score = 0;
  if (base === q) score += 50;
  else if (base.includes(q) || q.includes(base)) {
    // Extra words mean a different title, such as a spin-off or a documentary about it.
    score += 20 - Math.min(60, Math.abs(base.length - q.length) * 6);
  }
  // The subtitle often carries the other name (Chinese for a foreign film, or the reverse).
  const others = `${raw.vod_sub ?? ""}/${raw.vod_en ?? ""}`.split(/[/|]/).map((s) => clean(s)).filter(Boolean);
  if (others.some((s) => s === q)) score += 35;
  else if (others.some((s) => s.includes(q) || q.includes(s))) score += 20;
  // Nothing about the name matched, so a year or genre in common doesn't make it the title.
  if (score === 0) return -999;
  if (t.year > 0 && `${raw.vod_year ?? ""}`.trim() === `${t.year}`) score += 15;

  const kind = typeOf(raw);
  if (t.movie ? kind.series : kind.movie) score -= 60;
  else if (t.movie ? kind.movie : kind.series) score += 20;
  if (t.anime) score += kind.drawn ? 20 : -60;
  else if (kind.drawn) score -= 60;

  // Recaps and extras are not the title itself.
  const desc = `${name} ${raw.vod_sub ?? ""}`;
  if (/(解说|预告|花絮|片段|剪辑|混剪|速看|吐槽|幕后|制作特辑)/.test(desc)) score -= 100;
  if (/(特别版|番外|彩蛋|加长版|未删减)/.test(desc)) score -= 15;
  if (/(抢先|枪版|tc版)/.test(desc)) score -= 20;
  if (/粤语/.test(desc)) score -= 5;
  return score;
}

const urlOf = (part: string): string | null => {
  const at = part.lastIndexOf("$");
  if (at < 0) return null;
  const url = part.slice(at + 1).trim();
  return /^https?:\/\//i.test(url) ? url : null;
};

/** Video links inside vod_play_url, in episode order. Prefers the direct m3u8 list. */
export function linksOf(playUrl: string): string[] {
  if (!playUrl) return [];
  const groups = playUrl.split("$$$");
  const group = groups.find((g) => g.includes(".m3u8") && !g.includes("/share/")) ?? groups.find((g) => /\.(mp4|flv|mkv|m3u8)/i.test(g)) ?? groups[0] ?? "";
  // Web pages that wrap a player are not videos.
  return group
    .split("#")
    .map(urlOf)
    .filter((u): u is string => !!u && !(/\/(share|play)\/[A-Za-z0-9_-]+\/?(\?.*)?$/i.test(u) && !/\.(m3u8|mp4|flv|mkv)(\?|$)/i.test(u)));
}

export type Candidate = { score: number; source: string; order: number; title: string; links: string[]; season: number | null };

/** The rows that fit [t], best first. */
export function rankCandidates(rows: { raw: Any; source: string; order: number }[], t: Target): Candidate[] {
  const queries = vodQueries(t.name, t.orig, t.zh);
  const out: Candidate[] = [];
  for (const { raw, source, order } of rows) {
    let score = -999;
    for (const q of queries) score = Math.max(score, vodScore(raw, t, q));
    if (score < 35) continue;
    const title = `${raw.vod_name ?? ""}`;
    out.push({
      score,
      source,
      order,
      title,
      links: linksOf(`${raw.vod_play_url ?? ""}`),
      season: seasonOf(title, `${raw.vod_remarks ?? ""}`, t.orig || t.name),
    });
  }
  out.sort((a, b) => b.score - a.score || a.order - b.order);
  return out;
}

export type Hit = { url: string; source: string; title: string; score: number };

/** The link for the wanted episode among ranked candidates, or null. */
export function pickStream(cs: Candidate[], t: Target): Hit | null {
  for (const c of cs) {
    if (!c.links.length) continue;
    if (t.movie) return { url: c.links[0], source: c.source, title: c.title, score: c.score };
    const season = t.season ?? 1, n = t.n ?? 1, seq = t.ep ?? n;
    if (c.season != null && c.season !== season) continue;
    let url: string | undefined;
    if (c.season === season || (c.season == null && (season === 1 || t.seasons <= 1))) url = c.links[n - 1];
    else if (c.season == null) url = c.links[seq - 1]; // one list covering every season
    if (url) return { url, source: c.source, title: c.title, score: c.score };
  }
  return null;
}

export type Torrent = { infoHash: string; url: string | null; title: string; name: string; filename: string; fileIdx: number; quality: string; seeders: number; size: string; source: string };

const qualityRank: Record<string, number> = { "4K": 0, "1080p": 1, "720p": 2, "480p": 3, Unknown: 4 };

export function qualityOf(text: string): string {
  const s = text.toLowerCase();
  // A resolution in the name is more specific than words like "UHD BluRay" in a release name.
  if (/2160p/.test(s)) return "4K";
  if (/1080p/.test(s)) return "1080p";
  if (/720p/.test(s)) return "720p";
  if (/480p/.test(s)) return "480p";
  if (/(^|[^a-z0-9])(4k|uhd)([^a-z0-9]|$)/.test(s)) return "4K";
  return "Unknown";
}

/** The torrents an add-on lists for one title or episode. */
export function torrentsIn(body: Any, source: string): Torrent[] {
  const out: Torrent[] = [];
  for (const s of Array.isArray(body?.streams) ? body.streams : []) {
    if (!s || typeof s !== "object") continue;
    const title = `${s.title ?? s.description ?? ""}`.trim(), name = `${s.name ?? ""}`.trim(), filename = `${s.behaviorHints?.filename ?? ""}`.trim();
    const raw = `${s.url ?? ""}`.trim();
    const embeddedHash = raw.match(/^torrent:\/\/([a-f0-9]{40})(?:[/?#]|$)/i)?.[1]
      ?? (raw.startsWith("magnet:") ? raw.match(/[?&]xt=urn:btih:([a-f0-9]{40})(?:&|$)/i)?.[1] : undefined);
    const infoHash = (`${s.infoHash ?? ""}`.trim() || embeddedHash || "").toLowerCase();
    // Comet is used for discovery. Its informational links aren't videos.
    if (source === "Comet" && !/^[a-f0-9]{40}$/.test(infoHash)) continue;
    const url = source !== "Comet" && /^https?:\/\//i.test(raw) ? raw : null;
    if (!infoHash && !url) continue;
    const full = `${title} ${name} ${filename}`;
    const seed = title.match(/(?:👤|👥)\s*(\d+)/) ?? title.match(/seeders?:?\s*(\d+)/i) ?? full.match(/(?:👤|👥)\s*(\d+)/);
    const size = title.match(/💾\s*([\d.]+\s*[KMGT]i?B)/i) ?? title.match(/([\d.]+\s*[KMGT]i?B)/i);
    const idx = Number.isInteger(s.fileIdx) ? s.fileIdx : 0;
    out.push({
      infoHash,
      url,
      title,
      name,
      filename,
      fileIdx: Math.max(0, idx),
      quality: qualityOf(full),
      seeders: seed ? Number(seed[1]) : 0,
      size: size ? size[1].replace(/\s+/g, " ").trim() : "",
      source,
    });
  }
  return out;
}

const STOP = new Set(["the", "a", "an", "and", "of", "in", "to", "as", "on", "at", "for", "de", "la", "le", "el"]);
const wordsOf = (s: string): string[] => s.toLowerCase().match(/[a-z0-9]+|[\u4e00-\u9fff\uac00-\ud7af]+/g) ?? [];
const hasCjk = /[\u4e00-\u9fff\uac00-\ud7af]/;

/** Whether a file name names one of [titles], by its full name or by every meaningful word. */
function namesOneOf(file: string, titles: string[]): boolean {
  if (!file) return false;
  const have = new Set(wordsOf(file));
  for (const title of titles) {
    const t = title.trim();
    if (!t) continue;
    if (hasCjk.test(t)) {
      const a = clean(file), b = clean(t);
      if (b.length >= 3 && a.includes(b)) return true;
      continue;
    }
    const all = [...new Set(wordsOf(t))];
    const need = all.filter((w) => (w.length > 1 || /\d/.test(w)) && !STOP.has(w));
    const pick = need.length ? need : all;
    if (pick.length && pick.every((w) => have.has(w))) return true;
  }
  return false;
}

/** A torrent carrying several films, judged from a late file index or several years in its title. */
const isCollection = (s: Torrent) => {
  if (s.fileIdx >= 10) return true;
  const years = `${s.title} ${s.name}`.match(/(?<!\d)(?:19|20)\d{2}(?!\d)/g) ?? [];
  return new Set(years).size >= 2;
};

/** Removes repeats and puts single films before collections, then the highest quality and best shared. */
export function rankTorrents(all: Torrent[], titles: string[] = [], movie = false, year = 0): Torrent[] {
  // How well a file names the wanted film; 0 when it says nothing about it.
  const fit = (s: Torrent) => {
    if (!s.filename) return 0;
    let n = namesOneOf(s.filename, titles) ? 2 : 0;
    if (year > 0 && wordsOf(s.filename).includes(`${year}`)) n++;
    return n;
  };
  const best = new Map<string, Torrent>();
  for (const s of all) {
    const key = s.infoHash || s.url || "";
    if (!key) continue;
    const old = best.get(key);
    if (!old) {
      best.set(key, s);
      continue;
    }
    // Copies of one pack list a file per film: keep the copy that names the wanted one.
    const a = fit(s), b = fit(old);
    if (a !== b ? a > b : s.seeders > old.seeders || (s.url && !old.url)) best.set(key, s);
  }
  const pack = (s: Torrent) => (movie && isCollection(s) ? 1 : 0);
  return [...best.values()]
    .sort((a, b) =>
      pack(a) - pack(b) ||
      (movie && pack(a) ? fit(b) - fit(a) : 0) ||
      qualityRank[a.quality] - qualityRank[b.quality] ||
      b.seeders - a.seeders
    )
    .slice(0, 20);
}
