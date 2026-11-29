import { useEffect, useMemo, useState } from "react";
import { Link, useLocation } from "react-router-dom";
import { api } from "../api";
import { useSingaporeClock } from "../components/LiveStatus";
import VenueMap from "../components/VenueMap";
import { AppIcon } from "../components/AppIcon";
import { categoryLabels, passportStats } from "../lib/passport";
import { recommend, type Preference } from "../lib/recommend";
import { usePassport } from "../lib/usePassport";
import { staticSpots } from "../lib/staticCatalog";
import { TIERS } from "../lib/tiers";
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
  const [filtersOpen, setFiltersOpen] = useState(false);
  const filterCount = [
    area !== "all",
    budget > 0,
    occasion !== "all",
    preference !== "balanced",
  ].filter(Boolean).length;
  const firstRow = Math.floor(selectedIndex / 5) * 5;
  const shortlist = ranked.slice(firstRow, firstRow + 5);
  return (
    <main className="field-guide discover-screen">
      <header className="screen-heading">
        <div>
          <div className="screen-location">
            <AppIcon name="pin" size={15} /> Singapore <span>·</span>{" "}
            {time.timeLabel} SGT
          </div>
          <h1>Discover</h1>
        </div>
        <Link to="/passport?add=1" className="log-action">
          <AppIcon name="plus" size={17} />
          Log visit
        </Link>
      </header>
      <div className="discover-toolbar">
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
              <AppIcon name={c} size={17} />
              {categoryLabels[c]}
            </button>
          ))}
        </div>
        <button
          className="filter-button"
          aria-expanded={filtersOpen}
          aria-controls="discovery-filters"
          onClick={() => setFiltersOpen(!filtersOpen)}
        >
          <AppIcon name="sliders" size={17} />
          Filters{filterCount > 0 && <b>{filterCount}</b>}
        </button>
      </div>
      <div hidden={!filtersOpen} id="discovery-filters">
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
      <div className="discover-layout">
        <section className="recommendation-card">
          <VenueMap spots={ranked.map((r) => r.spot)} selected={result?.spot} />
          {result ? (
            <div className="recommendation-body" aria-live="polite">
              <div className="pick-label">
                <span />
                YOUR PICK
              </div>
              <h2>
                <Link to={"/spot/" + result.spot.slug}>{result.spot.name}</Link>
              </h2>
              <dl className="place-facts">
                {[
                  ["Area", result.spot.area],
                  ["Cuisine / style", result.spot.cuisine],
                  ["Spend", result.spot.price],
                ].map(([label, value]) => (
                  <div key={label}>
                    <dt>{label}</dt>
                    <dd>{value || "Unlisted"}</dd>
                  </div>
                ))}
              </dl>
              <p className="match-reason">{result.reason}</p>
              <div className="pick-actions">
                <Link className="accent-btn" to={"/spot/" + result.spot.slug}>
                  View place
                </Link>
                {ranked.length > 1 && (
                  <button
                    className="quiet-btn"
                    onClick={() => setIndex(selectedIndex + 1)}
                  >
                    <AppIcon name="switch" size={16} />
                    Another pick
                  </button>
                )}
                {result.spot.googleMapsUrl && (
                  <a
                    className="hours-link"
                    href={result.spot.googleMapsUrl}
                    target="_blank"
                    rel="noreferrer"
                  >
                    Check hours
                  </a>
                )}
              </div>
            </div>
          ) : (
            <div className="recommendation-body">
              <h2>No matches</h2>
              <p className="match-reason">Try a wider area or budget.</p>
              <button className="quiet-btn" onClick={reset}>
                Reset filters
              </button>
            </div>
          )}
        </section>
        <aside className="discovery-side">
          <section className="shortlist panel">
            <header>
              <h2>Shortlist</h2>
              <span>{ranked.length} matches</span>
            </header>
            {shortlist.map(({ spot }, i) => (
              <button
                key={spot.slug}
                aria-pressed={firstRow + i === selectedIndex}
                onClick={() => setIndex(firstRow + i)}
              >
                <span className="list-position">
                  {String(firstRow + i + 1).padStart(2, "0")}
                </span>
                <span className="shortlist-name">
                  <strong>{spot.name}</strong>
                  <small>
                    {[spot.cuisine, spot.area].filter(Boolean).join(" · ") ||
                      "Singapore"}
                  </small>
                </span>
                <span className="list-price">{spot.price || "—"}</span>
              </button>
            ))}
            {ranked.length > 5 && (
              <div className="list-page">
                <span>
                  {firstRow + 1}–{Math.min(firstRow + 5, ranked.length)} of{" "}
                  {ranked.length}
                </span>
                <button
                  aria-label="Previous five matches"
                  disabled={firstRow === 0}
                  onClick={() => setIndex(firstRow - 5)}
                >
                  ‹
                </button>
                <button
                  aria-label="Next five matches"
                  disabled={firstRow + 5 >= ranked.length}
                  onClick={() => setIndex(firstRow + 5)}
                >
                  ›
                </button>
              </div>
            )}
            {!ranked.length && (
              <p className="match-reason">No venues meet these filters.</p>
            )}
          </section>
          <Link className="passport-summary panel" to="/passport">
            <header>
              <div>
                <AppIcon name="passport" />
                <h2>Your passport</h2>
              </div>
              <AppIcon name="next" size={17} />
            </header>
            <div className="mini-stats">
              {[
                [stats.places.length, "Places"],
                [visits.length, "Visits"],
                [stats.areas.length, "Areas"],
              ].map(([v, l]) => (
                <div key={l}>
                  <strong>{v}</strong>
                  <small>{l}</small>
                </div>
              ))}
            </div>
          </Link>
        </aside>
      </div>
    </main>
  );
}
