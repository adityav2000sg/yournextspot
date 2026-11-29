import { useId } from "react";

export function PassportArt({
  total,
  compact = false,
}: {
  total: number;
  compact?: boolean;
}) {
  const id = useId().replace(/:/g, "");
  return (
    <div
      className={"passport-book" + (compact ? " small-book" : "")}
      aria-hidden="true"
    >
      <div className="book-title">FOOD &amp; DRINK</div>
      <div className="book-name">Passport</div>
      <svg className="book-seal" viewBox="0 0 180 180" fill="none">
        <defs>
          <path id={id} d="M 24,93 A 66,66 0 1,1 156,93" />
        </defs>
        <circle cx="90" cy="90" r="84" />
        <circle cx="90" cy="90" r="79" strokeDasharray="1 4" />
        <circle cx="90" cy="90" r="60" />
        <text>
          <textPath href={"#" + id} startOffset="50%" textAnchor="middle">
            YOUR NEXT SPOT
          </textPath>
        </text>
        <g strokeWidth="2">
          <circle cx="90" cy="90" r="44" />
          <ellipse cx="90" cy="90" rx="25" ry="44" />
          <path d="M47 81 Q90 60 133 81 M47 99 Q90 120 133 99 M46 90H134" />
        </g>
        <g className="utensil">
          <path d="M78 58v20m-5-20v17q0 8 5 8t5-8V58m-5 25v37M98 58q-7 9-7 27h7m0-27v62" />
        </g>
        <text x="90" y="157" textAnchor="middle">
          FIELD GUIDE
        </text>
      </svg>
      <div className="book-end">
        <span>YNS</span>
        <span>{String(total).padStart(4, "0")}</span>
      </div>
    </div>
  );
}
