// Turns TorBox's answers into the small shapes the app uses. Pure, so it can be tried without the network.

export type BoxFile = { id: number; name: string; size: number };

/** A magnet link and nothing else, short enough to send on. */
export function isMagnet(src: string): boolean {
  return /^magnet:\?/i.test(src) && /urn:bt(ih|mh):[A-Za-z0-9]+/i.test(src) && src.length <= 4000;
}

/** A torrent hash as the add-ons give it: 40 hex or 32 base32 characters. */
export function isHash(h: string): boolean {
  return /^[a-fA-F0-9]{40}$/.test(h) || /^[a-zA-Z2-7]{32}$/.test(h);
}

const B32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";

/** The 40-letter hex hash inside a magnet link, lowercased, or empty. */
export function magnetHash(src: string): string {
  const m = /xt=urn:btih:([a-zA-Z2-7]{32}|[a-fA-F0-9]{40})/i.exec(src);
  if (!m) return "";
  const h = m[1];
  if (h.length === 40) return h.toLowerCase();
  let bits = "";
  for (const ch of h.toUpperCase()) {
    const i = B32.indexOf(ch);
    if (i < 0) return "";
    bits += i.toString(2).padStart(5, "0");
  }
  let out = "";
  for (let i = 0; i + 8 <= bits.length; i += 8) out += parseInt(bits.slice(i, i + 8), 2).toString(16).padStart(2, "0");
  return out;
}

/** The id TorBox gave a new torrent, or null. */
export function torrentId(data: unknown): number | null {
  const id = Number((data as { torrent_id?: unknown } | null)?.torrent_id);
  return Number.isInteger(id) && id > 0 ? id : null;
}

/** One torrent's video files and whether they are ready to play. Null means the answer made no sense. */
export function itemOf(body: unknown): { ready: boolean; files: BoxFile[] } | null {
  const b = body as { success?: unknown; data?: unknown } | null;
  if (!b || b.success !== true) return null;
  const raw = Array.isArray(b.data) ? b.data : b.data && typeof b.data === "object" ? [b.data] : [];
  const t = raw[0] as { files?: unknown; download_finished?: unknown; download_present?: unknown } | null;
  if (!t) return { ready: false, files: [] };
  const files: BoxFile[] = [];
  for (const f of Array.isArray(t.files) ? t.files : []) {
    const id = Number((f as { id?: unknown })?.id);
    const name = `${(f as { name?: unknown })?.name ?? ""}`;
    const size = Number((f as { size?: unknown })?.size) || 0;
    if (Number.isFinite(id) && name) files.push({ id, name, size });
  }
  return { ready: t.download_finished === true && t.download_present !== false, files };
}

/** The HLS link from stream/createstream or stream/getstreamdata, or empty. */
export function hlsOf(body: unknown): string {
  const b = body as { success?: unknown; data?: { hls_url?: unknown } } | null;
  if (!b || b.success !== true) return "";
  const url = typeof b.data?.hls_url === "string" ? b.data.hls_url.trim() : "";
  return /^https:\/\//i.test(url) ? url : "";
}

/** The sounds in the file, in the order TorBox counts them. */
export function audiosOf(body: unknown): { lang: string; title: string; main: boolean }[] {
  const list = (body as { data?: { metadata?: { audios?: unknown } } } | null)?.data?.metadata?.audios;
  return (Array.isArray(list) ? list : []).slice(0, 50).map((a) => ({
    lang: `${a?.language ?? a?.language_full ?? ""}`.slice(0, 40),
    title: `${a?.title ?? ""}`.slice(0, 100),
    main: a?.default === true,
  }));
}

/** The token that goes back to stream/getstreamdata, or empty. */
export function presignedOf(body: unknown): string {
  const b = body as { success?: unknown; data?: { presigned_token?: unknown } } | null;
  return b?.success === true && typeof b.data?.presigned_token === "string" ? b.data.presigned_token : "";
}

/** The file link inside requestdl's answer, or empty. */
export function directOf(body: unknown): string {
  const b = body as { success?: unknown; data?: unknown } | null;
  if (!b || b.success !== true) return "";
  const d = b.data;
  const inside = (d as { url?: unknown } | null)?.url;
  const url = typeof d === "string" ? d.trim() : typeof inside === "string" ? inside.trim() : "";
  return /^https?:\/\//i.test(url) ? url : "";
}

/** Hashes TorBox says it already has, lowercased and once each. */
export function cachedOf(body: unknown): string[] {
  const b = body as { success?: unknown; data?: unknown } | null;
  if (!b || b.success !== true) return [];
  const data = b.data;
  const list = Array.isArray(data) ? data : data && typeof data === "object" ? Object.values(data as Record<string, unknown>) : [];
  const out: string[] = [];
  for (const x of list) {
    const h = `${(x as { hash?: unknown } | null)?.hash ?? ""}`.toLowerCase();
    if (isHash(h) && !out.includes(h)) out.push(h);
  }
  return out;
}

export type BoxError = "bad_key" | "busy" | "plan" | "unreachable" | "failed";

/** Why TorBox refused, in the few words the app knows how to show. */
export function whyNot(status: number, body: unknown): BoxError {
  if (status === 0) return "unreachable";
  const code = typeof (body as { error?: unknown } | null)?.error === "string" ? `${(body as { error: string }).error}` : "";
  if (status === 401 || ["NO_AUTH", "BAD_TOKEN", "AUTH_ERROR"].includes(code)) return "bad_key";
  if (code === "PLAN_RESTRICTED_FEATURE") return "plan";
  if (status === 403 && !code) return "bad_key";
  if (status === 429 || ["RATE_LIMIT_EXCEEDED", "ACTIVE_LIMIT", "MONTHLY_LIMIT", "COOLDOWN_LIMIT"].includes(code)) return "busy";
  return "failed";
}

/** The HTTP status the app receives for a TorBox refusal. */
export function statusOf(err: BoxError): number {
  switch (err) {
    case "bad_key":
      return 401;
    case "plan":
      return 403;
    case "busy":
      return 429;
    default:
      return 502;
  }
}
