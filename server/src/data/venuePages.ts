/**
 * The Dubai café pilot: a free page for each of the first cafés that say yes (/cafe/<slug>).
 * "preview": made to show the café. Unlisted, noindex, and it says so. "live": they said yes, so it's public.
 * Facts only, from the café's own website or local press. No ratings or counts, no photos that aren't ours, nothing negative.
 */
export type VenuePage = {
  slug: string; name: string; area: string; address: string; line: string;
  known: string[]; hours?: string; phone?: string; instagram?: string; website: string;
  status: "preview" | "live";
};

/** How many cafés the pilot takes. */
export const PILOT_SIZE = 10;

export const VENUE_PAGES: VenuePage[] = [
  { slug: "nightjar", name: "Nightjar Coffee Roasters", area: "Alserkal Avenue", address: "Alserkal Avenue, Al Quoz, Dubai", line: "A roastery café on Alserkal Avenue.", known: ["Coffee roasted in house", "Craft brews on tap", "Pancakes"], hours: "Every day, 9am to 10pm", phone: "+971 4 330 6635", instagram: "nightjar.coffee", website: "https://www.nightjar.coffee", status: "preview" },
  { slug: "grandmother-roastery", name: "Grandmother Roastery", area: "Al Quoz", address: "Unit 18, The Shed Warehouse, Al Quoz Industrial Area 3, Dubai", line: "A roastery in an Al Quoz warehouse.", known: ["Single-origin beans", "Panama Geisha", "Cupping and barista training"], hours: "Mon to Sat 8am to 7pm, Sun 8am to 5pm", phone: "+971 56 507 2223", website: "https://grandmotherroastery.com", status: "preview" },
  { slug: "raw-coffee", name: "RAW Coffee Company", area: "Al Quoz", address: "Corner of 7A and 4A Street, Al Manara Road, Al Quoz 1, Dubai", line: "A roastery and café in Al Quoz.", known: ["Coffee roasted on site", "Brewing equipment", "Coffee school"], hours: "Every day, 7.30am to 6pm", phone: "+971 4 339 5474", website: "https://rawcoffeecompany.com", status: "preview" },
  { slug: "arrows-and-sparrows", name: "Arrows & Sparrows", area: "The Greens", address: "G04, Emaar Business Park, Building 4, The Greens, Dubai", line: "The Greens' pet-friendly breakfast spot.", known: ["Eggs Benedict", "Salad bowls", "Pets welcome"], phone: "+971 4 558 8141", website: "https://arrowsparrows.com", status: "preview" },
  { slug: "mokha-1450", name: "Mokha 1450", area: "Al Wasl Road", address: "365 Al Wasl Road, Al Bada'a, Dubai", line: "A coffee boutique on Al Wasl Road.", known: ["Yemeni coffee", "Jamaica Blue Mountain", "Colombia Geisha"], phone: "+971 4 321 6455", website: "https://www.mokha1450.com", status: "preview" },
  { slug: "kairos", name: "Kairos Coffee Assembly", area: "Al Quoz", address: "4B Street, Al Quoz Industrial First, Dubai", line: "Coffee roasted on site, in an all-electric roaster.", known: ["Single-origin pour-overs", "Croissant workshops", "Free parking"], hours: "Mon to Thu 7am to 6pm, Fri to Sun 7am to 8pm", phone: "+971 56 400 6281", instagram: "kairosuae", website: "https://kairoscoffeedxb.com", status: "preview" },
  { slug: "gold-box", name: "Gold Box Roastery", area: "Al Quoz", address: "Warehouse 7, SMARK 3, Umm Suqeim Road East, Al Quoz Industrial Third, Dubai", line: "A specialty roastery near Mall of the Emirates.", known: ["Colombia La Cristalina", "Kenya Anaerobic", "Bond Street Espresso Blend"], phone: "+971 4 341 4320", website: "https://goldboxroastery.com", status: "preview" },
  { slug: "stomping-grounds", name: "Stomping Grounds", area: "Jumeirah 1", address: "Villa 98, 12D Street, corner of 51 Street, Jumeirah 1, Dubai", line: "A villa café in Jumeirah 1, from Specialty Batch.", known: ["Specialty Batch coffee", "Brunch", "Dog-friendly terrace"], phone: "+971 4 344 4451", website: "https://specialtybatch.com", status: "preview" },
  { slug: "lime-tree-cafe", name: "The Lime Tree Café", area: "Al Quoz", address: "Next to Courtyard, Al Quoz, Dubai", line: "Home of the carrot cake, with cafés across Dubai.", known: ["Carrot cake", "Organic, fair-trade coffee", "Salads and quiche"], hours: "Al Quoz: every day, 7.30am to 6pm", phone: "+971 4 325 6325", instagram: "limetreecafedubai", website: "https://www.thelimetreecafe.com", status: "preview" },
  { slug: "new-earth-cafe", name: "New Earth Café", area: "Al Barari", address: "Seventh Heaven, Al Barari, Dubai", line: "A wellness café in the green of Al Barari.", known: ["Smoothie bowls", "Breakfast"], phone: "+971 4 267 0502", instagram: "newearth.cafe", website: "https://newearth.cafe", status: "preview" },
  { slug: "three-coffee", name: "THREE Coffee", area: "Al Quoz", address: "42 5B Street, Entrance 01, Al Quoz Industrial 1, Dubai", line: "A specialty roastery in Al Quoz.", known: ["Specialty beans", "Subscriptions"], hours: "Every day, 9am to 5pm", website: "https://threecoffee.com", status: "preview" },
  { slug: "daughter-and-dad", name: "Daughter and Dad Coffee", area: "Desert Palm", address: "Meliá Desert Palm, Dubai", line: "Coffee by the horses at Desert Palm.", known: ["Hot Honey Omelette Swirl", "Halloumi Harvest Bowl", "Banana bread"], hours: "Every day, 7am to 7pm. Kitchen 7.30am to 3.30pm", phone: "+971 54 383 4709", instagram: "daughterdadcoffee", website: "https://www.daughterdad.coffee", status: "preview" },
];

export const venuePage = (slug: string) => VENUE_PAGES.find((v) => v.slug === slug) ?? null;
export const liveVenuePages = () => VENUE_PAGES.filter((v) => v.status === "live");
