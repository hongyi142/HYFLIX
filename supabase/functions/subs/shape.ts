// Chooses among subtitle files. No network here, so it can be tested.
// deno-lint-ignore no-explicit-any
export type Any = any;
export type Tongue = "en" | "zh";

/** What is being watched. Movies have no season or episode. */
export type Want = { lang: Tongue; season?: number; episode?: number };

const SIMPLE = /chs|简|hans|zh-?cn|(^|[^a-z])(sc|gb)([^a-z]|$)/i, OLD = /cht|繁|hant|big5|zh-?(tw|hk)|(^|[^a-z])tc([^a-z]|$)/i;
const ENGLISH = /(^|[^a-z])en(g|glish)?([^a-z]|$)/i, OTHER = /(^|[^a-z])(chi|zho?|fre|fra|ger|deu|spa|ita|por|rus|ara|jpn|kor|dut|pol|tur)([^a-z]|$)/i;

const JAPANESE = /(^|[^a-z])(ja|jpn?|japanese)([^a-z]|$)|日文|日语|日語|日本/i;

/** Lower is better. */
function marks(name: string, lang: Tongue) {
  const odd = /forced|commentary|pinyin/i.test(name) ? 4 : 0;
  if (lang === "zh") return odd + (SIMPLE.test(name) ? 0 : OLD.test(name) ? 2 : ENGLISH.test(name) ? 3 : 1);
  return odd + (ENGLISH.test(name) ? 0 : SIMPLE.test(name) || OLD.test(name) || OTHER.test(name) ? 3 : 1) + (/sdh|(^|[^a-z])hi([^a-z]|$)/i.test(name) ? .5 : 0);
}

/** The offers that can fit, best first. */
export function ranked(all: Any[], w: Want): Any[] {
  const score = (x: Any) => {
    // A pack is listed under its first episode, with the last one in episode_end.
    const first = x.episode_from || x.episode || 0, last = Math.max(first, x.episode_end || 0);
    if (w.episode !== undefined) {
      // Without a season it is either the whole show or its only season.
      if (x.season ? x.season !== w.season : w.season !== 1) return null;
      if (first && (w.episode < first || w.episode > last)) return null;
    }
    // Some single episodes are listed as long ranges, but their names give them away.
    const other = w.episode !== undefined && isEpisode(`${x.release_name}.`, w) === false;
    return (w.episode !== undefined && !isExact(x, w) ? 10 : 0) + (other ? 20 : 0) + marks(x.release_name ?? "", w.lang) + (x.hi ? .5 : 0) + (x.language === "ZH_BG" ? 2 : 0);
  };
  return all.filter((x) => typeof x.url === "string" && x.url.startsWith("/subtitle/"))
    .map((x) => ({ x, s: score(x) })).filter((a): a is { x: Any; s: number } => a.s !== null)
    .sort((a, b) => a.s - b.s).map((a) => a.x);
}

/** The same for OpenSubtitles, which lists single episodes and gives each file a number. */
export function rankedOpen(all: Any[], w: Want): { id: number; name: string }[] {
  return all.map((x) => x.attributes ?? {})
    // Translated by machine, only the foreign lines, or split over several discs.
    .filter((a) => !a.machine_translated && !a.ai_translated && !a.foreign_parts_only && a.files?.length === 1 && Number.isInteger(a.files[0].file_id))
    .map((a) => ({ id: a.files[0].file_id, name: `${a.files[0].file_name ?? ""} ${a.language === "zh-TW" ? "big5" : ""}`, s: marks(a.release ?? "", w.lang) + (a.hearing_impaired ? .5 : 0) + (a.language === "zh-TW" ? 2 : 0) + (w.episode !== undefined && isEpisode(`${a.files[0].file_name}.`, w) === false ? 20 : 0) }))
    .sort((a, b) => a.s - b.s).map(({ id, name }) => ({ id, name }));
}

/** Whether an offer is for this one episode, not a pack. */
export const isExact = (x: Any, w: Want) => x.episode === w.episode && (x.episode_end || x.episode) === x.episode;

/** Whether a file name says it is this episode. Null when it names none. */
export function isEpisode(name: string, w: Want): boolean | null {
  const n = name.split("/").pop()!.replace(/\.[^.]+$/, "");
  const both = /(?<![a-z0-9])s(\d{1,2})[ ._-]*e(\d{1,4})(?!\d)|(?<!\d)(\d{1,2})x(\d{2,3})(?!\d)/i.exec(n);
  if (both) return Number(both[1] ?? both[3]) === w.season && Number(both[2] ?? both[4]) === w.episode;
  const one = /第\s*(\d{1,4})\s*[集话話]|(?<![a-z])ep?(?:isode)?[ ._]*(\d{1,4})(?!\d)| - (\d{1,4})(?=v\d|[ [(]|$)|^(\d{1,3})(?![\dp])/i.exec(n);
  return one ? Number(one[1] ?? one[2] ?? one[3] ?? one[4]) === w.episode : null;
}

/** The file to use from an archive. [exact] says the archive is for this episode only. */
export function fileIn(names: string[], w: Want, exact: boolean): string | null {
  let l = names.filter((n) => /\.(srt|ass|ssa|vtt|txt)$/i.test(n) && !n.startsWith("__MACOSX"));
  if (w.episode !== undefined) {
    const hits = l.filter((n) => isEpisode(n, w));
    // Unnumbered files are only safe when the archive holds nothing else.
    l = hits.length ? hits : exact ? l.filter((n) => isEpisode(n, w) === null) : [];
  }
  const score = (n: string) => marks(n, w.lang) + (JAPANESE.test(n.split("/").pop()!) ? 3 : 0);
  return l.sort((a, b) => score(a) - score(b))[0] ?? null;
}

/** The text and its kind, or null when it isn't a subtitle in this language. */
export function textOf(bytes: Uint8Array, name: string, lang: Tongue): { text: string; ext: string } | null {
  let text = "";
  if (bytes[0] === 0xff && bytes[1] === 0xfe) text = new TextDecoder("utf-16le").decode(bytes);
  else if (bytes[0] === 0xfe && bytes[1] === 0xff) text = new TextDecoder("utf-16be").decode(bytes);
  else {
    try {
      text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    } catch {
      text = new TextDecoder(lang === "en" ? "windows-1252" : OLD.test(name) ? "big5" : "gb18030").decode(bytes);
    }
  }
  const styled = /^\[Events\]/im.test(text);
  // Only what is said: styles and their names are always in Latin letters.
  const said = styled ? (text.match(/^Dialogue:.*$/gim) ?? []).map((l) => l.split(",").slice(9).join(",").replace(/\{[^}]*\}/g, "")).join("\n") : text.replace(/<[^>]*>/g, "");
  const count = (r: RegExp) => (said.match(r) ?? []).length, han = count(/\p{Script=Han}/gu), latin = count(/\p{Script=Latin}/gu);
  if (!styled && (text.match(/-->/g) ?? []).length < 5) return null;
  // Japanese has Han too, but far more kana. Chinese shown together with Japanese has more Han.
  if (lang === "zh" ? han < 50 || count(/[ぁ-ゖァ-ヺ]/g) > han : (count(/\p{L}/gu) - latin) * 4 > latin) return null;
  return { text, ext: styled ? "ass" : text.trimStart().startsWith("WEBVTT") ? "vtt" : "srt" };
}
