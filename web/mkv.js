// Plays MKV files in browsers that only open MP4, such as on iPhones and iPads. The picture and sound are moved
// into MP4 pieces while watching, without converting them. engine.dart asks for this once a video didn't open.
// Mediabunny (mediabunny.min.js, 1.66.8, MPL-2.0, github.com/Vanilagy/mediabunny) reads and writes the files.
const AHEAD = 30, BEHIND = 15;
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

async function piece(url, start, end) {
  for (let i = 0; ; i++) {
    try {
      const r = await fetch(url, { headers: { Range: `bytes=${start}-${end - 1}` } });
      if (r.status !== 206) throw new Error(`Asked for a piece, got ${r.status}`);
      return new Uint8Array(await r.arrayBuffer());
    } catch (e) {
      if (i === 3) throw e;
      await wait(500 * 2 ** i);
    }
  }
}

async function sizeOf(url) {
  const stop = new AbortController();
  const r = await fetch(url, { signal: stop.signal });
  const n = Number(r.headers.get("content-length"));
  stop.abort();
  if (!r.ok || !n) throw new Error("No size");
  return n;
}

/** An address the video element can open, "" when this browser can't play what is inside, null when it isn't an MKV. */
export async function repack(url) {
  const blob = url.startsWith("blob:") ? await (await fetch(url)).blob() : null;
  const head = blob ? new Uint8Array(await blob.slice(0, 4).arrayBuffer()) : await piece(url, 0, 4);
  if (![0x1a, 0x45, 0xdf, 0xa3].every((x, i) => head[i] === x)) return null;
  // iPhones only have the managed kind.
  const Media = self.ManagedMediaSource ?? self.MediaSource;
  if (!Media) return "";

  const mb = await import("./mediabunny.min.js");
  const source = blob
    ? new mb.BlobSource(blob)
    : new mb.CustomSource({ getSize: () => sizeOf(url), read: (a, b) => piece(url, a, b), prefetchProfile: "network", maxCacheSize: 32 * 2 ** 20 });
  const input = new mb.Input({ source, formats: [mb.MATROSKA] });
  const video = await input.getPrimaryVideoTrack();
  // Written as hvc1 whatever the file says, the only kind Apple plays.
  const code = (await video?.getCodecParameterString())?.replace(/^hev1/, "hvc1");
  const plays = (...codes) => codes.every(Boolean) && Media.isTypeSupported(`video/mp4; codecs="${codes.join(",")}"`);
  // The file's own first choice, or another sound this browser knows.
  const first = await input.getPrimaryAudioTrack();
  const sounds = first ? [first, ...(await input.getAudioTracks()).filter((x) => x.id !== first.id)] : [];
  let audio = null, sound = "";
  for (const x of sounds) {
    const c = await x.getCodecParameterString();
    if (!plays(code, c)) continue;
    audio = x;
    sound = c;
    break;
  }
  if (sounds.length ? !audio : !plays(code)) {
    input.dispose();
    return "";
  }
  const length = (await input.getDurationFromMetadata()) ?? (await input.computeDuration());

  const media = new Media(), at = URL.createObjectURL(media);
  const players = () => Object.values(self["$com.alexmercerind.media_kit.instances"] ?? {});
  // Without this Safari keeps the managed kind closed.
  for (const x of players()) x.disableRemotePlayback = true;
  media.addEventListener("sourceopen", () => {
    URL.revokeObjectURL(at);
    const el = players().find((x) => x.src === at);
    if (el) feed(mb, el, media, { video, audio, type: `video/mp4; codecs="${[code, sound].filter(Boolean).join(",")}"`, length }).finally(() => input.dispose());
  }, { once: true });
  return at;
}

/** Keeps the video element supplied around where it is, until it moves on to another video. */
async function feed(mb, el, media, { video, audio, type, length }) {
  const buffer = media.addSourceBuffer(type);
  media.duration = length;
  const pictures = new mb.EncodedPacketSink(video), sounds = audio && new mb.EncodedPacketSink(audio);
  const setups = [{ decoderConfig: await video.getDecoderConfig() }, audio && { decoderConfig: await audio.getDecoderConfig() }];
  // Each jump starts a new run. An older one stops at its next step.
  let run = 0, from = 0, upTo = 0, closed = false, wake = () => {};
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
        await drop(0, el.currentTime - 3);
        await wait(500);
      }
    }
    // Some files start a moment after 0, which Safari would wait for.
    const start = live(n) && buffer.buffered.length ? buffer.buffered.start(0) : 0;
    if (el.currentTime < start && start - el.currentTime < 1) el.currentTime = start + 0.01;
  }

  async function play(n, t) {
    await settled();
    if (!live(n)) return;
    if (media.readyState === "open") buffer.abort();
    await drop(0, Infinity);
    let p = (await pictures.getKeyPacket(t)) ?? (await pictures.getFirstKeyPacket());
    if (!p || !live(n)) return;
    from = Math.min(t, p.timestamp);
    const out = new mb.Output({
      format: new mb.Mp4OutputFormat({ fastStart: "fragmented", minimumFragmentDuration: 1 }),
      target: new mb.AppendOnlyStreamTarget(new WritableStream({ write: (x) => push(n, x) })),
    });
    const see = new mb.EncodedVideoPacketSource(video.codec), hear = audio && new mb.EncodedAudioPacketSource(audio.codec);
    out.addVideoTrack(see);
    if (hear) out.addAudioTrack(hear);
    try {
      await out.start();
      let s = sounds && ((await sounds.getPacket(p.timestamp)) ?? (await sounds.getFirstPacket()));
      let [seen, heard] = setups;
      const heardTo = async (t) => {
        for (; s && s.timestamp <= t && live(n); s = await sounds.getNextPacket(s)) {
          await hear.add(s, heard);
          heard = undefined;
        }
      };
      for (; p && live(n); p = await pictures.getNextPacket(p)) {
        while (live(n) && p.timestamp > el.currentTime + AHEAD) {
          if (buffer.buffered.length && el.currentTime - BEHIND > buffer.buffered.start(0) + 5) await drop(0, el.currentTime - BEHIND);
          await Promise.race([wait(1000), new Promise((r) => (wake = r))]);
        }
        await see.add(p, seen);
        seen = undefined;
        upTo = Math.max(upTo, p.timestamp);
        await heardTo(p.timestamp);
      }
      await heardTo(Infinity);
      if (!live(n)) return;
      await out.finalize();
      await settled();
      if (live(n) && media.readyState === "open") media.endOfStream();
    } finally {
      if (out.state !== "finalized") await out.cancel().catch(() => {});
    }
  }

  const start = (t) => {
    const n = ++run;
    from = upTo = t;
    wake();
    play(n, t).catch(async (e) => {
      if (!live(n)) return;
      console.warn("mkv", e);
      await settled();
      // Reported by the video element, so the player says it.
      if (live(n) && media.readyState === "open") media.endOfStream(media.readyState === "open" && el.readyState > 0 ? "network" : "decode");
    });
  };
  // Not there yet, and not about to be: start again from here.
  const look = () => {
    const t = el.currentTime;
    if (!closed && !has(t) && (t < from || t > upTo + 5 || (upTo > t + 5 && !el.seeking))) start(t);
  };
  const seek = () => {
    wake();
    const t = el.currentTime;
    if (!closed && !has(t) && (t < from || t > upTo + 5 || buffer.buffered.length)) start(t);
  };
  el.addEventListener("seeking", seek);
  el.addEventListener("waiting", look);
  start(el.currentTime);
  await new Promise((r) => media.addEventListener("sourceclose", r, { once: true }));
  closed = true;
  wake();
  el.removeEventListener("seeking", seek);
  el.removeEventListener("waiting", look);
}
