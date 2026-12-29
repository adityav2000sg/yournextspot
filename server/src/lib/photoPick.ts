export type GPhoto = { name: string; widthPx?: number; heightPx?: number; authorAttributions?: { displayName?: string; uri?: string }[] };

/**
 * Choose the cover from the photo list, using only the free metadata (we never pay to look at the others).
 * Google's own order already puts the best-liked photos first, so we stay near the front, but we prefer
 * big landscape shots: logos and menus are usually small, square or tall.
 */
export function rankPhotos(photos: GPhoto[]): GPhoto[] {
  const score = (p: GPhoto, i: number) => {
    const w = p.widthPx ?? 0, h = p.heightPx || 1, ratio = w / h;
    let s = -i * 0.4;
    if (ratio >= 1.2 && ratio <= 2.2) s += 2;   // landscape: rooms, tables, plates from above
    else if (ratio < 0.9) s -= 1;               // tall: usually menus, signs, phone snaps
    if (w >= 1600) s += 1;
    if (w < 800) s -= 2;                        // small: often a logo
    return s;
  };
  return photos.slice(0, 8).map((p, i) => ({ p, s: score(p, i) })).sort((a, b) => b.s - a.s).map((x) => x.p);
}
