import { useEffect, useRef, useState } from "react";
import type { GoogleListing, PassportPlace, Spot } from "../types";
import { api } from "../api";
import { categoryLabels, type Stamp } from "../lib/passport";

export function GoogleCredit({ place }: { place?: GoogleListing }) {
  return (
    <small className="google-credit">
      <span translate="no">Google Maps</span>
      {place?.attributions.map(
        (a, i) =>
          a.provider && (
            <span key={i}>
              {" "}
              ·{" "}
              {a.providerUri && /^https?:\/\//.test(a.providerUri) ? (
                <a href={a.providerUri} target="_blank" rel="noreferrer">
                  {a.provider}
                </a>
              ) : (
                a.provider
              )}
            </span>
          ),
      )}
    </small>
  );
}

export type Selection = { place: PassportPlace; google?: GoogleListing };
export default function PlaceSearch({
  spots,
  history,
  onPick,
}: {
  spots: Spot[];
  history: Stamp[];
  onPick: (s: Selection) => void;
}) {
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<GoogleListing[] | null>(null);
  const [openNow, setOpenNow] = useState(false);
  const [pending, setPending] = useState(false);
  const [error, setError] = useState("");
  const request = useRef<AbortController>();
  useEffect(() => () => request.current?.abort(), []);
  function change(text: string) {
    request.current?.abort();
    setQuery(text);
    setResults(null);
    setError("");
    setPending(false);
  }
  async function search(e: React.FormEvent) {
    e.preventDefault();
    if (query.trim().length < 2) return;
    request.current?.abort();
    const controller = new AbortController();
    request.current = controller;
    setPending(true);
    setResults(null);
    setError("");
    try {
      const { places } = await api.googleSearch(
        query.trim(),
        controller.signal,
        openNow,
      );
      if (!controller.signal.aborted) setResults(places);
    } catch (e) {
      if (!controller.signal.aborted)
        setError(e instanceof Error ? e.message : "Search unavailable.");
    } finally {
      if (!controller.signal.aborted) setPending(false);
    }
  }
  const words = query.trim().toLowerCase().split(/\s+/);
  const matches = spots
    .filter((s) =>
      words.every((w) =>
        [s.name, s.cuisine, s.area, "Singapore"]
          .join(" ")
          .toLowerCase()
          .includes(w),
      ),
    )
    .slice(0, 6);
  return (
    <div className="place-search">
      <form onSubmit={search}>
        <label className="field-label" htmlFor="venue-search">
          Find a place anywhere
        </label>
        <div className="search-field">
          <input
            id="venue-search"
            type="search"
            autoFocus
            maxLength={200}
            value={query}
            onChange={(e) => change(e.target.value)}
            placeholder="e.g. Dante, New York"
          />
          <button disabled={query.trim().length < 2 || pending}>
            {pending ? "Searching…" : "Search Maps"}
          </button>
        </div>
        <label className="open-filter">
          <input
            type="checkbox"
            checked={openNow}
            onChange={(e) => {
              setOpenNow(e.target.checked);
              change(query);
            }}
          />{" "}
          Open now on Google Maps
        </label>
      </form>
      <div aria-live="polite">
        {error && (
          <p className="form-error">
            {error}{" "}
            <a
              className="underline"
              target="_blank"
              rel="noreferrer"
              href={
                "https://www.google.com/maps/search/?api=1&query=" +
                encodeURIComponent(query)
              }
            >
              View search in Maps
            </a>
          </p>
        )}
        {results && (
          <div className="google-results">
            <GoogleCredit />
            {results.length === 0 && (
              <p>
                No food or drink venues found. Try the branch name and city.
              </p>
            )}
            {results.map((g) => {
              const past = history.filter((v) => v.spot.googlePlaceId === g.id);
              return (
                <div className="lookup-row" key={g.id}>
                  <button
                    onClick={() =>
                      onPick({
                        google: g,
                        place: past[0]?.spot ?? {
                          googlePlaceId: g.id,
                          slug: null,
                          name: "",
                          area: null,
                          cuisine: null,
                          category: "restaurant",
                        },
                      })
                    }
                  >
                    <strong>{g.name}</strong>
                    <small>
                      {g.address}
                      {g.closed ? " · Listed as closed" : ""}
                      {past.length
                        ? " · In your passport (" + past.length + ")"
                        : ""}
                    </small>
                  </button>
                  {g.mapsUrl && (
                    <a href={g.mapsUrl} target="_blank" rel="noreferrer">
                      Map
                    </a>
                  )}
                  {!!g.attributions.length && <GoogleCredit place={g} />}
                </div>
              );
            })}
          </div>
        )}
      </div>
      {!!matches.length && (
        <div className="guide-results">
          <p className="field-label">Singapore guide</p>
          {matches.map((s) => (
            <button
              className="venue-option"
              key={s.slug}
              onClick={() =>
                onPick({
                  place: {
                    name: s.name,
                    slug: s.slug,
                    category: s.category,
                    cuisine: s.cuisine,
                    area: s.area,
                  },
                })
              }
            >
              <span>
                <strong>{s.name}</strong>
                <small>{[s.area, s.cuisine].filter(Boolean).join(" · ")}</small>
              </span>
              <em>{categoryLabels[s.category]}</em>
            </button>
          ))}
        </div>
      )}
      <button
        className="text-button"
        onClick={() =>
          onPick({
            place: {
              slug: null,
              name: query.trim(),
              category: "restaurant",
              area: null,
              cuisine: null,
            },
          })
        }
      >
        Enter a place yourself
      </button>
    </div>
  );
}
