/**
 * The thinking behind Recommend me and Surprise me, kept free of the database and network so it can be tested.
 *
 * Three questions decide a pick, in this order:
 * 1. Is it actually good? A rating trusted by how many people gave it (Google, live, never stored), what our own
 *    tags know about its reputation, the city's food press, and people with your taste. Places with no evidence
 *    of being good only appear when there's nothing proven nearby.
 * 2. Is it you? A taste profile built from everything you've logged (not just your top few), weighted by how
 *    much you liked each place: cuisines, vibes, setting, price, and how much good-looking places matter to you.
 * 3. Does it look the part? How photogenic and design-led it is, weighed more for people who log that kind of place.
 */

export type Tag = {
  key: string; name: string; city: string; setting: string; priceTier: number; vibes: string[]; cuisine: string; crowd: string;
  chain: boolean; reputation: number; blurb: string; aesthetic: number; signature: string; bestFor: string[]; version: number;
};

/** One logged place with how much the person liked it: verdict 5 obsessed … 1 never again. */
export type Logged = { tag: Tag; verdict: number | null };

export type Profile = {
  places: number;                     // how many logged places we know the shape of
  cuisine: Map<string, number>;       // -1 … 1, how strongly you go for (or avoid) each cuisine
  vibe: Map<string, number>;          // -1 … 1
  setting: Map<string, number>;       // -1 … 1
  price: number;                      // the price tier you're happiest at, 1 … 4
  looks: number;                      // average aesthetic of what you loved, 0 … 3
  reputation: number;                 // average reputation of what you loved, 0 … 3
  chainOk: boolean; mallOk: boolean; localOk: boolean;
  loved: Tag[];                       // best first, for "because you loved …"
};

/** How much one verdict pulls the profile: loves pull hard, a "Never again" pushes away. Unknown counts a little. */
export function verdictWeight(v: number | null): number {
  if (v == null) return 0.3;
  return ({ 5: 2, 4: 1, 3: 0.2, 2: -1, 1: -2 } as Record<number, number>)[Math.round(v)] ?? 0;
}

const lc = (s: string) => s.trim().toLowerCase();

export function buildProfile(logged: Logged[], prefs: { budget?: string; looks?: string } = {}): Profile {
  const cuisine = new Map<string, number>(), vibe = new Map<string, number>(), setting = new Map<string, number>();
  let pos = 0, priceSum = 0, looksSum = 0, repSum = 0;
  // One entry per place, keeping the strongest opinion of it.
  const best = new Map<string, Logged>();
  for (const l of logged) {
    const prev = best.get(l.tag.key);
    if (!prev || Math.abs(verdictWeight(l.verdict)) > Math.abs(verdictWeight(prev.verdict))) best.set(l.tag.key, l);
  }
  const all = [...best.values()];
  for (const { tag: t, verdict } of all) {
    const w = verdictWeight(verdict);
    const add = (m: Map<string, number>, k: string) => { if (k) m.set(k, (m.get(k) ?? 0) + w); };
    add(cuisine, lc(t.cuisine));
    for (const v of t.vibes) add(vibe, v);
    add(setting, t.setting);
    if (w > 0) { pos += w; priceSum += w * t.priceTier; looksSum += w * (t.aesthetic ?? 0); repSum += w * t.reputation; }
  }
  // Scale to -1 … 1 against how much you've loved in total, so ten logs and two hundred logs read the same.
  const scale = Math.max(2, pos);
  for (const m of [cuisine, vibe, setting]) for (const [k, v] of m) m.set(k, Math.max(-1, Math.min(1, (v / scale) * 2.5)));
  const budgetPrice = prefs.budget === "treat" ? 3.1 : prefs.budget === "everyday" ? 1.8 : 2.5;
  // With few logs, lean on what you told us; with plenty, on what you actually loved.
  const trust = Math.min(1, pos / 6);
  const price = pos > 0 ? trust * (priceSum / pos) + (1 - trust) * budgetPrice : budgetPrice;
  const loved = all.filter((l) => (l.verdict ?? 0) >= 4).sort((a, b) => (b.verdict ?? 0) - (a.verdict ?? 0)).map((l) => l.tag);
  return {
    places: all.length, cuisine, vibe, setting, price,
    looks: pos > 0 ? looksSum / pos : prefs.looks === "aesthetic" ? 2 : 1,
    reputation: pos > 0 ? repSum / pos : 1.5,
    chainOk: loved.some((t) => t.chain),
    mallOk: (setting.get("mall") ?? 0) > 0.3,
    localOk: (setting.get("hawker") ?? 0) > 0.2 || loved.some((t) => t.crowd === "locals" && t.priceTier <= 1),
    loved,
  };
}

/** How much the look of a place should count for this person. Everyone gets some: nobody wants an ugly room. */
export function looksWeight(p: Profile, pref?: string): number {
  if (pref === "aesthetic") return 1.4;
  return p.looks >= 1.8 ? 1.2 : p.looks >= 1.2 ? 0.9 : 0.6;
}

/** How well a place fits the profile: positive is "this is you". Roughly -6 … 8. */
export function tasteFit(t: Tag, p: Profile): number {
  let s = 0;
  s += 3 * (p.cuisine.get(lc(t.cuisine)) ?? 0);
  s += 1.6 * t.vibes.reduce((a, v) => a + (p.vibe.get(v) ?? 0), 0);
  s += 1.5 * (p.setting.get(t.setting) ?? 0);
  s -= 1.2 * Math.abs(t.priceTier - p.price);
  // People who log well-known places want well-known places; people who log gems are happier with gems.
  if (p.reputation >= 2 && t.reputation <= 1) s -= 0.8;
  return s;
}

/** The loved place a candidate is most like, and what they share, for "Because you loved …". */
export function twinOf(t: Tag, p: Profile): { name: string; shared: string[] } | null {
  let best: { l: Tag; n: number } | null = null;
  for (const l of p.loved.slice(0, 40)) {
    if (l.key === t.key || brandish(l.name) === brandish(t.name)) continue;
    const vibes = l.vibes.filter((v) => t.vibes.includes(v)).length;
    const n = vibes + (l.setting === t.setting ? 0.5 : 0) + (lc(l.cuisine) === lc(t.cuisine) && t.cuisine ? 1.5 : 0) + (Math.abs(l.priceTier - t.priceTier) <= 0 ? 0.5 : 0);
    if (!best || n > best.n) best = { l, n };
  }
  if (!best || best.n < 2.5) return null;
  const shared = best.l.vibes.filter((v) => t.vibes.includes(v)).slice(0, 2).map((v) => v.replace(/[-_]/g, " "));
  if (!shared.length && lc(best.l.cuisine) === lc(t.cuisine) && t.cuisine) shared.push(t.cuisine.toLowerCase());
  return { name: best.l.name, shared };
}
const brandish = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, "");

/**
 * A rating weighed by how many gave it: 4.9 from 12 people is worth less than 4.6 from 2,000.
 * Pulls towards a deliberately ordinary 4.1, so a handful of friends-and-family reviews can't fake a great place.
 */
export function trusted(rating: number, count: number): number {
  if (!rating || count <= 0) return 0;
  const w = 60;
  return (count / (count + w)) * rating + (w / (count + w)) * 4.1;
}

/** Google's verdict on a place, if we have one: "bad" never shows, "great"/"good" lift it, "thin" is too few reviews to say. */
export function ratingBand(rating?: number, count?: number): "great" | "good" | "ok" | "thin" | "bad" | "none" {
  if (!rating || !count) return "none";
  if (count < 15) return rating < 3.8 ? "bad" : "thin";
  const t = trusted(rating, count);
  if (rating < 4.0 || t < 4.15) return "bad";
  if (t >= 4.45) return "great";
  if (t >= 4.25) return "good";
  return "ok";
}

/** Points for being demonstrably good, from everything we know. Roughly -2 … 9. */
export function qualityScore(q: { rating?: number; count?: number; reputation?: number; buzz?: number; peers?: number }): number {
  let s = 0;
  if (q.rating && q.count) s += Math.max(-2, (trusted(q.rating, q.count) - 4.25) * 9);
  s += (q.reputation ?? 0) * 0.9;
  s += Math.min(3, q.buzz ?? 0);
  s += Math.min(3, (q.peers ?? 0) * 1.5);
  return s;
}

/** Proven: something other than the place's own existence says it's good. */
export function isProven(q: { band: ReturnType<typeof ratingBand>; reputation?: number; aesthetic?: number; buzz?: boolean; peers?: number }): boolean {
  return q.band === "great" || q.band === "good" || (q.reputation ?? 0) >= 2 || (q.aesthetic ?? 0) >= 2 || !!q.buzz || (q.peers ?? 0) > 0;
}

/** Google place types that are never a recommendation, whatever the rating. */
const JUNK_TYPES = new Set(["fast_food_restaurant", "food_court", "convenience_store", "grocery_store", "supermarket", "gas_station",
  "vending_machine", "cafeteria", "meal_delivery", "store", "market"]);
export function junkType(primaryType?: string): boolean {
  return !!primaryType && JUNK_TYPES.has(primaryType);
}

/** Google Text Search queries for an area, shaped by what this pick is for and what you go for. At most two. */
export function areaQueries(want: string, kind: string, p: Profile, hour?: number): { text: string; type?: string }[] {
  const w = want || kind || (hour === undefined ? "restaurant" : hour < 11 ? "coffee" : hour >= 21 ? "bar" : "restaurant");
  const pretty = p.looks >= 1.2 || (p.vibe.get("aesthetic") ?? 0) > 0.2 || (p.vibe.get("design-led") ?? 0) > 0.2;
  const topCuisine = [...p.cuisine.entries()]
    .filter(([c, v]) => v > 0.25 && !/coffee|cocktail|bar|wine|beer|café|cafe|bakery|dessert/.test(c))
    .sort((a, b) => b[1] - a[1])[0]?.[0];
  const nice = pretty ? "aesthetic " : "";
  if (w === "coffee") return [{ text: "best specialty coffee", type: "cafe" }, { text: `${pretty ? "aesthetic" : "cosy"} cafe`, type: "cafe" }];
  if (w === "bar") return [{ text: "best cocktail bar", type: "bar" }, { text: `${nice}wine bar`, type: "bar" }];
  if (w === "breakfast" || w === "brunch") return [{ text: "best brunch" }, { text: `${nice}brunch cafe`, type: "cafe" }];
  const first = { text: topCuisine ? `best ${topCuisine} restaurant` : "best restaurants", type: "restaurant" };
  return [first, { text: `${pretty ? "aesthetic" : "highly rated"} restaurant`, type: "restaurant" }];
}

/** Compact one-line summary of the profile for the AI rerank. */
export function profileLine(p: Profile): string {
  const top = (m: Map<string, number>, n: number, sign = 1) => [...m.entries()].filter(([, v]) => v * sign > 0.15).sort((a, b) => sign * (b[1] - a[1])).slice(0, n).map(([k]) => k);
  return [
    `loves: ${p.loved.slice(0, 6).map((t) => `${t.name} (${t.cuisine || "?"}, ${t.vibes.join("/") || "?"})`).join("; ") || "nothing logged yet"}`,
    `cuisines they go for: ${top(p.cuisine, 4).join(", ") || "varied"}; avoid: ${top(p.cuisine, 3, -1).join(", ") || "none"}`,
    `vibes: ${top(p.vibe, 4).join(", ") || "varied"}; price tier about ${p.price.toFixed(1)} of 4; cares about looks: ${p.looks >= 1.2 ? "a lot" : "somewhat"}`,
  ].join("\n");
}

/**
 * Chains people go to anyway and never need recommending, worldwide. With Gemini off nothing else tells a Starbucks
 * from a find, so this is the free check: matched on the brand (the name before " - Orchard", "@ ION", "(Soho)").
 */
const CHAIN_NAMES = [
  "Starbucks", "Starbucks Reserve", "McDonald's", "KFC", "Burger King", "Subway", "Domino's", "Domino's Pizza", "Pizza Hut", "Papa John's",
  "Tim Hortons", "Dunkin'", "Dunkin", "Costa", "Costa Coffee", "Caffè Nero", "Caffe Nero", "Pret A Manger", "Pret", "Greggs", "Nando's",
  "Five Guys", "Chipotle", "Chipotle Mexican Grill", "Taco Bell", "Wendy's", "Popeyes", "Arby's", "Sonic Drive-In", "Panera Bread",
  "Panda Express", "Chick-fil-A", "Jollibee", "Mos Burger", "Yoshinoya", "Sukiya", "Matsuya", "Coco Ichibanya", "CoCo Ichibanya",
  "Toast Box", "Ya Kun", "Ya Kun Kaya Toast", "Old Chang Kee", "Kopitiam", "Food Republic", "Koufu", "Kopi & Tarts",
  "The Coffee Bean & Tea Leaf", "Coffee Bean", "Gloria Jean's", "Hard Rock Cafe", "TGI Fridays", "Applebee's", "Olive Garden",
  "Wagamama", "Itsu", "Le Pain Quotidien", "Vapiano", "Telepizza", "100 Montaditos", "Max Premium Burgers",
  "North Island", "Bonchon", "Texas Chicken", "Carl's Jr.", "Shake Shack", "In-N-Out Burger", "Krispy Kreme", "Auntie Anne's",
  "Baskin-Robbins", "Häagen-Dazs", "Gong Cha", "LiHO", "KOI Thé", "Chagee", "Mixue", "Luckin Coffee", "Luckin", "% Arabica",
  "Flash Coffee", "Joe & The Juice", "Sweetgreen", "Côte", "Zizzi", "Pizza Express", "PizzaExpress",
  "Prezzo", "Frankie & Benny's", "Harvester", "Toby Carvery", "Wetherspoon", "JD Wetherspoon", "Hooters", "Outback Steakhouse", "Denny's",
  "IHOP", "Cracker Barrel", "Red Lobster", "Buffalo Wild Wings", "Jack in the Box", "Whataburger", "Raising Cane's", "Wingstop",
];
const CHAINS = new Set(CHAIN_NAMES.map((n) => n.toLowerCase().normalize("NFKD").replace(/[̀-ͯ]/g, "").replace(/&/g, " and ").replace(/[^a-z0-9]+/g, " ").trim().replace(/^the /, "")));
export function isChain(brand: string): boolean {
  return CHAINS.has(brand);
}

/**
 * The crowd as a vote: enough people rate it highly on Google that it's a safe bet anywhere in the world. Stricter than
 * "good": 4.5 weighed for how many gave it, from at least 150 people. Shown with Google's name, never stored.
 */
export function crowdLine(rating?: number, count?: number): string | null {
  if (!rating || !count || count < 150 || ratingBand(rating, count) !== "great") return null;
  return `${rating.toFixed(1)} on Google from ${count.toLocaleString("en")} people`;
}

/** How often Surprise me brings a friend's favourite when there are finds to be had as well. */
export const FRIEND_SURPRISES = 0.2;
/**
 * Surprise me's order: places no friend has rated first, their favourites after, or the other way round one time in five.
 * A friend's vote outscores nearly everything, so by score alone every surprise was a friend's favourite. `roll` is 0 to 1.
 */
export function surpriseOrder<T>(best: T[], friends: (x: T) => boolean, roll: number): T[] {
  const theirs = best.filter(friends), finds = best.filter((x) => !friends(x));
  return roll < FRIEND_SURPRISES ? [...theirs, ...finds] : [...finds, ...theirs];
}
