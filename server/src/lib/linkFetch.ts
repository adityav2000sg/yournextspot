import { isMeta, isPrivateHost, linkKind, previewText } from "./linkReader.js";

const NOTHING = { caption: "", author: null, thumbnail: null };

/** The page's text, following at most four redirects by hand so that every stop is checked, not only the first. */
async function get(start: string): Promise<string> {
  let u = start;
  for (let hop = 0; hop < 5; hop++) {
    const { protocol, hostname } = new URL(u);
    if ((protocol !== "https:" && protocol !== "http:") || isMeta(hostname) || isPrivateHost(hostname)) throw new Error("not ours to read");
    const r = await fetch(u, { headers: { "accept-language": "en", "user-agent": "ChiliLinkPreview/1.0" }, redirect: "manual", signal: AbortSignal.timeout(6000) });
    const next = r.status >= 300 && r.status < 400 ? r.headers.get("location") : null;
    if (next) { u = new URL(next, u).toString(); continue; }
    if (!r.ok) throw new Error(String(r.status));
    return (await r.text()).slice(0, 400_000);
  }
  throw new Error("too many redirects");
}

/**
 * Fetches a shared post's caption. Short timeouts; a failure returns an empty caption, never throws.
 * Instagram's pages are never opened: Meta allows machines on its own API only, and that gives no caption for a link
 * (developers.facebook.com, "Automated data collection"). The app asks for the place's name instead.
 */
export async function readLink(url: string): Promise<{ caption: string; author: string | null; thumbnail: string | null; kind: string }> {
  const kind = linkKind(url);
  if (!kind) return { ...NOTHING, kind: "web" };
  if (kind === "instagram") return { ...NOTHING, kind };
  try {
    if (kind === "tiktok") {
      const j = JSON.parse(await get(`https://www.tiktok.com/oembed?url=${encodeURIComponent(url)}`)) as { title?: string; author_name?: string; thumbnail_url?: string };
      return { caption: j.title ?? "", author: j.author_name ?? null, thumbnail: j.thumbnail_url ?? null, kind };
    }
    const p = previewText(await get(url));
    return { caption: [p.title, p.description].filter(Boolean).join("\n"), author: null, thumbnail: p.image, kind };
  } catch {
    return { ...NOTHING, kind };
  }
}
