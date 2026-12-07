/**
 * One card colour per eating type, like a range of premium cards: tone-on-tone, no characters, no levels.
 * Each has a background, the text colour that reads on it, a softer label colour and a finish name for the back.
 * Brand rules: chili reds, greens, warm neutrals and metals. No purple, no blue.
 */
export type RGB = [number, number, number];
export type CardColour = { name: string; bg: RGB; fg: RGB; label: RGB };

export const CARD_COLOURS: Record<string, CardColour> = {
  newcomer: { name: "Linen", bg: [236, 228, 214], fg: [42, 22, 20], label: [128, 104, 92] },
  night: { name: "Midnight", bg: [22, 18, 20], fg: [255, 245, 234], label: [170, 150, 140] },
  brunch: { name: "Champagne", bg: [226, 205, 160], fg: [48, 32, 18], label: [122, 92, 56] },
  ritual: { name: "Espresso", bg: [52, 33, 24], fg: [250, 236, 220], label: [196, 160, 130] },
  cafe: { name: "Caramel", bg: [146, 92, 50], fg: [255, 244, 230], label: [244, 212, 178] },
  cocktail: { name: "Oxblood", bg: [88, 18, 30], fg: [255, 240, 232], label: [222, 160, 160] },
  aesthete: { name: "Porcelain", bg: [244, 241, 236], fg: [30, 26, 24], label: [126, 118, 112] },
  connoisseur: { name: "Black and Gold", bg: [20, 20, 19], fg: [236, 206, 140], label: [168, 144, 98] },
  street: { name: "Chili", bg: [186, 36, 30], fg: [255, 244, 236], label: [255, 200, 186] },
  gem: { name: "Emerald", bg: [22, 72, 54], fg: [240, 246, 236], label: [160, 200, 172] },
  explorer: { name: "Olive", bg: [84, 86, 44], fg: [246, 244, 226], label: [206, 204, 160] },
  globetrotter: { name: "Terracotta", bg: [172, 82, 50], fg: [255, 242, 232], label: [252, 204, 180] },
  loyalist: { name: "Burgundy", bg: [104, 20, 36], fg: [255, 242, 234], label: [226, 168, 170] },
  critic: { name: "Graphite", bg: [58, 56, 54], fg: [244, 242, 238], label: [178, 174, 168] },
  enthusiast: { name: "Marigold", bg: [226, 160, 48], fg: [44, 26, 10], label: [112, 72, 18] },
};

export const colourFor = (typeKey: string): CardColour => CARD_COLOURS[typeKey] ?? CARD_COLOURS.loyalist;
export const rgb = (c: RGB) => `rgb(${c[0]}, ${c[1]}, ${c[2]})`;
export const hex = (c: RGB) => "#" + c.map((x) => x.toString(16).padStart(2, "0")).join("").toUpperCase();
/** Light cards get a darker emboss, dark cards a lighter one. */
export const isLight = (c: RGB) => 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] > 150;
