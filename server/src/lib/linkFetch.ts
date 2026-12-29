import { linkKind, previewText } from "./linkReader.js";

/** Fetches a shared post's caption. Short timeouts; a failure returns an empty caption, never throws. */
export async function readLink(url: string): Promise<{ caption: string; author: string | null; thumbnail: string | null; kind: string }> {
  const kind = linkKind(url);
  if (!kind) return { caption: "", author: null, thumbnail: null, kind: "web" };
  const get = async (u: string, headers: Record<string, string> = {}) => {
    const r = await fetch(u, { headers: { "accept-language": "en", ...headers }, redirect: "follow", signal: AbortSignal.timeout(6000) });
    if (!r.ok) throw new Error(String(r.status));
    const text = await r.text();
    return text.slice(0, 400_000);
  };
  try {
    if (kind === "tiktok") {
      const j = JSON.parse(await get(`https://www.tiktok.com/oembed?url=${encodeURIComponent(url)}`)) as { title?: string; author_name?: string; thumbnail_url?: string };
      return { caption: j.title ?? "", author: j.author_name ?? null, thumbnail: j.thumbnail_url ?? null, kind };
    }
    // Instagram and other sites give their preview tags to link-preview crawlers.
    const html = await get(url, { "user-agent": "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)" });
    const p = previewText(html);
    return { caption: [p.title, p.description].filter(Boolean).join("\n"), author: null, thumbnail: p.image, kind };
  } catch {
    return { caption: "", author: null, thumbnail: null, kind };
  }
}
