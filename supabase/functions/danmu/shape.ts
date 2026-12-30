// deno-lint-ignore no-explicit-any
export type Any = any;
/** When it appears in seconds, its colour, and what it says. */
export type Line = [number, number, string];

/** danmu_api finds a video by its file name. Marks that end a name there are left out, and Ⅱ is a 2. */
export const fileName = (name: string, year: string, season?: number, episode?: number) => {
  const two = (n: number) => String(n).padStart(2, "0"), clean = name.replace(/[Ⅰ-Ⅹ]/g, (c) => String(c.charCodeAt(0) - 0x215f)).replace(/[\\/@.\s]+/g, " ").trim();
  return clean + (year ? ` (${year})` : "") + (episode === undefined ? "" : ` S${two(season!)}E${two(episode)}`);
};

/** What to look for, best first, from what TMDB says about a title. Later seasons go by their own year, or the first one's
 *  comments turn up. Some are shows of their own there, such as 斗破苍穹年番. */
export function tries(t: Any, season?: number, episode?: number): string[] {
  const year = (d?: string) => (d ?? "").slice(0, 4), name = t.title ?? t.name ?? "";
  if (episode === undefined) return [fileName(name, year(t.release_date))];
  const s = season! > 1 ? t.seasons?.find((x: Any) => x.season_number === season) : null, own = (s?.name ?? "").replace(name, "").trim();
  const from = year(s?.air_date) || year(t.first_air_date);
  return [fileName(name, from, season, episode), ...(own && !/^(第.+季|season \d+)$/i.test(own) ? [fileName(`${name} ${own}`, from, 1, episode)] : [])];
}

/** In order, without empty or endless ones. Of too many, evenly spread ones stay. */
export function lines(all: Any[], max = 4000): Line[] {
  const l = all.flatMap((x): Line[] => {
    const [at, , colour] = String(x.p ?? "").split(",").map(Number), text = String(x.m ?? "").replace(/\s*(♡|❤|♥)\uFE0F?\s*\d+\S*\s*$/u, "").replace(/\uFE0F(?=\s*$)/, "").replace(/\s+/g, " ").trim();
    return at >= 0 && text && text.length <= 60 ? [[at, colour >= 0 && colour <= 0xffffff ? colour : 0xffffff, text]] : [];
  }).sort((a, b) => a[0] - b[0]);
  return l.length <= max ? l : Array.from({ length: max }, (_, i) => l[Math.floor((i * l.length) / max)]);
}
