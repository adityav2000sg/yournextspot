import { prisma } from "../prisma.js";
import { placeholderEmail } from "./placeholderEmail.js";

/**
 * "Chili Demo": a friend anyone can add with the code CHILIDEMO, so a brand-new account (Apple's reviewer, or
 * you showing the app to someone) has a Friends feed to look at, report and block. It shares a handful of
 * well-known spots. Created once at startup; safe to run on every boot.
 */
export const DEMO_FRIEND_CODE = "CHILIDEMO";
export const DEMO_EMAIL = placeholderEmail("demo-friend");

const SPOTS: {
  name: string; experience: "restaurant" | "coffee" | "bar"; cuisine: string; area: string; city: string; country: string;
  lat: number; lng: number; verdict: number; note: string; daysAgo: number;
}[] = [
  { name: "Burnt Ends", experience: "restaurant", cuisine: "Barbecue", area: "Dempsey", city: "Singapore", country: "SG", lat: 1.3049, lng: 103.8098, verdict: 5, note: "The sanger. Don't argue, just order it.", daysAgo: 2 },
  { name: "Candlenut", experience: "restaurant", cuisine: "Peranakan", area: "Dempsey", city: "Singapore", country: "SG", lat: 1.3046, lng: 103.8092, verdict: 4, note: "Buah keluak fried rice is the move.", daysAgo: 5 },
  { name: "Atlas", experience: "bar", cuisine: "Cocktails", area: "Bugis", city: "Singapore", country: "SG", lat: 1.2988, lng: 103.8573, verdict: 5, note: "Dress up a little. Gin list is a novel.", daysAgo: 9 },
  { name: "Common Man Coffee Roasters", experience: "coffee", cuisine: "Café", area: "Robertson Quay", city: "Singapore", country: "SG", lat: 1.2927, lng: 103.8395, verdict: 4, note: "Flat white and the big breakfast. Go before 10.", daysAgo: 14 },
  { name: "Dishoom", experience: "restaurant", cuisine: "Indian", area: "Covent Garden", city: "London", country: "GB", lat: 51.5124, lng: -0.1269, verdict: 5, note: "Bacon naan roll for breakfast. Worth the queue.", daysAgo: 30 },
];

export async function ensureDemoFriend() {
  let user = await prisma.user.findUnique({ where: { email: DEMO_EMAIL } });
  if (!user) {
    const taken = await prisma.user.findFirst({ where: { OR: [{ friendCode: DEMO_FRIEND_CODE }, { inviteCode: DEMO_FRIEND_CODE }] } });
    if (taken) return console.warn("Demo friend code is taken; skipping the demo friend.");
    user = await prisma.user.create({
      data: { email: DEMO_EMAIL, displayName: "Chili Demo", friendCode: DEMO_FRIEND_CODE, inviteCode: DEMO_FRIEND_CODE, shareVisits: true },
    });
  }
  const have = await prisma.visitEntry.count({ where: { userId: user.id } });
  if (have > 0) return;
  const now = Date.now();
  for (const [i, s] of SPOTS.entries()) {
    await prisma.visitEntry.create({
      data: {
        userId: user.id,
        clientKey: `demo-${i + 1}`,
        visitDate: new Date(now - s.daysAgo * 86400_000),
        verdict: s.verdict,
        rating: s.verdict * 2,
        wouldReturn: s.verdict >= 4,
        note: s.note,
        customName: s.name,
        customCategory: s.experience,
        customCuisine: s.cuisine,
        customArea: s.area,
        city: s.city,
        country: s.country,
        lat: s.lat,
        lng: s.lng,
      },
    });
  }
  console.log("  Demo friend ready: add code CHILIDEMO");
}
