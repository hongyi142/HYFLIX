import { test } from "node:test";
import { audiosOf, cachedOf, directOf, hlsOf, isHash, isMagnet, itemOf, magnetHash, presignedOf, statusOf, torrentId, whyNot } from "./shape.ts";

const same = (a: unknown, b: unknown) => {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} is not ${JSON.stringify(b)}`);
};

test("takes only real magnet links", () => {
  const good = "magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=Film";
  same([isMagnet(good), isMagnet("https://x.test/a.torrent"), isMagnet("magnet:?dn=nothing"), isMagnet(`magnet:?xt=urn:btih:abc${"a".repeat(4000)}`)], [true, false, false, false]);
});

test("reads the hash out of a magnet link", () => {
  const hex = "0123456789abcdef0123456789abcdef01234567";
  same([magnetHash(`magnet:?xt=urn:btih:${hex.toUpperCase()}&dn=Film`), magnetHash("magnet:?xt=urn:btih:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"), magnetHash("https://x.test/a.torrent")], [hex, "0".repeat(40), ""]);
});

test("lists a file's sounds", () => {
  same(audiosOf({ success: true, data: { metadata: { audios: [{ index: 1, language: "rus", title: "Dub", default: true }, { index: 2, language: "kor" }] } } }), [{ lang: "rus", title: "Dub", main: true }, { lang: "kor", title: "", main: false }]);
  same([audiosOf(null), audiosOf({ data: {} })], [[], []]);
});

test("reads TorBox torrent ids, files and readiness", () => {
  same([torrentId({ torrent_id: 7 }), torrentId({ torrent_id: 0 }), torrentId(null), torrentId({ torrent_id: "x" })], [7, null, null, null]);
  same(
    itemOf({
      success: true,
      data: {
        download_finished: true,
        download_present: true,
        files: [{ id: 3, name: "Film/film.mkv", size: 10 }, { id: 4, name: "", size: 1 }, { id: 5, name: "Film/notes.txt" }],
      },
    }),
    { ready: true, files: [{ id: 3, name: "Film/film.mkv", size: 10 }, { id: 5, name: "Film/notes.txt", size: 0 }] },
  );
  same(itemOf({ success: true, data: [{ download_finished: false, download_present: true, files: [{ id: 1, name: "a.mkv", size: 2 }] }] }), { ready: false, files: [{ id: 1, name: "a.mkv", size: 2 }] });
  same(itemOf({ success: true, data: { download_finished: true, download_present: false, files: [] } })?.ready, false);
  same(itemOf({ success: true, data: null }), { ready: false, files: [] });
  same(itemOf({ success: false, data: null }), null);
});

test("reads stream and download links", () => {
  same(
    [hlsOf({ success: true, data: { hls_url: "https://stream.test/a.m3u8" } }), hlsOf({ success: false, data: { hls_url: "https://stream.test/a.m3u8" } }), hlsOf({ success: true, data: { hls_url: "ftp://x" } })],
    ["https://stream.test/a.m3u8", "", ""],
  );
  same(presignedOf({ success: true, data: { presigned_token: "tok" } }), "tok");
  same([directOf({ success: true, data: "https://cdn.test/3" }), directOf({ success: true, data: { url: "https://cdn.test/4" } }), directOf({ success: false, data: "https://cdn.test/3" })], ["https://cdn.test/3", "https://cdn.test/4", ""]);
});

test("reads cached hashes", () => {
  const a = "a".repeat(40), b = "b".repeat(40);
  same(cachedOf({ success: true, data: [{ hash: a }, { hash: b.toUpperCase() }, { hash: "nope" }] }), [a, b]);
  same(cachedOf({ success: true, data: { x: { hash: a }, y: { hash: a } } }), [a]);
  same(cachedOf({ success: false, data: [{ hash: a }] }), []);
  same([isHash(a), isHash(a.toUpperCase()), isHash("A".repeat(32)), isHash("1".repeat(32)), isHash("short")], [true, true, true, false, false]);
});

test("says why TorBox refused", () => {
  same(
    [
      whyNot(0, null),
      whyNot(401, { error: "BAD_TOKEN" }),
      whyNot(403, { error: "AUTH_ERROR" }),
      whyNot(403, null),
      whyNot(403, { error: "PLAN_RESTRICTED_FEATURE" }),
      whyNot(429, { error: "RATE_LIMIT_EXCEEDED" }),
      whyNot(400, { error: "BOZO_TORRENT" }),
    ],
    ["unreachable", "bad_key", "bad_key", "bad_key", "plan", "busy", "failed"],
  );
  same([statusOf("bad_key"), statusOf("plan"), statusOf("busy"), statusOf("failed"), statusOf("unreachable")], [401, 403, 429, 502, 502]);
});
