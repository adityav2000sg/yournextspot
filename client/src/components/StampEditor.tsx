import { useRef, useState } from "react";
import { api, type VisitBody } from "../api";
import type { PassportPlace, Spot, Category } from "../types";
import { writeDeviceVisit, preparePhoto } from "../lib/devicePassport";
import { categoryLabels, localDay, type Stamp } from "../lib/passport";
import PlaceSearch, { GoogleCredit, type Selection } from "./PlaceSearch";

export default function StampEditor({
  spots,
  history,
  member,
  initial,
  edit,
  onDone,
  onClose,
}: {
  spots: Spot[];
  history: Stamp[];
  member: boolean;
  initial?: Selection;
  edit?: Stamp;
  onDone: () => void;
  onClose: () => void;
}) {
  const [selected, setSelected] = useState<Selection | undefined>(
    edit ? { place: edit.spot } : initial,
  );
  const [place, setPlace] = useState<PassportPlace | undefined>(
    edit?.spot ?? initial?.place,
  );
  const [date, setDate] = useState(edit?.visitDate.slice(0, 10) ?? localDay());
  const [rating, setRating] = useState(edit?.rating?.toString() ?? "");
  const [note, setNote] = useState(edit?.note ?? "");
  const [dish, setDish] = useState(edit?.favoriteItem ?? "");
  const [again, setAgain] = useState<boolean | null>(edit?.wouldReturn ?? null);
  const [photos, setPhotos] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [issue, setIssue] = useState("");
  const key = useRef<string>();
  function pick(selection: Selection) {
    setSelected(selection);
    setPlace(selection.place);
    setIssue("");
  }
  async function save(e: React.FormEvent) {
    e.preventDefault();
    if (!place || busy) return;
    setIssue("");
    setBusy(true);
    try {
      key.current ??= crypto.randomUUID();
      // Keep the provider ID and the user's own labels. Live provider content stays in memory.
      const snapshot = {
        ...place,
        name: place.name.trim() || "Google Maps place",
        area: place.area?.trim() || null,
        cuisine: place.cuisine?.trim() || null,
      };
      const body: VisitBody = {
        visitDate: date,
        rating: rating ? Number(rating) : null,
        note: note.trim() || null,
        favoriteItem: dish.trim() || null,
        companion: edit?.companion ?? null,
        wouldReturn: again,
      };
      if (member) {
        if (edit)
          await api.updateVisit(edit.id, {
            ...body,
            place: snapshot,
            ...(photos.length ? { photos } : {}),
          });
        else await api.stamp(key.current, snapshot, body, photos);
      } else {
        const now = new Date().toISOString();
        const id = edit?.id ?? key.current;
        await writeDeviceVisit(
          id,
          {
            id,
            spotId: edit?.spotId ?? null,
            spot: snapshot,
            createdAt: edit?.createdAt ?? now,
            updatedAt: now,
            ...body,
            favoriteItem: body.favoriteItem ?? null,
            companion: body.companion ?? null,
            note: body.note ?? null,
            photoCount: photos.length || edit?.photoCount || 0,
          },
          photos.length || !edit ? photos : undefined,
        );
      }
      onDone();
    } catch (e) {
      setIssue(e instanceof Error ? e.message : "Could not save this visit.");
    } finally {
      setBusy(false);
    }
  }
  const patch = (v: Partial<PassportPlace>) =>
    setPlace((p) => p && { ...p, ...v });
  return (
    <section className="journal-panel editor" aria-label="Visit editor">
      <div className="panel-heading">
        <div>
          <p className="kicker">PASSPORT ENTRY</p>
          <h2>{edit ? "Edit visit" : "Stamp a visit"}</h2>
        </div>
        <button className="quiet-btn" onClick={onClose} disabled={busy}>
          Close
        </button>
      </div>
      {!selected || !place ? (
        <PlaceSearch history={history} spots={spots} onPick={pick} />
      ) : (
        <form onSubmit={save} className="entry-form">
          <div className={selected.google ? "google-results" : "selection"}>
            <strong>
              {selected.google?.name || place.name || "New place"}
            </strong>
            {selected.google && (
              <>
                <p>{selected.google.address}</p>
                <GoogleCredit place={selected.google} />
              </>
            )}
            {!edit && (
              <button
                type="button"
                className="text-button"
                onClick={() => setSelected(undefined)}
              >
                Change place
              </button>
            )}
          </div>
          {!place.slug && (
            <>
              <label>
                {place.googlePlaceId
                  ? "Your nickname for this place (optional)"
                  : "Place name"}
                <input
                  maxLength={160}
                  required={!place.googlePlaceId}
                  value={place.name}
                  onChange={(e) => patch({ name: e.target.value })}
                />
              </label>
              <div className="field-pair">
                <label>
                  Passport
                  <select
                    value={place.category}
                    onChange={(e) =>
                      patch({ category: e.target.value as Category })
                    }
                  >
                    {Object.entries(categoryLabels).map(([k, v]) => (
                      <option value={k} key={k}>
                        {v}
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  {place.category === "restaurant" ? "Cuisine" : "Style"}
                  <input
                    maxLength={100}
                    placeholder={
                      place.category === "restaurant"
                        ? "e.g. Italian"
                        : "e.g. Cocktail bar"
                    }
                    value={place.cuisine ?? ""}
                    onChange={(e) => patch({ cuisine: e.target.value })}
                  />
                </label>
              </div>
              <label>
                Neighbourhood or city
                <input
                  maxLength={100}
                  placeholder="Your location label"
                  value={place.area ?? ""}
                  onChange={(e) => patch({ area: e.target.value })}
                />
              </label>
            </>
          )}
          <div className="field-pair">
            <label>
              Visit date
              <input
                type="date"
                required
                max={localDay()}
                value={date}
                onChange={(e) => setDate(e.target.value)}
              />
            </label>
            <label>
              Your rating · /10
              <input
                type="number"
                min="1"
                max="10"
                step=".1"
                placeholder="Optional"
                value={rating}
                onChange={(e) => setRating(e.target.value)}
              />
            </label>
          </div>
          <label>
            Favourite dish or drink
            <input
              maxLength={120}
              value={dish}
              onChange={(e) => setDish(e.target.value)}
              placeholder="What did you order?"
            />
          </label>
          <label>
            Your private review
            <textarea
              maxLength={500}
              rows={2}
              value={note}
              onChange={(e) => setNote(e.target.value)}
              placeholder="What would you tell your future self?"
            />
          </label>
          <label>
            Would you go back?
            <select
              value={again == null ? "" : String(again)}
              onChange={(e) =>
                setAgain(
                  e.target.value === "" ? null : e.target.value === "true",
                )
              }
            >
              <option value="">Undecided</option>
              <option value="true">Yes</option>
              <option value="false">No</option>
            </select>
          </label>
          <label>
            {edit?.photoCount ? "Replace photos" : "Add photos"} · up to 3
            <input
              type="file"
              multiple
              accept="image/*"
              disabled={busy}
              onChange={async (e) => {
                const files = Array.from(e.target.files ?? []);
                setIssue("");
                if (files.length > 3) {
                  setIssue("Choose up to three photos.");
                  return;
                }
                setBusy(true);
                try {
                  setPhotos(await Promise.all(files.map(preparePhoto)));
                } catch {
                  setIssue("Could not read a photo. Try a JPEG, PNG or WebP.");
                } finally {
                  setBusy(false);
                }
              }}
            />
          </label>
          {!!photos.length && (
            <div className="photo-strip">
              {photos.map((p, i) => (
                <img key={i} src={p} alt={"Visit photo " + (i + 1)} />
              ))}
            </div>
          )}
          {issue && (
            <p role="alert" className="form-error">
              {issue}
            </p>
          )}
          <button className="accent-btn" disabled={busy}>
            {busy ? "Working…" : edit ? "Save changes" : "Stamp my passport"}
          </button>
          <small>
            {member
              ? "Private to your account."
              : "Saved on this device. You can import it into your account after signing in."}
          </small>
        </form>
      )}
    </section>
  );
}
