/**
 * One finish per eating type, like a range of premium cards: the Chili C drawn as a twist of light in the type's
 * own colour family (art in assets/pass/cards, drawn by tools/card-art). Each finish has the plate colour the art
 * fades into (the pass background), the text colour that reads on it, a softer label colour, and its name.
 * Brand rules: chili reds, warm neutrals, greens, gold and neon pinks. No purple, no blue.
 */
export type RGB = [number, number, number];
export type CardColour = { name: string; bg: RGB; fg: RGB; label: RGB };

export const CARD_COLOURS: Record<string, CardColour> = {
  newcomer: { name: "Spark", bg: [246, 233, 218], fg: [30, 26, 22], label: [138, 110, 94] },
  night: { name: "Neon Noir", bg: [5, 3, 4], fg: [255, 245, 234], label: [214, 170, 165] },
  brunch: { name: "Mimosa", bg: [247, 201, 142], fg: [58, 34, 14], label: [140, 92, 46] },
  ritual: { name: "Crema", bg: [18, 10, 6], fg: [250, 236, 220], label: [214, 170, 130] },
  cafe: { name: "Honey", bg: [26, 11, 2], fg: [255, 244, 230], label: [255, 196, 120] },
  cocktail: { name: "Negroni", bg: [21, 2, 6], fg: [255, 240, 232], label: [240, 160, 150] },
  aesthete: { name: "Opal", bg: [239, 232, 224], fg: [30, 26, 24], label: [120, 112, 106] },
  connoisseur: { name: "Black Gold", bg: [6, 6, 5], fg: [236, 206, 140], label: [168, 144, 98] },
  street: { name: "Chili", bg: [74, 5, 7], fg: [255, 244, 236], label: [255, 190, 170] },
  gem: { name: "Emerald", bg: [2, 16, 9], fg: [240, 246, 236], label: [150, 220, 170] },
  explorer: { name: "Volt", bg: [7, 10, 3], fg: [246, 244, 226], label: [198, 230, 120] },
  globetrotter: { name: "Sunset", bg: [28, 5, 4], fg: [255, 242, 232], label: [255, 190, 160] },
  loyalist: { name: "Wine and Rose Gold", bg: [34, 4, 12], fg: [255, 242, 234], label: [232, 190, 160] },
  critic: { name: "Titanium", bg: [18, 18, 19], fg: [244, 242, 238], label: [178, 174, 168] },
  enthusiast: { name: "Flare", bg: [200, 40, 12], fg: [255, 248, 236], label: [255, 214, 180] },
};

/** The finish a card wears: the one they picked while Pro runs, else their type's own. */
export const finishFor = (u: { proUntil?: Date | null; cardFinish?: string | null } | null, typeKey: string, now = Date.now()): string =>
  u?.cardFinish && Object.hasOwn(CARD_COLOURS, u.cardFinish) && u.proUntil && u.proUntil.getTime() > now ? u.cardFinish : typeKey;

export const colourFor = (typeKey: string): CardColour => CARD_COLOURS[typeKey] ?? CARD_COLOURS.loyalist;
export const rgb = (c: RGB) => `rgb(${c[0]}, ${c[1]}, ${c[2]})`;
export const hex = (c: RGB) => "#" + c.map((x) => x.toString(16).padStart(2, "0")).join("").toUpperCase();
/** Light cards get the ink logo and a darker emboss, dark cards the cream logo and a lighter one. */
export const isLight = (c: RGB) => 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] > 150;
