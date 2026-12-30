import { isMeta, isPrivateHost, linkKind, previewText } from "./linkReader.js";
import { openPage } from "./outside.js";

const NOTHING = { caption: "", author: null, thumbnail: null };

/** The page's text, following at most four redirects by hand so that every stop is checked, not only the first. */
async function get(start: string, open: typeof openPage): Promise<string> {
  let u = start;
  for (let hop = 0; hop < 5; hop++) {
    const { protocol, hostname, port } = new URL(u);
    if ((protocol !== "https:" && protocol !== "http:") || port || isMeta(hostname) || isPrivateHost(hostname)) throw new Error("not ours to read");
    const r = await open(u);
    if (r.status >= 300 && r.status < 400 && r.location) { u = new URL(r.location, u).toString(); continue; }
    if (r.status < 200 || r.status >= 300) throw new Error(String(r.status));
    return r.text;
  }
  throw new Error("too many redirects");
}

/**
 * Fetches a shared post's caption. Short timeouts; a failure returns an empty caption, never throws.
 * Instagram's pages are never opened: Meta allows machines on its own API only, and that gives no caption for a link
 * (developers.facebook.com, "Automated data collection"). The app asks for the place's name instead.
 */
export async function readLink(url: string, open = openPage): Promise<{ caption: string; author: string | null; thumbnail: string | null; kind: string }> {
  const kind = linkKind(url);
  if (!kind) return { ...NOTHING, kind: "web" };
  if (kind === "instagram") return { ...NOTHING, kind };
  try {
    if (kind === "tiktok") {
      const j = JSON.parse(await get(`https://www.tiktok.com/oembed?url=${encodeURIComponent(url)}`, open)) as { title?: string; author_name?: string; thumbnail_url?: string };
      return { caption: j.title ?? "", author: j.author_name ?? null, thumbnail: j.thumbnail_url ?? null, kind };
    }
    const p = previewText(await get(url, open));
    return { caption: [p.title, p.description].filter(Boolean).join("\n"), author: null, thumbnail: p.image, kind };
  } catch {
    return { ...NOTHING, kind };
  }
}
