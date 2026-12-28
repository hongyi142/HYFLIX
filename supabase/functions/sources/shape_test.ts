import { test } from "node:test";
import { baseName, linksOf, pickStream, rankCandidates, rankTorrents, seasonOf, torrentsIn, typeOf, type Target, vodQueries, vodScore } from "./shape.ts";

const same = (a: unknown, b: unknown) => {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} is not ${JSON.stringify(b)}`);
};

const joy: Target = { name: "Joy of Life", orig: "庆余年", zh: "庆余年", year: 2019, movie: false, anime: false, seasons: 2 };

const row = (name: string, play: string, extra: Record<string, unknown> = {}) => ({
  vod_name: name,
  vod_year: "2019",
  vod_class: "剧情,古装,内地剧",
  vod_remarks: "已完结",
  vod_play_url: play,
  ...extra,
});

const shareAndM3u8 = (paths: string[]) =>
  paths.map((p, i) => `第${String(i + 1).padStart(2, "0")}集$https://play.hhuus.com/play/${p}`).join("#") +
  "$$$" +
  paths.map((p, i) => `第${String(i + 1).padStart(2, "0")}集$https://play.hhuus.com/play/${p}/index.m3u8`).join("#");

test("searches the original and Chinese names first", () => {
  same(vodQueries("Joy of Life", "庆余年", "庆余年"), ["庆余年", "Joy of Life"]);
  same(vodQueries("Interstellar", "", "星际穿越"), ["星际穿越", "Interstellar"]);
});

test("reads seasons from names and remarks", () => {
  same([seasonOf("庆余年 第二季"), seasonOf("庆余年第一季 特别版"), seasonOf("Show.S02E03"), seasonOf("Season 3"), seasonOf("庆余年2", "", "庆余年"), seasonOf("庆余年")], [2, 1, 2, 3, 2, null]);
  same([baseName("庆余年 第二季"), baseName("庆余年第二季粤语"), baseName("庆余年第一季 特别版"), baseName("星际穿越(原声版)")], ["庆余年", "庆余年", "庆余年", "星际穿越"]);
});

test("classifies movie, series and animation rows", () => {
  same(typeOf({ vod_class: "剧情,古装,内地剧" }), { movie: false, series: true, drawn: false });
  same(typeOf({ vod_class: "科幻片" }), { movie: true, series: false, drawn: false });
  same(typeOf({ vod_class: "动画片" }), { movie: true, series: false, drawn: true });
  same(typeOf({ vod_class: "国产动漫" }), { movie: false, series: false, drawn: true });
  same(typeOf({ vod_class: "喜剧,爱情" }), { movie: false, series: false, drawn: false });
});

test("episode links prefer the direct m3u8 list", () => {
  const play = "第01集$https://play.hhuus.com/play/a#第02集$https://play.hhuus.com/play/b$$$第01集$https://play.hhuus.com/play/a/index.m3u8#第02集$https://play.hhuus.com/play/b/index.m3u8";
  same(linksOf(play), ["https://play.hhuus.com/play/a/index.m3u8", "https://play.hhuus.com/play/b/index.m3u8"]);
  same(linksOf("正片$https://cdn.test/video.mp4"), ["https://cdn.test/video.mp4"]);
  same(linksOf("第01集$https://v.cdnlz28.com/share/abc#第02集$https://v.cdnlz28.com/share/def"), []);
});

test("picks the right episode across seasons and skips recaps", () => {
  const s1 = Array.from({ length: 46 }, (_, i) => `s1e${i + 1}`);
  const s2 = Array.from({ length: 36 }, (_, i) => `s2e${i + 1}`);
  const special = Array.from({ length: 24 }, (_, i) => `spe${i + 1}`);
  const bonus = Array.from({ length: 81 }, (_, i) => `bonus${i + 1}`);
  const rows = [
    { raw: row("庆余年 第二季", shareAndM3u8(s2), { vod_year: "2024", vod_sub: "庆余年2 / Joy of Life 2" }), source: "Luxury", order: 0 },
    { raw: row("庆余年之风起沧州", shareAndM3u8(bonus), { vod_year: "2024", vod_class: "古装仙侠" }), source: "Luxury", order: 0 },
    { raw: row("庆余年[电影解说]", "正片$https://cdn.test/recap.m3u8", { vod_class: "电影解说" }), source: "Liangzi", order: 2 },
    { raw: row("庆余年第一季 特别版", shareAndM3u8(special), { vod_remarks: "第25集" }), source: "Jisu", order: 1 },
    { raw: row("庆余年 第一季", shareAndM3u8(s1)), source: "Jisu", order: 1 },
  ];

  // Season 2, episode 12.
  const p2 = pickStream(rankCandidates(rows, { ...joy, seasons: 3, season: 2, n: 12, ep: 58 }), { ...joy, seasons: 3, season: 2, n: 12, ep: 58 });
  same(p2?.url, "https://play.hhuus.com/play/s2e12/index.m3u8");
  same(p2?.source, "Luxury");

  // Season 1, episode 30: the regular 46-episode entry, not the 24-episode special.
  const p1 = pickStream(rankCandidates(rows, { ...joy, seasons: 3, season: 1, n: 30, ep: 30 }), { ...joy, seasons: 3, season: 1, n: 30, ep: 30 });
  same(p1?.url, "https://play.hhuus.com/play/s1e30/index.m3u8");
  same(p1?.source, "Jisu");

  // A film: version tags are stripped, the documentary about it is not its video.
  const film: Target = { name: "Interstellar", orig: "", zh: "星际穿越", year: 2014, movie: true, anime: false, seasons: 1 };
  const movieRows = [
    { raw: row("《星际穿越》中的科学", "正片$https://cdn.test/science.m3u8", { vod_year: "2014", vod_class: "纪录片" }), source: "Luxury", order: 0 },
    { raw: row("星际穿越(原声版)", "正片$https://cdn.test/interstellar.m3u8", { vod_year: "2014", vod_class: "剧情,科幻,冒险,科幻片" }), source: "Jisu", order: 1 },
    { raw: row("星际穿越[电影解说]", "正片$https://cdn.test/recap.m3u8", { vod_year: "2014", vod_class: "剧情,科幻,冒险" }), source: "Liangzi", order: 2 },
  ];
  const rankedFilm = rankCandidates(movieRows, film);
  same(rankedFilm.map((c) => c.source), ["Jisu"]);
  same(pickStream(rankedFilm, film)?.url, "https://cdn.test/interstellar.m3u8");
  same((rankCandidates(movieRows, { ...joy, movie: true, orig: "庆余年" })[0]?.score ?? 0) < 35, true);

  // An animation does not match a live-action row and the reverse.
  const drawn = row("庆余年", "正片$https://cdn.test/a.m3u8", { vod_class: "国产动漫" });
  same(vodScore(drawn, { ...joy, anime: true }, "庆余年") > vodScore(drawn, { ...joy, anime: false }, "庆余年"), true);
});

test("reads torrent streams from Stremio add-ons", () => {
  const torrentio = torrentsIn({ streams: [
    { name: "Torrentio\n4k DV | HDR10+", title: "Interstellar 2014 2160p PROPER IMAX REMUX DV HDR10+ TrueHD 7.1 Atmos-jennaortegaUHD\n👤 268 💾 95.63 GB ⚙️ TorrentGalaxy", infoHash: "D8D05EBEC7303F05A7243986E8C7D0E201B0AC0D", fileIdx: 2, behaviorHints: { filename: "Interstellar.2014.2160p.mkv" } },
    { name: "Torrentio\n1080p", title: "Interstellar 2014 1080p BluRay\n👤 80 💾 8.2 GB", infoHash: "a".repeat(40) },
    { name: "Torrentio\n1080p DV | HDR", title: "Interstellar 2014 1080p UHD BluRay\n👤 10 💾 4.2 GB", infoHash: "e".repeat(40) },
    { name: "broken" },
  ] }, "Torrentio");
  same(torrentio.length, 3);
  same([torrentio[0].infoHash, torrentio[0].quality, torrentio[0].seeders, torrentio[0].size, torrentio[0].fileIdx, torrentio[0].filename], ["d8d05ebec7303f05a7243986e8c7d0e201b0ac0d", "4K", 268, "95.63 GB", 2, "Interstellar.2014.2160p.mkv"]);
  same(torrentio[2].quality, "1080p");

  const meteor = torrentsIn({ streams: [
    { name: "[P2P] Meteor\n2160p", description: "📄 Interstellar.2014.IMAX.2160p.mkv\n💾 74.35 GiB   👥 3 seeders", infoHash: "b".repeat(40) },
  ] }, "Meteor");
  same([meteor[0].quality, meteor[0].seeders, meteor[0].size, meteor[0].title.startsWith("📄")], ["4K", 3, "74.35 GiB", true]);

  const torrentsdb = torrentsIn({ streams: [
    { name: "TorrentsDB\n2160p", title: "Interstellar [2014 UHD BDRip 2160p HDR10]\n👤 256 💾 41.40 GB ⚙️ knaben", infoHash: "f".repeat(40), fileIdx: 0, behaviorHints: { filename: "Interstellar.2014.2160p.UHD.BDRip.HDR.x265.DD+5.1-VoX.mkv" } },
  ] }, "TorrentsDB");
  same([torrentsdb[0].quality, torrentsdb[0].seeders, torrentsdb[0].size, torrentsdb[0].source], ["4K", 256, "41.40 GB", "TorrentsDB"]);

  // Repeat hashes collapse to the best shared copy, and 4K comes before 1080p.
  const other = torrentsIn({ streams: [
    { title: "Interstellar 2160p\n👤 10", infoHash: "b".repeat(40) },
    { title: "Interstellar 720p\n👤 900", infoHash: "c".repeat(40) },
    { title: "Interstellar 1080p\n👤 100", infoHash: "d".repeat(40) },
  ] }, "Other");
  same(rankTorrents([...torrentio, ...meteor, ...other]).map((s) => [s.infoHash.slice(0, 4), s.quality, s.seeders]), [
    ["d8d0", "4K", 268],
    ["bbbb", "4K", 10],
    ["dddd", "1080p", 100],
    ["aaaa", "1080p", 80],
    ["eeee", "1080p", 10],
    ["cccc", "720p", 900],
  ]);
});

test("a film collection pack stays behind a single film and names the wanted file", () => {
  const pack = "a".repeat(40), single = "b".repeat(40);
  const rows = torrentsIn({ streams: [
    { name: "Torrentio\n4k", title: "Barbie as Rapunzel 2002 Swan Lake 2003 The Nutcracker 2001 The Princess and the Pauper 2004\n👤 13", infoHash: pack, fileIdx: 83, behaviorHints: { filename: "Barbie as Rapunzel 2002.Title3_1.mkv" } },
    { name: "Torrentio\n4k", title: "Barbie as Rapunzel 2002 Swan Lake 2003 The Nutcracker 2001 The Princess and the Pauper 2004\n👤 4", infoHash: pack, fileIdx: 84, behaviorHints: { filename: "Barbie in The Nutcracker 2001.Title1_834804230.mkv" } },
    { name: "Torrentio\n1080p", title: "Barbie in the Nutcracker 2001 1080p WEBRip\n👤 132 💾 1.47 GB", infoHash: single, fileIdx: 0, behaviorHints: { filename: "Barbie.In.The.Nutcracker.2001.1080p.WEBRip.mp4" } },
  ] }, "Torrentio");

  const ranked = rankTorrents(rows, ["Barbie in the Nutcracker", "芭比与胡桃夹子的梦幻之旅"], true, 2001);
  same(ranked.map((s) => [s.infoHash.slice(0, 4), s.filename]), [
    ["bbbb", "Barbie.In.The.Nutcracker.2001.1080p.WEBRip.mp4"],
    ["aaaa", "Barbie in The Nutcracker 2001.Title1_834804230.mkv"],
  ]);

  // With no film hint yet (Chinese UI title only), the pack copy still resolves by its own English name.
  const mermaidia = torrentsIn({ streams: [
    { name: "Torrentio\n4k", title: "Barbie Fairytopia 2004 Mermaidia 2006 Magic of the Rainbow 2006 4K 2160p\n👤 2", infoHash: "c".repeat(40), fileIdx: 172, behaviorHints: { filename: "Barbie Fairytopia 2004.Title3_1.mkv" } },
    { name: "Torrentio\n4k", title: "Barbie Fairytopia 2004 Mermaidia 2006 Magic of the Rainbow 2006 4K 2160p\n👤 2", infoHash: "c".repeat(40), fileIdx: 173, behaviorHints: { filename: "Barbie Fairytopia Mermaidia 2006.Title4_1.mkv" } },
  ] }, "Torrentio");
  same(rankTorrents(mermaidia, ["Barbie Fairytopia: Mermaidia"], true, 2006).map((s) => s.filename), ["Barbie Fairytopia Mermaidia 2006.Title4_1.mkv"]);

  // Without the movie flag the old quality-first order is unchanged.
  same(rankTorrents(rows).map((s) => s.infoHash.slice(0, 4)), ["aaaa", "bbbb"]);
});
