const paths = {
  discover:
    "m15.5 8.5-2.2 4.8-4.8 2.2 2.2-4.8 4.8-2.2Z M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Z",
  atlas: "m3 5 6-2 6 2 6-2v16l-6 2-6-2-6 2V5Zm6-2v16m6-14v16",
  passport:
    "M6 3h12a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2Zm2 0v18m3-5h6 M17.5 10a3 3 0 1 1-6 0 3 3 0 1 1 6 0Z",
  locker: "M5 4h14v17l-7-4-7 4V4Z",
  restaurant: "M5 3v5a3 3 0 0 0 6 0V3M8 3v18m10 0V3c-3 3-4 7-4 11h4",
  coffee:
    "M3 7h13v6a6 6 0 0 1-6 6H9a6 6 0 0 1-6-6V7Zm13 1h2a3 3 0 1 1 0 6h-2 M3 21h15M7 2v2m5-2v2",
  bar: "M3 4h18l-9 10-9-10Zm9 10v6m-4 1h8M7 8h10",
  pin: "M19 10c0 5-7 11-7 11S5 15 5 10a7 7 0 1 1 14 0ZM14.5 10a2.5 2.5 0 1 1-5 0 2.5 2.5 0 1 1 5 0Z",
  sliders: "M3 7h7m4 0h7M3 17h12m4 0h2M10 4v6m5 4v6",
  plus: "M12 5v14M5 12h14",
  next: "m9 6 6 6-6 6",
  switch:
    "M3 7h4c4 0 6 10 10 10h4m-4-4 4 4-4 4M3 17h3c2 0 3-2 4-3m4-5c1-1 2-2 4-2h3m-4-4 4 4-4 4",
  clock: "M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0Zm-9-5v5l3 2",
} as const;
export function AppIcon({
  name,
  size = 20,
}: {
  name: keyof typeof paths;
  size?: number;
}) {
  return (
    <svg
      aria-hidden="true"
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.65"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d={paths[name]} />
    </svg>
  );
}
