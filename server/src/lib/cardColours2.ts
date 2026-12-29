import type { CardColour } from "./cardColours.js";

/**
 * The one Chili card, from app 1.3.6: a 5:7 card with the C as a twist of light in the type's colour, and four things
 * on it: the logo, your spots, your type and your name. Art in assets/pass/cards-2, drawn by tools/card-art (whose
 * finishes.js these colours come from). "first" is the First Edition: rose gold with a solid C, for the people in
 * data/foundingCreators.ts; nobody else can wear it.
 */
export const CARD_2: Record<string, CardColour> = {
  explorer: { name: "Volt", bg: [9, 13, 4], fg: [247, 246, 234], label: [185, 199, 154] },
  cafe: { name: "Honey", bg: [20, 10, 3], fg: [255, 245, 232], label: [217, 183, 140] },
  street: { name: "Chili", bg: [37, 3, 10], fg: [255, 243, 236], label: [229, 168, 156] },
  cocktail: { name: "Negroni", bg: [22, 3, 10], fg: [255, 241, 238], label: [223, 163, 168] },
  gem: { name: "Emerald", bg: [2, 18, 11], fg: [240, 248, 240], label: [147, 198, 166] },
  night: { name: "Neon Noir", bg: [6, 3, 4], fg: [255, 242, 238], label: [207, 160, 160] },
  ritual: { name: "Crema", bg: [16, 9, 5], fg: [251, 239, 226], label: [205, 172, 140] },
  connoisseur: { name: "Black Gold", bg: [8, 7, 6], fg: [246, 234, 208], label: [184, 164, 120] },
  globetrotter: { name: "Sunset", bg: [26, 5, 4], fg: [255, 243, 234], label: [226, 172, 152] },
  loyalist: { name: "Wine and Rose Gold", bg: [28, 4, 11], fg: [255, 242, 234], label: [216, 172, 156] },
  critic: { name: "Titanium", bg: [17, 17, 19], fg: [245, 244, 242], label: [169, 168, 166] },
  enthusiast: { name: "Flare", bg: [168, 36, 12], fg: [255, 248, 238], label: [255, 217, 188] },
  newcomer: { name: "Spark", bg: [245, 232, 218], fg: [33, 24, 19], label: [122, 98, 84] },
  brunch: { name: "Mimosa", bg: [246, 206, 148], fg: [56, 32, 14], label: [128, 84, 42] },
  aesthete: { name: "Opal", bg: [238, 230, 222], fg: [33, 27, 24], label: [115, 104, 98] },
  first: { name: "First Edition", bg: [212, 161, 146], fg: [52, 9, 12], label: [94, 38, 32] },
};
