import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { api } from "../api";
import { PassportArt } from "../components/PassportArt";
import StampEditor from "../components/StampEditor";
import { GoogleCredit } from "../components/PlaceSearch";
import {
  devicePhotos,
  deviceVisits,
  writeDeviceVisit,
} from "../lib/devicePassport";
import {
  categoryLabels,
  formatDay,
  passportStats,
  type Stamp,
} from "../lib/passport";
import { usePassport } from "../lib/usePassport";
import { staticSpots } from "../lib/staticCatalog";
import type { Category, GoogleListing, Spot } from "../types";

function VisitRow({
  visit,
  member,
  onEdit,
  onAgain,
  onRemoved,
}: {
  visit: Stamp;
  member: boolean;
  onEdit: () => void;
  onAgain: () => void;
  onRemoved: () => void;
}) {
  const [expanded, setExpanded] = useState(false);
  const [google, setGoogle] = useState<GoogleListing>();
  const [images, setImages] = useState<string[]>([]);
  const [message, setMessage] = useState("");
  const [confirm, setConfirm] = useState(false);
  const [busy, setBusy] = useState(false);
  const p = visit.spot;
  const element = useRef<HTMLElement>(null);
  useEffect(() => {
    if (!p.googlePlaceId || p.name !== "Google Maps place" || !element.current)
      return;
    let active = true;
    const observer = new IntersectionObserver((entries) => {
      if (!entries.some((e) => e.isIntersecting)) return;
      observer.disconnect();
      api
        .googlePlace(p.googlePlaceId!)
        .then(({ place }) => {
          if (active) setGoogle(place);
        })
        .catch(() => {});
    });
    observer.observe(element.current);
    return () => {
      active = false;
      observer.disconnect();
    };
  }, [p.googlePlaceId, p.name]);
  useEffect(() => {
    if (!expanded) return;
    let active = true;
    setMessage("");
    if (p.googlePlaceId && !google)
      api
        .googlePlace(p.googlePlaceId)
        .then(({ place }) => {
          if (active) setGoogle(place);
        })
        .catch(() => {
          if (active) setMessage("Live place details are unavailable.");
        });
    if (visit.photoCount)
      (member
        ? api.memories(visit.id).then((r) => r.photos)
        : devicePhotos(visit.id)
      )
        .then((img) => {
          if (active) setImages(img);
        })
        .catch(() => {
          if (active)
            setMessage(
              "Photos could not be loaded. Close and reopen this visit to retry.",
            );
        });
    return () => {
      active = false;
    };
  }, [
    expanded,
    member,
    p.googlePlaceId,
    visit.id,
    visit.photoCount,
    visit.updatedAt,
  ]);
  async function remove() {
    setBusy(true);
    try {
      if (member) await api.deleteVisit(visit.id);
      else await writeDeviceVisit(visit.id, null);
      onRemoved();
    } catch {
      setMessage("Could not delete this visit.");
    } finally {
      setBusy(false);
    }
  }
  return (
    <article ref={element} className="stamp-row">
      <button
        className="stamp-toggle"
        aria-expanded={expanded}
        onClick={() => {
          setExpanded(!expanded);
          setConfirm(false);
        }}
      >
        <span className={"stamp-icon " + p.category}>
          {p.category === "restaurant" ? "F" : p.category === "bar" ? "D" : "C"}
        </span>
        <span className="stamp-title">
          <strong>
            {p.name === "Google Maps place" && google ? google.name : p.name}
          </strong>
          {p.name === "Google Maps place" && google && (
            <GoogleCredit place={google} />
          )}
          <small>
            {[formatDay(visit.visitDate), p.area, categoryLabels[p.category]]
              .filter(Boolean)
              .join(" · ")}
          </small>
        </span>
        <span className="rating-number">{visit.rating ?? "—"}</span>
        <span aria-hidden>{expanded ? "−" : "+"}</span>
      </button>
      {expanded && (
        <div className="stamp-notes">
          {google && (
            <div className="google-results">
              <strong>{google.name}</strong>
              <p>{google.address}</p>
              <GoogleCredit place={google} />
            </div>
          )}
          {visit.favoriteItem && (
            <p>
              <b>Order again</b> {visit.favoriteItem}
            </p>
          )}
          {visit.note && <p>{visit.note}</p>}
          {visit.companion && (
            <p>
              <b>With</b> {visit.companion}
            </p>
          )}
          {visit.wouldReturn != null && (
            <p>
              {visit.wouldReturn ? "Would go back" : "Would skip next time"}
            </p>
          )}
          {!!images.length && (
            <div className="photo-strip">
              {images.map((src, i) => (
                <a
                  href={src}
                  key={i}
                  download={"visit-photo-" + (i + 1) + ".jpg"}
                >
                  <img src={src} alt={"Your photo " + (i + 1)} />
                </a>
              ))}
            </div>
          )}
          <div className="row-actions">
            {p.slug && <Link to={"/spot/" + p.slug}>View place</Link>}
            {p.googlePlaceId && (
              <a
                target="_blank"
                rel="noreferrer"
                href={
                  "https://www.google.com/maps/search/?api=1&query=" +
                  encodeURIComponent(google?.name ?? p.name) +
                  "&query_place_id=" +
                  encodeURIComponent(p.googlePlaceId)
                }
              >
                Open in Maps
              </a>
            )}
            <button onClick={onAgain}>Log another visit</button>
            <button onClick={onEdit}>Edit visit</button>
            <button
              disabled={busy}
              onClick={() => (confirm ? void remove() : setConfirm(true))}
            >
              {confirm ? "Confirm delete" : "Delete"}
            </button>
            {confirm && (
              <button onClick={() => setConfirm(false)}>Cancel</button>
            )}
          </div>
          {message && <p role="status">{message}</p>}
        </div>
      )}
    </article>
  );
}

export default function Passport({ onSignIn }: { onSignIn: () => void }) {
  const { user, owner, visits, loading, error, refresh } = usePassport();
  const [params, setParams] = useSearchParams();
  const [spots, setSpots] = useState<Spot[]>(staticSpots);
  const [cat, setCat] = useState<Category | "all">("all");
  const [year, setYear] = useState("all");
  const [again, setAgain] = useState<Stamp>();
  const [edit, setEdit] = useState<Stamp>();
  const [limit, setLimit] = useState(12);
  const [deviceCount, setDeviceCount] = useState(0);
  const [importing, setImporting] = useState(false);
  const [notice, setNotice] = useState("");
  const [allCuisines, setAllCuisines] = useState(false);
  useEffect(() => {
    let active = true;
    api.spots().then((r) => {
      if (active) setSpots(r);
    });
    return () => {
      active = false;
    };
  }, [owner]);
  useEffect(() => {
    let active = true;
    if (user)
      deviceVisits()
        .then((v) => {
          if (active) setDeviceCount(v.length);
        })
        .catch(() => {});
    return () => {
      active = false;
    };
  }, [user]);
  const years = [...new Set(visits.map((v) => v.visitDate.slice(0, 4)))]
    .sort()
    .reverse();
  const stats = useMemo(
    () => passportStats(visits, cat, year),
    [visits, cat, year],
  );
  const source = params.get("spot");
  const initial = source ? spots.find((s) => s.slug === source) : undefined;
  const adding = params.has("add") || !!source;
  function close() {
    setEdit(undefined);
    setAgain(undefined);
    setParams({}, { replace: true });
  }
  function add() {
    setEdit(undefined);
    setAgain(undefined);
    setParams({ add: "1" });
    window.scrollTo(0, 0);
  }
  async function importDevice() {
    setImporting(true);
    setNotice("");
    try {
      for (const v of await deviceVisits()) {
        await api.stamp(
          v.id,
          v.spot,
          { ...v, visitDate: v.visitDate.slice(0, 10) },
          await devicePhotos(v.id),
        );
        await writeDeviceVisit(v.id, null);
      }
      setNotice("Device visits added to your account.");
    } catch {
      setNotice(
        "Import paused. Your remaining device visits are ready to retry.",
      );
    } finally {
      setDeviceCount((await deviceVisits()).length);
      setImporting(false);
      refresh();
    }
  }
  const [shareText, setShareText] = useState("");
  async function share() {
    const text =
      "My YourNextSpot passport · " +
      (year === "all" ? "All time" : year) +
      " · " +
      (cat === "all" ? "All places" : categoryLabels[cat]) +
      "\n" +
      stats.places.length +
      " places · " +
      stats.visits.length +
      " visits · " +
      stats.areas.length +
      " neighbourhoods" +
      (stats.cuisines[0] && stats.cuisines[0].label !== "Unspecified"
        ? "\n" +
          stats.cuisines[0].label +
          " · " +
          Math.round((100 * stats.cuisines[0].count) / stats.denominator) +
          "% of " +
          (cat === "all" || cat === "restaurant" ? "restaurants" : "places")
        : "");
    try {
      if (navigator.share)
        await navigator.share({ title: "My food & drink passport", text });
      else {
        await navigator.clipboard.writeText(text);
        setNotice("Passport summary copied.");
      }
    } catch (e) {
      if (!(e instanceof DOMException && e.name === "AbortError"))
        setShareText(text);
    }
  }
  return (
    <main className="field-guide passport-view">
      {(adding || edit) && !loading ? (
        <StampEditor
          key={owner + (edit?.id ?? initial?.slug ?? "new")}
          spots={spots}
          history={visits}
          member={!!user}
          edit={edit}
          initial={
            again
              ? { place: again.spot }
              : initial
                ? {
                    place: {
                      slug: initial.slug,
                      name: initial.name,
                      category: initial.category,
                      cuisine: initial.cuisine,
                      area: initial.area,
                    },
                  }
                : undefined
          }
          onClose={close}
          onDone={() => {
            close();
            setCat("all");
            setYear("all");
            refresh();
            setNotice(edit ? "Visit updated." : "Visit stamped.");
          }}
        />
      ) : (
        <>
          <section className="passport-banner">
            <div>
              <p className="kicker">PERSONAL FIELD GUIDE</p>
              <h1>
                Your passport<span>.</span>
              </h1>
              <p className="lede">
                {user
                  ? "Your private food and drink journal."
                  : "Your food and drink journal, saved on this device."}
              </p>
              <div className="hero-buttons">
                <button className="accent-btn" onClick={add} disabled={loading}>
                  + Stamp a visit
                </button>
                {stats.visits.length > 0 && (
                  <button className="quiet-btn" onClick={share}>
                    Share stats
                  </button>
                )}
                {!user && (
                  <button className="text-button" onClick={onSignIn}>
                    Sign in
                  </button>
                )}
              </div>
            </div>
            <PassportArt total={visits.length} compact />
          </section>
          {!!user && deviceCount > 0 && (
            <div className="sync-note">
              Bring {deviceCount} device visit{deviceCount === 1 ? "" : "s"}{" "}
              into this account.{" "}
              <button disabled={importing} onClick={importDevice}>
                {importing ? "Importing…" : "Import visits"}
              </button>
            </div>
          )}
          <div className="filter-line">
            <div className="seg-tabs">
              {(["all", "restaurant", "coffee", "bar"] as const).map((c) => (
                <button
                  key={c}
                  aria-pressed={cat === c}
                  onClick={() => {
                    setCat(c);
                    setLimit(12);
                  }}
                >
                  {c === "all" ? "All stamps" : categoryLabels[c]}
                </button>
              ))}
            </div>
            <select
              aria-label="Passport year"
              value={year}
              onChange={(e) => {
                setYear(e.target.value);
                setLimit(12);
              }}
            >
              <option value="all">All time</option>
              {years.map((y) => (
                <option key={y}>{y}</option>
              ))}
            </select>
          </div>
          {loading ? (
            <p role="status">Opening passport…</p>
          ) : error ? (
            <p className="form-error">
              {error} <button onClick={refresh}>Retry</button>
            </p>
          ) : (
            <>
              <div className="metric-strip">
                {[
                  [stats.places.length, "Places"],
                  [stats.visits.length, "Visits"],
                  [stats.visits.length - stats.places.length, "Revisits"],
                  [stats.areas.length, "Areas logged"],
                ].map(([n, l]) => (
                  <div key={l}>
                    <strong>{n}</strong>
                    <span>{l}</span>
                  </div>
                ))}
              </div>
              {!stats.visits.length ? (
                <div className="journal-panel empty-pass">
                  <p className="kicker">VISIT HISTORY</p>
                  <h2>
                    {visits.length
                      ? "No visits in this view."
                      : "Where did you last eat?"}
                  </h2>
                  <p>
                    {visits.length
                      ? "Change the year or passport to see your other visits."
                      : "Start with a place you remember. Past visits count, too."}
                  </p>
                  <button className="text-button" onClick={add}>
                    Add a visit
                  </button>
                </div>
              ) : (
                <>
                  <div className="insight-grid">
                    <section className="journal-panel">
                      <p className="kicker">TASTE PROFILE</p>
                      <h2>
                        {cat === "all" || cat === "restaurant"
                          ? "Cuisine breakdown"
                          : "Style breakdown"}
                      </h2>
                      <p className="muted">
                        Share of {stats.denominator} distinct{" "}
                        {cat === "all" || cat === "restaurant"
                          ? "restaurants"
                          : "places"}
                      </p>
                      {stats.cuisines
                        .slice(0, allCuisines ? undefined : 5)
                        .map(({ label, count }) => (
                          <div className="breakdown" key={label}>
                            <div>
                              <span>{label}</span>
                              <b>
                                {Math.round((count / stats.denominator) * 100)}%{" "}
                                <small>({count})</small>
                              </b>
                            </div>
                            <progress max={stats.denominator} value={count} />
                          </div>
                        ))}
                      {!stats.denominator && (
                        <p className="muted">
                          Log a restaurant to see your cuisines.
                        </p>
                      )}
                      {stats.cuisines.length > 5 && (
                        <button
                          className="text-button"
                          onClick={() => setAllCuisines(!allCuisines)}
                        >
                          {allCuisines ? "Show less" : "See all cuisines"}
                        </button>
                      )}
                    </section>
                    <section className="journal-panel">
                      <p className="kicker">PERSONAL RECORDS</p>
                      <h2>Your regulars</h2>
                      <dl className="record-list">
                        <div>
                          <dt>Most revisited</dt>
                          <dd>
                            {stats.repeats[0]
                              ? stats.repeats[0].place.name +
                                " · " +
                                stats.repeats[0].visits +
                                " visits"
                              : "No repeat visits yet"}
                          </dd>
                        </div>
                        <div>
                          <dt>Most explored area</dt>
                          <dd>
                            {stats.areas[0]
                              ? stats.areas[0].label +
                                " · " +
                                stats.areas[0].count +
                                " places"
                              : "No area logged"}
                          </dd>
                        </div>
                        <div>
                          <dt>Average personal rating</dt>
                          <dd>
                            {stats.average == null
                              ? "Unrated"
                              : stats.average.toFixed(1) + " / 10"}
                          </dd>
                        </div>
                        <div>
                          <dt>First visit in this view</dt>
                          <dd>
                            {formatDay(
                              stats.visits[stats.visits.length - 1].visitDate,
                            )}
                          </dd>
                        </div>
                      </dl>
                    </section>
                  </div>
                  <section className="journal-panel">
                    <p className="kicker">VISIT HISTORY</p>
                    <h2>Your stamps</h2>
                    {stats.visits.slice(0, limit).map((visit) => (
                      <VisitRow
                        key={owner + visit.id}
                        visit={visit}
                        member={!!user}
                        onAgain={() => {
                          setAgain(visit);
                          setParams({ add: "1" });
                          window.scrollTo(0, 0);
                        }}
                        onEdit={() => {
                          setEdit(visit);
                          window.scrollTo(0, 0);
                        }}
                        onRemoved={() => {
                          setNotice("Visit deleted.");
                          refresh();
                        }}
                      />
                    ))}
                    {limit < stats.visits.length && (
                      <button
                        className="text-button"
                        onClick={() => setLimit(limit + 24)}
                      >
                        Show more visits
                      </button>
                    )}
                  </section>
                </>
              )}
            </>
          )}
        </>
      )}
      {shareText && (
        <textarea
          aria-label="Shareable passport summary"
          readOnly
          value={shareText}
        />
      )}
      {notice && (
        <p className="sync-note" role="status">
          {notice}
        </p>
      )}
    </main>
  );
}
