// Plays MKV files in browsers that only open MP4, such as on iPhones and iPads. The picture and sound are moved
// into MP4 pieces while watching, without converting them. Other browsers open MKV, but not its other sounds and subtitles.
// Mediabunny (mediabunny.min.js, 1.66.8, MPL-2.0, github.com/Vanilagy/mediabunny) reads and writes the files.
const lowMemory = navigator.deviceMemory > 0 && navigator.deviceMemory <= 4;
const AHEAD = lowMemory ? 20 : 30, BEHIND = lowMemory ? 8 : 15, MB = 2 ** 20;
// How far pictures can be out of order. H.264 and HEVC allow 16.
const DEEP = 16;
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

const load = () => import("./mediabunny.min.js");
load().catch(() => {}); // Early, so it's here once there is a link.

/** Reads a file over one steady connection, as servers can take seconds to answer each new one. Null when it isn't an MKV. */
async function reach(url, signal) {
  const mkv = (x) => [0x1a, 0x45, 0xdf, 0xa3].every((y, i) => x[i] === y);
  if (url.startsWith("blob:")) {
    const blob = await (await fetch(url, { signal })).blob();
    const read = async (a, b) => new Uint8Array(await blob.slice(a, b).arrayBuffer());
    return mkv(await read(0, 4)) ? { size: blob.size, read, has: (a, b) => b <= blob.size, pass() {}, close() {} } : null;
  }
  const stop = new AbortController();
  signal.addEventListener("abort", () => stop.abort(), { once: true });
  // Otherwise Chrome holds a request back while another for the same file is open, for up to 20 seconds.
  const cache = "no-store";
  const r = await fetch(url, { cache, signal: stop.signal });
  const size = Number(r.headers.get("content-length"));
  const from = r.ok && size ? r.body.getReader() : null;
  const { value } = from ? await from.read() : {};
  if (!value || !mkv(value)) {
    stop.abort();
    if (!value) throw new Error("Can't read it");
    return null;
  }
  // Each run is a stretch kept in memory that can be read further.
  let runs = [{ start: 0, got: value.length, parts: [value], from, stop, wants: [], line: Promise.resolve() }], closed = false;
  const rest = (x) => {
    x.stop?.abort();
    x.from = null;
  };

  async function fill(x, end) {
    for (let tries = 0; x.got < end; ) {
      if (closed || x.passed) throw new Error("Closed");
      // A connection can go quiet without failing, and everything after it would wait.
      const quiet = setTimeout(() => x.stop.abort(), 15000);
      try {
        if (!x.from) {
          x.stop = new AbortController();
          const to = Math.min(size, Math.max(end, x.got + 32 * MB));
          const r = await fetch(url, { cache, headers: { Range: `bytes=${x.got}-${to - 1}` }, signal: x.stop.signal });
          if (r.status !== 206) throw new Error(`Asked for a piece, got ${r.status}`);
          x.from = r.body.getReader();
        }
        const { done, value } = await x.from.read();
        if (done) {
          x.from = null;
          continue;
        }
        x.parts.push(value);
        x.got += value.length;
        tries = 0;
        const keep = Math.min(x.got - (lowMemory ? 8 : 16) * MB, ...x.wants);
        while (x.start + x.parts[0].length <= keep) x.start += x.parts.shift().length;
      } catch (e) {
        x.from = null;
        if (closed || x.passed || tries === 4) throw e;
        await wait(500 * 2 ** tries++);
      } finally {
        clearTimeout(quiet);
      }
    }
  }

  const file = {
    size,
    // Reading starts a little early after a jump, as the picture before it is needed too.
    early: 0,
    has: (a, b) => runs.some((x) => a >= x.start && b <= x.got),
    /** Stops what is being read, for a place nobody wants any more. */
    pass() {
      for (const x of runs) {
        if (!x.wants.length) continue;
        x.passed = true;
        rest(x);
      }
      runs = runs.filter((x) => !x.passed);
    },
    async read(a, b, early = file.early) {
      let x = runs.find((x) => a >= x.start && a <= x.got + MB);
      if (!x) {
        for (const y of runs) if (!y.wants.length) rest(y);
        const start = Math.max(0, a - (a < size - 8 * MB ? early : 0));
        x = { start, got: start, parts: [], wants: [], line: Promise.resolve() };
        const idle = runs.find((y) => !y.wants.length);
        if (runs.length > 2 && idle) runs = runs.filter((y) => y !== idle);
        runs.push(x);
      }
      x.wants.push(a);
      try {
        if (b > x.got) await (x.line = x.line.catch(() => {}).then(() => fill(x, b)));
        const out = new Uint8Array(b - a);
        let at = x.start;
        for (const part of x.parts) {
          if (at >= b) break;
          if (at + part.length > a) out.set(part.subarray(Math.max(0, a - at), b - at), Math.max(0, at - a));
          at += part.length;
        }
        return out;
      } finally {
        x.wants.splice(x.wants.indexOf(a), 1);
      }
    },
    close() {
      closed = true;
      runs.forEach(rest);
      runs = [];
    },
  };
  return file;
}

// The library doesn't read the subtitles in an MKV, so that is done here. A file is boxes in boxes: id, size, content.
const number = (d, at, id) => {
  const long = Math.clz32(d[at]) - 23;
  let v = id ? d[at] : d[at] & (0xff >> long), open = !id && v === 0xff >> long;
  for (let i = 1; i < long; i++) {
    v = v * 256 + d[at + i];
    open &&= d[at + i] === 255;
  }
  return { v, long, open };
};
const inside = (d, at = 0, end = d.length) => {
  const out = [];
  while (at < end - 1) {
    const id = number(d, at, true), size = number(d, at + id.long);
    const start = at + id.long + size.long;
    if (id.long > 4 || size.open || !(size.long <= 8)) break;
    out.push({ id: id.v, at: start, d: d.subarray(start, Math.min(end, start + size.v)) });
    at = start + size.v;
  }
  return out;
};
const whole = (d) => d?.reduce((n, x) => n * 256 + x, 0);
const words = (d) => new TextDecoder().decode(d).replace(/\0+$/, "");

/** What an MKV says about its tracks, and how to find the lines of its subtitles. */
async function contents(file) {
  const next = async (at) => {
    const d = await file.read(at, Math.min(file.size, at + 12), 0), id = number(d, 0, true), size = number(d, id.long);
    return { id: id.v, start: at + id.long + size.long, end: size.open ? Infinity : at + id.long + size.long + size.v };
  };
  const base = (await next((await next(0)).end)).start;
  let scale = 1e6, cues = null;
  const tracks = [], places = [];
  for (let at = base; at < file.size - 12; ) {
    const x = await next(at);
    if (x.id === 0x1f43b675) {
      places.push([0, at]);
      break;
    }
    if (x.end > file.size) break;
    const read = async () => inside(await file.read(x.start, x.end));
    if (x.id === 0x114d9b74)
      for (const { d } of await read()) {
        const s = inside(d), of = (id) => whole(s.find((y) => y.id === id)?.d);
        if (of(0x53ab) === 0x1c53bb6b) cues = base + of(0x53ac);
      }
    if (x.id === 0x1549a966) scale = whole((await read()).find((y) => y.id === 0x2ad7b1)?.d) ?? scale;
    if (x.id === 0x1654ae6b)
      for (const t of await read()) {
        if (t.id !== 0xae) continue;
        const s = inside(t.d), of = (id) => s.find((y) => y.id === id)?.d;
        const pack = of(0x6d80), how = pack && inside(inside(pack)[0].d).find((y) => y.id === 0x5034)?.d, steps = how && inside(how);
        tracks.push({
          id: whole(of(0xd7)), kind: whole(of(0x83)), code: words(of(0x86)), lang: words(of(0x22b59d) ?? of(0x22b59c)) || "eng", title: words(of(0x536e)),
          main: whole(of(0x88)) !== 0, pack: steps && { way: whole(steps.find((y) => y.id === 0x4254)?.d) ?? 0, head: steps.find((y) => y.id === 0x4255)?.d },
        });
      }
    at = x.end;
  }
  if (cues) {
    const x = await next(cues);
    if (x.id === 0x1c53bb6b && x.end <= file.size)
      for (const { d } of inside(await file.read(x.start, x.end))) {
        const s = inside(d), spot = s.find((y) => y.id === 0xb7);
        if (spot) places.push([(whole(s.find((y) => y.id === 0xb3)?.d) * scale) / 1e9, base + whole(inside(spot.d).find((y) => y.id === 0xf1)?.d)]);
      }
  }
  const texts = tracks.filter((x) => x.kind === 17 && x.code.startsWith("S_TEXT/"));

  async function line(d, time, long, tell) {
    const id = number(d, 0), track = texts.find((x) => x.id === id.v);
    if (!track) return;
    const from = ((time + new DataView(d.buffer, d.byteOffset).getInt16(id.long)) * scale) / 1e9;
    let data = d.subarray(id.long + 3);
    if (track.pack?.way === 0) data = new Uint8Array(await new Response(new Blob([data]).stream().pipeThrough(new DecompressionStream("deflate"))).arrayBuffer());
    const text = (track.pack?.way === 3 ? words(track.pack.head) : "") + words(data);
    // Subtitles without an end stay for a while.
    tell(track.id, from, from + (long ? (long * scale) / 1e9 : 4), /ASS|SSA/.test(track.code), text);
  }

  return {
    tracks, texts,
    /** Tells every line from [t] on, up to [now] each time it is asked. Mostly that was read for the picture already.
     *  What isn't in memory any more is read again, as the library also keeps pieces of its own. */
    lines(t, tell) {
      // shortcut: a line that began before the place jumped to is missed.
      let at = places.reduce((best, x) => (x[0] <= t && x[0] >= best[0] ? x : best), places[0] ?? [0, file.size])[1];
      let busy = false;
      const more = async (now, live) => {
        const seen = places.reduce((best, x) => (x[0] <= now ? Math.max(best, x[1]) : best), 0);
        while (texts.length && live() && (at < seen || file.has(at, at + 12))) {
          const x = await next(at);
          if (x.end > file.size || !(at < seen || file.has(x.start, x.end))) return;
          if (x.id === 0x1f43b675) {
            let time = 0;
            for (const y of inside(await file.read(x.start, x.end, 0))) {
              if (y.id === 0xe7) time = whole(y.d);
              if (y.id === 0xa3) await line(y.d, time, 0, tell).catch(() => {});
              if (y.id !== 0xa0) continue;
              const s = inside(y.d), block = s.find((z) => z.id === 0xa1);
              if (block) await line(block.d, time, whole(s.find((z) => z.id === 0x9b)?.d), tell).catch(() => {});
            }
          }
          at = x.end;
        }
      };
      // The picture never waits for this. After a lost connection the next time asks again.
      return (now, live) => {
        if (busy) return;
        busy = true;
        more(now, live).catch(() => {}).finally(() => (busy = false));
      };
    },
  };
}

/** Null when it isn't an MKV. [at] is the address the video element can open, empty when this browser can't play what
 *  is inside. [from] is where to start, in percent. [tell] gets each line of the subtitles in the video. */
export async function repack(url, from, tell, signal) {
  const file = await reach(url, signal);
  if (!file) return null;
  let input, objectUrl, closed = false;
  const close = () => {
    if (closed) return;
    closed = true;
    signal.removeEventListener("abort", close);
    if (objectUrl) URL.revokeObjectURL(objectUrl);
    input?.dispose();
    file.close();
  };
  signal.addEventListener("abort", close, { once: true });
  if (signal.aborted) {
    close();
    return null;
  }
  try {
    // iPhones only have the managed kind.
    const Media = self.ManagedMediaSource ?? self.MediaSource;
    const [mb, inner] = await Promise.all([load(), contents(file)]);
    if (closed) return null;
    input = new mb.Input({ source: new mb.CustomSource({ getSize: () => file.size, read: file.read, maxCacheSize: (lowMemory ? 12 : 32) * MB }), formats: [mb.MATROSKA] });
    const video = await input.getPrimaryVideoTrack();
    // Written as hvc1 whatever the file says, the only kind Apple plays.
    const code = (await video?.getCodecParameterString())?.replace(/^hev1/, "hvc1");
    const kind = (...codes) => `video/mp4; codecs="${codes.join(",")}"`;
    if (!Media || !code || !Media.isTypeSupported(kind(code))) {
      close();
      return { at: "" };
    }
    const sounds = [];
    for (const x of await input.getAudioTracks()) {
      const c = await x.getCodecParameterString().catch(() => null), about = inner.tracks.find((y) => y.id === x.id);
      if (c && about && Media.isTypeSupported(kind(code, c))) sounds.push({ ...about, track: x, type: kind(code, c) });
    }
    const length = (await input.getDurationFromMetadata()) ?? (await input.computeDuration());
    file.early = 4 * MB;

    if (closed) return null;
    const media = new Media(), at = URL.createObjectURL(media);
    objectUrl = at;
    const players = () => Object.values(self["$com.alexmercerind.media_kit.instances"] ?? {});
    // Without this Safari keeps the managed kind closed.
    for (const x of players()) x.disableRemotePlayback = true;
    // Without a sound this browser knows, the picture still plays, as it does when a browser opens the file itself.
    const chosen = { sound: sounds.find((x) => x.main) ?? sounds[0], changed: () => {} };
    media.addEventListener("sourceopen", () => {
      if (closed) return;
      URL.revokeObjectURL(at);
      objectUrl = null;
      const el = players().find((x) => x.src === at);
      if (el) feed(mb, el, media, { file, video, chosen, plain: kind(code), length, at: (length * from) / 100, inner, tell }).finally(close);
    }, { once: true });
    const about = (l) => l.map(({ id, lang, title, main }) => ({ id: `${id}`, lang, title, main }));
    return {
      at, close,
      tracks: JSON.stringify({ audios: about(sounds), subs: about(inner.texts) }),
      hear(id) {
        const to = sounds.find((x) => `${x.id}` === id);
        if (!to || to === chosen.sound) return;
        chosen.sound = to;
        chosen.changed();
      },
    };
  } catch (e) {
    close();
    throw e;
  }
}

/** The start of an MP4 with these tracks, and how many steps each counts in a second. */
async function opening(mb, video, p, audio, s) {
  const parts = [];
  const keep = (x) => parts.push(x.slice());
  const out = new mb.Output({ format: new mb.Mp4OutputFormat({ fastStart: "fragmented", onFtyp: keep, onMoov: keep }), target: new mb.BufferTarget() });
  const see = new mb.EncodedVideoPacketSource(video.codec), hear = audio && new mb.EncodedAudioPacketSource(audio.codec);
  out.addVideoTrack(see);
  if (hear) out.addAudioTrack(hear);
  await out.start();
  await see.add(p.clone({ timestamp: 0 }), { decoderConfig: await video.getDecoderConfig() });
  if (hear) await hear.add(s.clone({ timestamp: 0 }), { decoderConfig: await audio.getDecoderConfig() });
  await out.finalize();
  const data = new Uint8Array(await new Blob(parts).arrayBuffer()), view = new DataView(data.buffer), scales = [];
  const walk = (at, end) => {
    while (at < end) {
      const size = view.getUint32(at), name = String.fromCharCode(...data.subarray(at + 4, at + 8));
      if (["moov", "trak", "mdia"].includes(name)) walk(at + 8, at + size);
      if (name === "mdhd") scales.push(view.getUint32(at + (data[at + 8] ? 28 : 20)));
      at += size;
    }
  };
  walk(0, data.length);
  return { data, scales };
}

const box = (name, ...parts) => {
  const size = parts.reduce((n, x) => n + x.length, 8), out = new Uint8Array(size);
  out.set(u32(size));
  for (let i = 0; i < 4; i++) out[4 + i] = name.charCodeAt(i);
  let at = 8;
  for (const x of parts) {
    out.set(x, at);
    at += x.length;
  }
  return out;
};
const u32 = (...x) => {
  const out = new Uint8Array(x.length * 4), view = new DataView(out.buffer);
  x.forEach((v, i) => view.setUint32(i * 4, v));
  return out;
};

/** One playable piece of MP4. The library only writes whole scenes, which take long to arrive. */
function fragment(count, scales, tracks) {
  const build = (offset) => {
    const parts = [];
    tracks.forEach(({ list, end }, i) => {
      if (!list.length) return;
      const steps = (t) => Math.round(t * scales[i]);
      const last = list[list.length - 1], start = steps(list[0].at);
      const rows = list.flatMap(({ p, at }, k) => {
        const until = steps(list[k + 1]?.at ?? end ?? last.at + last.p.duration);
        return [until - steps(at), p.data.length, i || p.type === "key" ? 0x02000000 : 0x01010000, steps(p.timestamp) - steps(at)];
      });
      parts.push(box("traf",
        box("tfhd", u32(0x020000, i + 1)),
        box("tfdt", u32(0x01000000, Math.floor(start / 2 ** 32), start)),
        box("trun", u32(0x01000f01, list.length, offset, ...rows))));
      offset += list.reduce((n, x) => n + x.p.data.length, 0);
    });
    return box("moof", box("mfhd", u32(0, count)), ...parts);
  };
  const moof = build(build(0).length + 8);
  const data = box("mdat", ...tracks.flatMap((x) => x.list.map((y) => y.p.data)));
  const out = new Uint8Array(moof.length + data.length);
  out.set(moof);
  out.set(data, moof.length);
  return out;
}

/** Keeps the video element supplied around where it is, until it moves on to another video. */
async function feed(mb, el, media, { file, video, chosen, plain, length, at, inner, tell }) {
  const buffer = media.addSourceBuffer(chosen.sound?.type ?? plain);
  media.duration = length;
  if (at > 1) el.currentTime = at;
  const pictures = new mb.EncodedPacketSink(video);
  // Each jump starts a new run. An older one stops at its next step.
  let setup, keys = [], run = 0, from = 0, upTo = 0, closed = false, wake = () => {}, finding = Promise.resolve(), played = false, fails = 0, failedAt = 0;
  const live = (n) => !closed && n === run;
  const has = (t) => {
    for (let i = 0; i < buffer.buffered.length; i++) if (t >= buffer.buffered.start(i) - 0.1 && t < buffer.buffered.end(i) - 0.1) return true;
    return false;
  };
  const settled = () => new Promise((r) => (closed || !buffer.updating ? r() : buffer.addEventListener("updateend", r, { once: true })));
  const drop = async (a, b) => {
    await settled();
    if (closed || !(b > a)) return;
    buffer.remove(a, b);
    await settled();
  };
  // Browsers remove on to the next key picture, which can take the one on screen too. So stop at one already watched.
  const free = (t) => {
    const index = keys.findLastIndex((x) => x <= t);
    if (index < 0) return;
    keys.splice(0, index);
    return drop(0, keys[0]);
  };

  async function push(n, data) {
    for (;;) {
      await settled();
      if (!live(n)) return;
      try {
        buffer.appendBuffer(data);
        await settled();
        break;
      } catch (e) {
        if (e.name !== "QuotaExceededError") throw e;
        // Full: let go of what was watched, and wait for more of it.
        await free(el.currentTime - 3);
        await wait(500);
      }
    }
    // Some files start a moment after 0, which Safari would wait for.
    const start = live(n) && buffer.buffered.length ? buffer.buffered.start(0) : 0;
    if (el.currentTime < start && start - el.currentTime < 1) el.currentTime = start + 0.01;
  }

  // Each look downloads a few megabytes. One at a time, so quick jumps don't pile up: those passed by are left out.
  const find = (n, t) => (finding = finding.catch(() => {}).then(async () => (live(n) ? (await pictures.getKeyPacket(t)) ?? (await pictures.getFirstKeyPacket()) : null)));

  async function play(n, t) {
    await settled();
    if (!live(n)) return;
    if (media.readyState === "open") buffer.abort();
    await drop(0, Infinity);
    if (!live(n)) return;
    keys = [];
    let p = await find(n, t);
    if (!p || !live(n)) return;
    from = Math.min(from, p.timestamp);
    const audio = chosen.sound?.track, sounds = audio && new mb.EncodedPacketSink(audio), lines = inner.lines(p.timestamp, tell);
    const first = p.timestamp;
    let s = sounds && ((await sounds.getPacket(first)) ?? (await sounds.getFirstPacket()));
    if (!setup || setup.audio !== audio) setup = { audio, ...(await opening(mb, video, p, audio, s)) };
    if (!live(n)) return;
    buffer.changeType(chosen.sound?.type ?? plain);
    await push(n, setup.data);
    // Pictures are stored in the order they are decoded, not shown. Sorting a few ahead gives each its decode time.
    const queue = [], times = [];
    let see = [], next = null, number = 0, long = 0.5;
    const cut = async (end) => {
      const hear = [];
      for (; s && s.timestamp < end && live(n); s = await sounds.getNextPacket(s)) if (s.timestamp >= 0) hear.push({ p: s, at: s.timestamp });
      if (!live(n) || !(see.length || hear.length)) return;
      await push(n, fragment(++number, setup.scales, [{ list: see, end }, { list: hear }]));
      if (!live(n)) return;
      if (buffer.buffered.length && el.currentTime - BEHIND > buffer.buffered.start(0) + 5) {
        await free(el.currentTime - BEHIND);
      }
      played = true;
      see = [];
      long = 1;
      lines(Math.min(end, length), () => live(n));
    };
    const ready = async () => {
      next = { p: queue.shift(), at: times.shift() };
      if (see.length && next.at - see[0].at >= long) await cut(next.at);
      see.push(next);
    };
    for (; p && live(n); p = await pictures.getNextPacket(p)) {
      while (live(n) && p.timestamp > el.currentTime + AHEAD) {
        if (buffer.buffered.length && el.currentTime - BEHIND > buffer.buffered.start(0) + 5) await free(el.currentTime - BEHIND);
        await Promise.race([wait(1000), new Promise((r) => (wake = r))]);
      }
      // These need pictures from before the start.
      if (p.timestamp < first) continue;
      queue.push(p);
      if (p.type === "key" && live(n)) keys.push(p.timestamp);
      let i = times.length;
      while (i && times[i - 1] > p.timestamp) i--;
      times.splice(i, 0, p.timestamp);
      upTo = Math.max(upTo, p.timestamp);
      if (queue.length > DEEP) await ready();
    }
    while (queue.length && live(n)) await ready();
    if (next) await cut(next.at + (next.p.duration || 0.04));
    await cut(Infinity);
    lines(length, () => live(n));
    await settled();
    if (live(n) && media.readyState === "open") media.endOfStream();
  }

  const start = (t) => {
    const n = ++run;
    file.pass();
    // The player rounds the place it asks for.
    from = t - 1;
    upTo = t;
    wake();
    play(n, t).catch(async (e) => {
      if (!live(n)) return;
      console.warn("mkv", e);
      // Once it has played, a lost connection is no reason to give up: stay here and ask again, for about a minute.
      if (Math.abs(el.currentTime - failedAt) > 5) fails = 0;
      failedAt = el.currentTime;
      if (played && !el.error && e.name !== "InputDisposedError" && fails++ < 6) {
        do await wait(1000);
        while (live(n) && has(el.currentTime + 1));
        if (live(n)) start(el.currentTime);
        return;
      }
      await settled();
      // Reported by the video element, so the player says it.
      if (live(n) && media.readyState === "open") media.endOfStream(media.readyState === "open" && el.readyState > 0 ? "network" : "decode");
    });
  };
  // Not there yet, and not about to be: start again from here.
  const stuck = () => {
    const t = el.currentTime;
    if (!closed && !has(t) && (t < from || t > upTo + 5 || (upTo > t + 5 && !el.seeking))) start(t);
  };
  const seek = () => {
    wake();
    const t = el.currentTime;
    if (!closed && !has(t) && (t < from || t > upTo + 5 || buffer.buffered.length)) start(t);
  };
  el.addEventListener("seeking", seek);
  el.addEventListener("waiting", stuck);
  chosen.changed = () => start(el.currentTime);
  start(at > 1 ? at : 0);
  await new Promise((r) => media.addEventListener("sourceclose", r, { once: true }));
  closed = true;
  wake();
  el.removeEventListener("seeking", seek);
  el.removeEventListener("waiting", stuck);
}
