// Shared by Express and the standalone Netlify function. No Google response is cached.
const endpoint = "https://places.googleapis.com/v1/places";
const fields = [
  "id",
  "displayName",
  "formattedAddress",
  "types",
  "attributions",
  "googleMapsUri",
  "businessStatus",
];
const foodType =
  /(restaurant|cafe|coffee_shop|bar|pub|bakery|food_court|hawker_centre|tea_house|dessert_shop|ice_cream_shop|meal_takeaway|meal_delivery)$/;
const limits = new Map<string, number>();
let minute = -1;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "private, no-store",
    },
  });
}

interface Listing {
  id: string;
  displayName?: { text: string };
  formattedAddress?: string;
  googleMapsUri?: string;
  businessStatus?: string;
  types?: string[];
  attributions?: Array<{ provider?: string; providerUri?: string }>;
}

function listing(p: Listing) {
  return {
    id: p.id,
    name: p.displayName?.text ?? "",
    address: p.formattedAddress ?? "",
    mapsUrl: p.googleMapsUri ?? "",
    attributions: p.attributions ?? [],
    closed:
      p.businessStatus === "CLOSED_TEMPORARILY" ||
      p.businessStatus === "CLOSED_PERMANENTLY",
  };
}

export async function googlePlaces(params: URLSearchParams, ip: string) {
  const key = process.env.GOOGLE_PLACES_API_KEY;
  if (!key)
    return json(
      {
        error:
          "Google Maps search is not connected yet. Search the guide or enter a place yourself.",
      },
      503,
    );
  const id = params.get("id");
  const query = params.get("q")?.trim() || "";
  if (
    id ? !/^[\w-]{5,260}$/.test(id) : query.length < 2 || query.length > 200
  ) {
    return json(
      { error: "Enter a place, cuisine or neighbourhood and a city." },
      400,
    );
  }
  const now = Math.floor(Date.now() / 60000);
  if (now !== minute) {
    limits.clear();
    minute = now;
  }
  const count = limits.get(ip) ?? 0;
  if (count >= 45)
    return json({ error: "Please wait a minute before searching again." }, 429);
  limits.set(ip, count + 1);
  try {
    const res = await fetch(
      id ? endpoint + "/" + encodeURIComponent(id) : endpoint + ":searchText",
      {
        method: id ? "GET" : "POST",
        headers: {
          "X-Goog-Api-Key": key,
          "Content-Type": "application/json",
          "X-Goog-FieldMask": fields
            .map((field) => (id ? field : "places." + field))
            .join(","),
        },
        body: id
          ? undefined
          : JSON.stringify({
              textQuery: query,
              pageSize: 15,
              ...(params.get("open") === "1" ? { openNow: true } : {}),
            }),
        signal: AbortSignal.timeout(5500),
      },
    );
    if (!res.ok) {
      const failure = (await res.json().catch(() => null)) as {
        error?: {
          message?: string;
          status?: string;
          details?: Array<{ reason?: string }>;
        };
      } | null;
      const reasons =
        failure?.error?.details?.map((detail) => detail.reason ?? "") ?? [];
      const billing =
        reasons.some((r) => r.includes("BILLING")) ||
        /billing/i.test(failure?.error?.message ?? "");
      const label = billing
        ? "Provider billing is inactive. Worldwide search will resume when Google Cloud billing is active."
        : res.status === 429
          ? "Google Maps search has reached its quota. Try again later."
          : res.status === 403 || res.status === 401
            ? "Google Maps has denied access to worldwide search. You can still use the Singapore guide."
            : "Google Maps could not return this listing. Try the guide or search again.";
      // Provider status codes suffice for operations. Never log a key or a member's search.
      console.warn(
        "Places request rejected",
        res.status,
        reasons.filter((r) => /^[A-Z_]{1,80}$/.test(r)),
      );
      return json({ error: label }, res.status === 429 ? 429 : 502);
    }
    if (id) return json({ place: listing((await res.json()) as Listing) });
    const data = (await res.json()) as { places?: Listing[] };
    const places = (data.places ?? [])
      .filter((p) => p.types?.some((t) => foodType.test(t)))
      .map(listing);
    return json({ places });
  } catch {
    return json(
      { error: "Google Maps is taking too long to respond. Please try again." },
      504,
    );
  }
}
