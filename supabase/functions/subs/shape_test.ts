import { test } from "node:test";
import { fileIn, isEpisode, ranked, rankedOpen, textOf } from "./shape.ts";

const same = (a: unknown, b: unknown) => {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} is not ${JSON.stringify(b)}`);
};
const tv = { lang: "en" as const, season: 2, episode: 3 };

test("finds the episode in a season pack", () => {
  same(fileIn(["01 Seven.en.srt", "02 Grilled.en.srt", "03 Bee.en.srt"], tv, false), "03 Bee.en.srt");
  same(fileIn(["Show.S01E03.srt", "Show.S02E03.srt"], tv, false), "Show.S02E03.srt");
  same(fileIn(["one.srt", "two.srt"], tv, false), null);
  same(fileIn(["one.srt"], tv, true), "one.srt");
  same(isEpisode("1080p.srt", { ...tv, episode: 108 }), null);
});

test("prefers Simplified, and the exact episode before a season pack", () => {
  same(fileIn(["a.eng.srt", "a.cht.srt", "a.chs.srt"], { lang: "zh" }, false), "a.chs.srt");
  const x = (id: string, episode: number | null, season = 2) => ({ url: `/subtitle/${id}`, episode, season, release_name: "" });
  same(ranked([x("pack", null), x("other", 4), x("mine", 3), x("old", 3, 1)], tv).map((a) => a.url), ["/subtitle/mine", "/subtitle/pack"]);
});

test("finds packs filed under their first episode or without a season", () => {
  const x = (id: string, episode: number | null, episode_end: number, season = 2, release_name = "") => ({ url: `/subtitle/${id}`, episode, episode_from: episode, episode_end, season, release_name });
  const got = (w: Parameters<typeof ranked>[1], ...l: unknown[]) => ranked(l, w).map((a) => a.url);
  same(got(tv, x("all", 1, 9), x("later", 4, 9), x("odd", 1, 30, 2, "Show.S02E30.WEB"), x("mine", 3, 3)), ["/subtitle/mine", "/subtitle/all", "/subtitle/odd"]);
  same(got({ ...tv, season: 1 }, x("show", 1, 50, 0)), ["/subtitle/show"]);
  same(got(tv, x("show", 1, 50, 0)), []);
});

test("leaves out machine translations and prefers Simplified", () => {
  const x = (file_id: number, language: string, more = {}) => ({ attributes: { language, release: "Show", files: [{ file_id, file_name: "Show S02E03" }], ...more } });
  same(rankedOpen([x(1, "zh-TW"), x(2, "zh-CN", { ai_translated: true }), x(3, "zh-CN")], { ...tv, lang: "zh" }).map((a) => a.id), [3, 1]);
});

test("reads old Chinese encodings and refuses what isn't a subtitle", () => {
  const line = new Uint8Array([0xc4, 0xe3, 0xba, 0xc3]), time = new TextEncoder().encode("\n00:00:01,000 --> 00:00:02,000\n");
  const file = new Uint8Array(Array.from({ length: 30 }, () => [...time, ...line]).flat());
  same(textOf(file, "a.srt", "zh")?.text.includes("你好"), true);
  same(textOf(new TextEncoder().encode("<html>"), "a.txt", "en"), null);
  // Japanese is neither, however it was filed.
  const srt = (line: string) => new TextEncoder().encode(Array.from({ length: 20 }, (_, i) => `${i + 1}\n00:00:0${i % 10},000 --> 00:00:09,000\n${line}\n`).join("\n"));
  const ass = (line: string) => new TextEncoder().encode(`[V4+ Styles]\n${"Style: Default,Arial Unicode\n".repeat(20)}[Events]\n${`Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\an8}${line}\n`.repeat(20)}`);
  for (const f of [srt, ass]) {
    same([textOf(f("私はあなたを待っていました"), "a.srt", "zh"), textOf(f("私はあなたを待っていました"), "a.srt", "en")], [null, null]);
    same([!!textOf(f("我一直在等你回来"), "a", "zh"), !!textOf(f("I was waiting for you"), "a", "en"), !!textOf(f("我一直在等你回来吃饭\\N待っていました"), "a", "zh")], [true, true, true]);
  }
  same(fileIn(["a.ja.srt", "a.srt"], { lang: "zh" }, true), "a.srt");
});
