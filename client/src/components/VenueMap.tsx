import { useId } from "react";
import type { Spot } from "../types";
import districts from "../lib/singapore-map.json";
const x = (longitude: number) => (longitude - 103.555) * 1250;
const y = (latitude: number) => (1.485 - latitude) * 1250;
const labels = [
  ["Jurong", 103.69, 1.34],
  ["Woodlands", 103.78, 1.438],
  ["Punggol", 103.915, 1.405],
  ["Changi", 103.99, 1.358],
  ["Sentosa", 103.82, 1.244],
] as const;
type Pin = Pick<Spot, "lat" | "lng" | "slug" | "name">;
export default function VenueMap({
  spots,
  selected,
  collection = false,
}: {
  spots: Pin[];
  selected?: Pin;
  collection?: boolean;
}) {
  const id = useId().replace(/:/g, "");
  const located = spots.filter((p) => p.lat != null && p.lng != null);
  const selectedX = selected?.lng != null ? x(selected.lng) : null;
  const selectedY = selected?.lat != null ? y(selected.lat) : null;
  return (
    <figure className="venue-map">
      <svg
        viewBox="0 0 655 328"
        role="img"
        aria-label={`Singapore map with ${located.length} mapped places${selectedX != null && selected ? ", highlighting " + selected.name : ""}.`}
      >
        <defs>
          <pattern
            id={id + "-dots"}
            width="10"
            height="10"
            patternUnits="userSpaceOnUse"
          >
            <circle cx="1" cy="1" r=".65" fill="#515764" />
          </pattern>
          <pattern
            id={id + "-grid"}
            width="82"
            height="82"
            patternUnits="userSpaceOnUse"
          >
            <path d="M82 0H0V82" stroke="#888d99" fill="none" opacity=".17" />
          </pattern>
        </defs>
        <rect width="655" height="328" fill="#12151b" />
        <rect width="655" height="328" fill={`url(#${id}-dots)`} />
        {districts.map((d) => (
          <path
            key={d.name}
            d={d.path}
            fill="#30353e"
            stroke="#565b66"
            strokeWidth=".78"
            strokeLinejoin="round"
          />
        ))}
        <rect width="655" height="328" fill={`url(#${id}-grid)`} />
        {labels.map(([label, lng, lat]) => (
          <text
            className="map-name"
            key={label}
            x={x(lng)}
            y={y(lat)}
            textAnchor="middle"
          >
            {label}
          </text>
        ))}
        {located.map((p) => (
          <circle
            key={p.slug}
            cx={x(p.lng!)}
            cy={y(p.lat!)}
            r="2.8"
            fill={collection ? "#ffd096" : "#b0c4e1"}
            stroke="#171c24"
            strokeWidth="1"
          />
        ))}
        {selectedX != null && selectedY != null && (
          <g transform={`translate(${selectedX},${selectedY})`}>
            <circle r="18" fill="#ff963f" fillOpacity=".17" />
            <circle
              r="10"
              stroke="#ffaf6a"
              strokeWidth="1.2"
              fill="#ff963f"
              fillOpacity=".25"
            />
            <circle r="4.8" fill="#ff9b4e" stroke="#fff4e9" strokeWidth="2" />
          </g>
        )}
        <g transform="translate(587 20)" stroke="#a2a8b4" fill="none">
          <path d="m0 12 4-10 4 10-4-2z" />
          <text x="15" y="11" fill="#b7bdc7" stroke="none" fontSize="10">
            N
          </text>
        </g>
      </svg>
      <figcaption>
        <span>
          <i />
          {collection ? "Visited" : "Matching places"} · {located.length} mapped
        </span>
        <details>
          <summary aria-label="Map attribution">Map info</summary>
          <p>
            Boundaries from URA’s Master Plan 2019, accessed 29 Nov 2026 via{" "}
            <a href="https://github.com/joshuaadela/singapore-json-maps">
              Singapore JSON Maps
            </a>
            .{" "}
            <a href="https://data.gov.sg/open-data-licence">
              Singapore Open Data Licence
            </a>
            . Boundaries are indicative.
          </p>
        </details>
      </figcaption>
    </figure>
  );
}
