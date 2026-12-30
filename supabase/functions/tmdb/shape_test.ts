import { test } from "node:test";
import { good, item, mix, names, queries, same as match, soon, today, trailer } from "./shape.ts";

const same = (a: unknown, b: unknown) => {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} is not ${JSON.stringify(b)}`);
};
const f = { type: "All", genre: "All", region: "All", year: "All", sort: "Popular" };

test("kinds", () => {
  const kind = (x: object) => item({ id: 1, ...x }).kind;
  same(kind({ title: "a", genre_ids: [16], original_language: "ja" }), "movie");
  same(kind({ name: "a", genre_ids: [16], original_language: "ja" }), "anime");
  same(kind({ name: "a", genre_ids: [16], original_language: "zh" }), "donghua");
  same(kind({ name: "a", genre_ids: [18], original_language: "zh" }), "show");
});

test("filters", () => {
  same(queries(f).map((x) => x.media), ["movie", "tv"]);
  const [d] = queries({ ...f, type: "Donghua", genre: "Fantasy" });
  same([d.q.with_genres, d.q.with_original_language], ["16,10765", "zh"]);
  const [s] = queries({ ...f, type: "Shows", genre: "Romance", region: "South Korea", year: "Earlier" });
  same([s.q.with_keywords, s.q.with_origin_country, s.q["first_air_date.lte"]], ["9840", "KR", "2009-12-31"]);
});

test("lists", () => {
  same(mix([{ k: "a" }, { k: "b" }], [{ k: "b" }, { k: "c" }]).map((x) => x.k), ["a", "b", "c"]);
  same(!!good({ poster_path: "p", backdrop_path: "b", release_date: "2999-01-01" }), false);
});

test("lists what airs from yesterday on, soonest first", () => {
  const ep = (n: number, days: number | null) => ({ season_number: 1, episode_number: n, air_date: days === null ? null : today(days) });
  same(soon([ep(1, -9), ep(4, 7), ep(2, -1), ep(3, 0), ep(5, null)]).map((e) => e!.n), [2, 3, 4]);
});

test("trailers", () => {
  const v = (key: string, type: string, iso_639_1: string, official = true, site = "YouTube") => ({ key: key.repeat(11), type, iso_639_1, official, site });
  const all = [v("a", "Teaser", "zh"), v("b", "Trailer", "en", false), v("c", "Trailer", "en"), v("d", "Trailer", "zh"), v("e", "Clip", "en"), v("f", "Trailer", "en", true, "Vimeo")];
  same([trailer(all, "en-US")[0], trailer(all, "zh-CN")[0], trailer(all.slice(0, 1), "en-US")[0], trailer([v("e", "Clip", "en")], "en-US")], ["c", "d", "a", ""]);
});

test("finds a Bangumi series on TMDB, whatever its season", () => {
  same(names({ name: "时光代理人Ⅲ Part One", name_cn: "时光代理人 第三季 Part 1" }).includes("时光代理人"), true);
  same(names({ name: "牧神记 伍", name_cn: "牧神记5" }).includes("牧神记"), true);
  same(names({ name: "火旺", name_cn: "火旺" }), ["火旺"]);
  const t = { poster_path: "p", original_language: "zh", name: "雪中悍刀行" };
  same(match("雪中悍刀行", [{ ...t, id: 1, genre_ids: [18] }, { ...t, id: 2, genre_ids: [16] }])?.id, 2);
});
