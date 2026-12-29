import { Router, type Request } from "express";
import { z } from "zod";
import { env } from "../env.js";
import { requireAuth, type AuthPayload } from "../lib/auth.js";
import { spend } from "../lib/gemini.js";

/**
 * Google's listing of a spot Apple Maps doesn't have yet. New places (a café that opened two months ago) reach
 * Google weeks or months before Apple, so the app asks here only when Apple's search found nothing by that name.
 * Cost control: Text Search (Pro fields) has 5,000 free calls a month. A daily cap for everyone together
 * (PLACES_FIND_DAILY_CAP, default 150 ≈ 4,500 a month) keeps it inside the free tier; 25 a person a day stops one
 * account eating it; the same search in the same area is answered from memory for a day.
 * Mounted under /native.
 */
export const placeFindRouter = Router();

const query = z.object({
  q: z.string().trim().min(2).max(120),   // two characters are a whole name in Chinese or Japanese
  lat: z.coerce.number().min(-90).max(90),
  lng: z.coerce.number().min(-180).max(180),
});

const FIELDS = ["id", "displayName", "formattedAddress", "location", "primaryType", "types", "businessStatus", "addressComponents"]
  .map((f) => "places." + f).join(",");
// Google's whole Food and Drink list (place-types, Table A), so nothing there is dropped as "not food".
const DRINK_OR_FOOD = new RegExp(
  "(restaurant|cafe|cafeteria|coffee_(shop|stand|roastery)|bar|bar_and_grill|pub|brewpub|brewery|winery|beer_garden|night_club|" +
    "bakery|confectionery|deli|diner|bistro|brunch|breakfast|steak_house|tea_house|food_court|food|" +
    "(dessert|ice_cream|juice|acai|bagel|cake|chocolate|donut|kebab|noodle|pastry|salad|sandwich)_shop|" +
    "candy_store|chocolate_factory|hot_dog_stand|(meal|pizza)_delivery|meal_takeaway)$",
);
const PER_PERSON_DAILY = 25;
const DAILY_CAP = Number(process.env.PLACES_FIND_DAILY_CAP ?? 150);

type Found = { id: string; name: string; lat: number; lng: number; address: string; street: string; area: string; city: string; country: string; kind: string };
const cache = new Map<string, { at: number; places: Found[] }>();
const perPerson = new Map<string, { day: string; n: number }>();
const today = () => new Date().toISOString().slice(0, 10);

type Component = { longText?: string; shortText?: string; types?: string[] };
type GPlace = {
  id?: string; displayName?: { text?: string }; formattedAddress?: string; location?: { latitude?: number; longitude?: number };
  primaryType?: string; types?: string[]; businessStatus?: string; addressComponents?: Component[];
};

function part(c: Component[] | undefined, type: string, short = false) {
  const hit = c?.find((x) => x.types?.includes(type));
  return (short ? hit?.shortText : hit?.longText) ?? "";
}

function kind(p: GPlace): string {
  const t = [p.primaryType ?? "", ...(p.types ?? [])];
  if (t.some((x) => /^(bar|pub|irish_pub|gastropub|brewpub|brewery|winery|beer_garden|wine_bar|night_club|cocktail_bar|lounge_bar|sports_bar)$/.test(x)) && !/cafe|coffee/.test(p.primaryType ?? "")) return "bar";
  if (t.some((x) => /^(bakery|confectionery|(dessert|cake|pastry|donut|chocolate)_shop)$/.test(x)) && !/restaurant/.test(p.primaryType ?? "")) return "bakery";
  if (t.some((x) => /^(cafe|coffee_(shop|stand|roastery)|tea_house|cafeteria)$/.test(x)) && !/restaurant/.test(p.primaryType ?? "")) return "cafe";
  return "restaurant";
}

placeFindRouter.get("/places/find", requireAuth, async (req: Request, res) => {
  res.set("Cache-Control", "private, no-store");
  const parsed = query.safeParse(req.query);
  if (!parsed.success) return res.status(400).json({ error: "Search needs a name and a location." });
  if (!env.googlePlacesKey) return res.json({ places: [] });
  const { q, lat, lng } = parsed.data;

  // ~10 km cells: the same name searched anywhere nearby is the same answer.
  const key = `${q.toLowerCase()}|${lat.toFixed(1)},${lng.toFixed(1)}`;
  const hit = cache.get(key);
  if (hit && Date.now() - hit.at < 86_400_000) return res.json({ places: hit.places });

  const userId = (req as Request & { auth: AuthPayload }).auth.userId;
  const day = today();
  const mine = perPerson.get(userId);
  const n = mine?.day === day ? mine.n : 0;
  if (n >= PER_PERSON_DAILY || !(await spend("places-find", DAILY_CAP))) return res.json({ places: [] });
  perPerson.set(userId, { day, n: n + 1 });

  try {
    const r = await fetch("https://places.googleapis.com/v1/places:searchText", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.googlePlacesKey, "X-Goog-FieldMask": FIELDS },
      body: JSON.stringify({ textQuery: q, pageSize: 8, locationBias: { circle: { center: { latitude: lat, longitude: lng }, radius: 50_000 } } }),
      signal: AbortSignal.timeout(5000),
    });
    if (!r.ok) {
      console.warn("places find:", r.status);
      return res.json({ places: [] });
    }
    const d = (await r.json()) as { places?: GPlace[] };
    const places: Found[] = (d.places ?? [])
      .filter((p) => p.id && p.displayName?.text && p.location?.latitude != null && p.location?.longitude != null)
      .filter((p) => p.businessStatus !== "CLOSED_PERMANENTLY")
      .filter((p) => [p.primaryType ?? "", ...(p.types ?? [])].some((t) => DRINK_OR_FOOD.test(t)))
      .map((p) => {
        const c = p.addressComponents;
        const street = [part(c, "street_number"), part(c, "route")].filter(Boolean).join(" ");
        return {
          id: p.id!,
          name: p.displayName!.text!,
          lat: p.location!.latitude!,
          lng: p.location!.longitude!,
          address: p.formattedAddress ?? "",
          street,
          area: part(c, "sublocality_level_1") || part(c, "sublocality") || part(c, "neighborhood"),
          city: part(c, "locality") || part(c, "administrative_area_level_1"),
          country: part(c, "country", true),
          kind: kind(p),
        };
      });
    cache.set(key, { at: Date.now(), places });
    if (cache.size > 2000) cache.delete(cache.keys().next().value!);
    res.json({ places });
  } catch (e) {
    console.warn("places find failed:", (e as Error).name);
    res.json({ places: [] });
  }
});
