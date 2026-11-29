import { useEffect, useMemo, useState } from "react";
import { Link, useLocation } from "react-router-dom";
import { api } from "../api";
import { useSingaporeClock } from "../components/LiveStatus";
import { PassportArt } from "../components/PassportArt";
import { categoryLabels, passportStats } from "../lib/passport";
import { recommend, type Preference } from "../lib/recommend";
import { usePassport } from "../lib/usePassport";
import { staticSpots } from "../lib/staticCatalog";
import { tierMeta, TIERS } from "../lib/tiers";
import type { Category, Spot, Tier } from "../types";

export default function Discover() {
  const { visits, owner } = usePassport();
  const time = useSingaporeClock();
  const { search } = useLocation();
  const [spots, setSpots] = useState<Spot[]>(staticSpots);
  const [category, setCategory] = useState<Category>(() => {
    const selected = new URLSearchParams(search).get("category");
    return selected === "bar" || selected === "coffee"
      ? selected
      : "restaurant";
  });
  const [area, setArea] = useState(
    new URLSearchParams(search).get("area") || "all",
  );
  const [budget, setBudget] = useState(
    new URLSearchParams(search).get("price")?.length || 0,
  );
  const [occasion, setOccasion] = useState<Tier | "all">("all");
  const [preference, setPreference] = useState<Preference>("balanced");
  const [index, setIndex] = useState(0);
  useEffect(() => {
    let alive = true;
    api.spots().then((r) => {
      if (alive && r.length) setSpots(r);
    });
    return () => {
      alive = false;
    };
  }, [owner]);
  const areas = useMemo(
    () => [...new Set(spots.flatMap((s) => (s.area ? [s.area] : [])))].sort(),
    [spots],
  );
  const ranked = useMemo(
    () =>
      recommend(
        spots,
        { category, area, tier: occasion },
        budget,
        preference,
        visits,
        time,
      ),
    [spots, category, area, occasion, budget, preference, visits, time],
  );
  const selectedIndex = ranked.length ? index % ranked.length : 0;
  const result = ranked[selectedIndex];
  const stats = useMemo(() => passportStats(visits, "all", "all"), [visits]);
  function reset() {
    setArea("all");
    setBudget(0);
    setOccasion("all");
    setPreference("balanced");
    setIndex(0);
  }
  return (
    <main className="field-guide">
      <section className="dispatch-hero">
        <div className="dispatch-intro">
          <p className="kicker">
            <span className="locator" /> SINGAPORE FIELD GUIDE
          </p>
          <h1>
            Where to <i>next?</i>
          </h1>
          <p className="lede">Find your next table, coffee or nightcap.</p>
          <div className="city-time">
            <span>SGT</span> {time.timeLabel} <i /> {time.dayLabel}
          </div>
        </div>
        <Link className="passport-teaser" to="/passport">
          <div className="book-stage">
            <PassportArt total={visits.length} compact />
          </div>
          <div>
            <p className="kicker">YOUR COLLECTION</p>
            <h2>Food &amp; drink passport</h2>
            <p>
              {stats.places.length
                ? stats.places.length + " places · " + visits.length + " visits"
                : "Collect the places you’ve tried."}
            </p>
            <span>Open passport ↗</span>
          </div>
        </Link>
      </section>
      <section className="pick-console">
        <div className="pick-controls">
          <p className="kicker">DECISION ENGINE</p>
          <h2>Pick my spot</h2>
          <div className="seg-tabs">
            {(Object.keys(categoryLabels) as Category[]).map((c) => (
              <button
                key={c}
                aria-pressed={category === c}
                onClick={() => {
                  setCategory(c);
                  setIndex(0);
                }}
              >
                {categoryLabels[c]}
              </button>
            ))}
          </div>
          <div className="filter-fields">
            <label>
              Neighbourhood
              <select
                value={area}
                onChange={(e) => {
                  setArea(e.target.value);
                  setIndex(0);
                }}
              >
                <option value="all">Anywhere in Singapore</option>
                {areas.map((a) => (
                  <option key={a}>{a}</option>
                ))}
              </select>
            </label>
            <label>
              Budget
              <select
                value={budget}
                onChange={(e) => {
                  setBudget(Number(e.target.value));
                  setIndex(0);
                }}
              >
                <option value="0">Any price</option>
                {[1, 2, 3, 4].map((n) => (
                  <option key={n} value={n}>
                    Up to {"$".repeat(n)}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Occasion
              <select
                value={occasion}
                onChange={(e) => {
                  setOccasion(e.target.value as Tier | "all");
                  setIndex(0);
                }}
              >
                <option value="all">Any occasion</option>
                {Object.values(TIERS).map((t) => (
                  <option key={t.key} value={t.key}>
                    {t.label}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Visit history
              <select
                value={preference}
                onChange={(e) => {
                  setPreference(e.target.value as Preference);
                  setIndex(0);
                }}
              >
                <option value="balanced">Best match</option>
                <option value="discover">Somewhere new</option>
                <option value="return">Would go back</option>
              </select>
            </label>
          </div>
        </div>
        <div className="pick-ticket" aria-live="polite">
          <div className="ticket-head">
            <span className="kicker">YOUR PICK</span>
            <span className="ticket-code">
              SIN /{" "}
              {category === "bar"
                ? "DRK"
                : category === "coffee"
                  ? "CAF"
                  : "EAT"}
            </span>
          </div>
          {result ? (
            <>
              <div className="ticket-body">
                <p>
                  {[result.spot.cuisine, result.spot.price]
                    .filter(Boolean)
                    .join(" · ")}
                </p>
                <h2>
                  <Link to={"/spot/" + result.spot.slug}>
                    {result.spot.name}
                  </Link>
                </h2>
                <p className="ticket-area">
                  {result.spot.area || "Singapore"}
                  {tierMeta(result.spot.ownerTier)?.short
                    ? " · " + tierMeta(result.spot.ownerTier)?.short
                    : ""}
                </p>
                <p className="ticket-reason">{result.reason}</p>
              </div>
              <div className="ticket-end">
                <div>
                  <Link
                    className="ticket-button"
                    to={"/spot/" + result.spot.slug}
                  >
                    View place
                  </Link>
                  {ranked.length > 1 && (
                    <button onClick={() => setIndex(selectedIndex + 1)}>
                      Another pick
                    </button>
                  )}
                </div>
                <span>
                  {selectedIndex + 1} / {ranked.length}
                </span>
              </div>
              <a
                className="hours-link"
                href={result.spot.googleMapsUrl ?? undefined}
                target="_blank"
                rel="noreferrer"
              >
                Check hours in Google Maps ↗
              </a>
            </>
          ) : (
            <div className="ticket-body">
              <h2>No match yet.</h2>
              <p>
                {preference === "return"
                  ? "Log a favourite in your passport, or widen your search."
                  : "Try another neighbourhood or a wider budget."}
              </p>
              <button className="ticket-button" onClick={reset}>
                Reset filters
              </button>
            </div>
          )}
        </div>
      </section>
      <section className="next-tools">
        <Link to="/passport?add=1">
          <span className="tool-symbol">⌕</span>
          <div>
            <h2>Search a place</h2>
            <p>Find a venue worldwide and stamp a visit.</p>
          </div>
          <span>↗</span>
        </Link>
        <Link to="/explore#atlas">
          <span className="tool-symbol">◎</span>
          <div>
            <h2>Explore Singapore</h2>
            <p>{spots.length} guide listings · List, map and concierge</p>
          </div>
          <span>↗</span>
        </Link>
      </section>
    </main>
  );
}
