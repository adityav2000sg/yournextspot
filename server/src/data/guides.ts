import { LOCAL_ROWS } from "./locals.js";

/**
 * The lists that vouch for a place: published guides and awards, latest editions. Names, ranks and a link back only;
 * no reviews or descriptions are copied. One line per place: "rank|name|city" (rank may be blank), city as people say it.
 * Kinds: bar, restaurant, coffee. Update yearly when each list is announced.
 */
export type GuideKind = "bar" | "restaurant" | "coffee";
export type GuideList = {
  id: string; kind: GuideKind; label: string; year: number; url: string;
  /** Lists that are one list in several parts (a 51-100, or one list across kinds) share a group, so they count once. */
  group?: string;
  /** How much a place on this list should count: awards and the 50 Best lists highest, a magazine round-up less. */
  weight: number;
  /** Where locals go (data/locals.ts). Vouches for a pick, but isn't a list to tick off, so it earns no creds. */
  local?: boolean;
  /** How a place on it is described: "No. 9 on Asia's 50 Best Bars 2026". */
  line: (rank?: number, award?: string) => string;
  rows: string;
};

const ranked = (label: string) => (rank?: number) => (rank ? `No. ${rank} on ${label}` : `On ${label}`);
/** "Two MICHELIN stars, Portugal 2026": the rank column holds the stars. */
const starLine = (guide: string) => (stars?: number) =>
  `${stars === 3 ? "Three" : stars === 2 ? "Two" : "One"} MICHELIN star${stars === 1 ? "" : "s"}, ${guide}`;

const AWARDS: GuideList[] = [
  {
    id: "asia-bars-2026", kind: "bar", label: "Asia's 50 Best Bars 2026", year: 2026, weight: 3,
    url: "https://www.the50.com/stories/News/asias-50-best-bars-2026-the-list-revealed.html",
    line: ranked("Asia's 50 Best Bars 2026"),
    rows: `1|Hope & Sesame|Guangzhou
2|Zest|Seoul
3|Bar Leone|Hong Kong
4|Dry Wave Cocktail Studio|Bangkok
5|MO Bar|Shenzhen
6|Bar Us|Bangkok
7|Lennon's|Bangkok
8|Boilermaker|Goa
9|Jigger & Pony|Singapore
10|Obsidian Bar|Shenzhen
11|Modernhaus|Jakarta
12|Nutmeg & Clove|Singapore
13|Alice|Seoul
14|Vender|Taichung
15|Cosmo Pony|Jakarta
16|Offtrack|Singapore
17|Bar Sathorn|Bangkok
18|Soka|Bengaluru
19|Pony Up|Shanghai
20|BKK Social Club|Bangkok
21|Carrots Bar|Jakarta
22|Gokan|Hong Kong
23|Punch Room|Tokyo
24|Coa|Hong Kong
25|Opium|Bangkok
26|Virtù|Tokyo
27|CMYK|Changsha
28|Ralph's Bar|Chengdu
29|Smoke & Bitters|Hiriketiya
30|Bar Spirit Forward|Bengaluru
31|G.O.D|Bangkok
32|Three X Co|Kuala Lumpur
33|Bar Cham|Seoul
34|Workshop14|Hanoi
35|To Infinity & Beyond|Taipei
36|Mius|Hong Kong
37|Argo|Hong Kong
38|Bar Trigona|Kuala Lumpur
39|Bar Libre|Tokyo
40|The Golden Tooth|Jakarta
41|The Han-Jia|Tainan
42|M+MS Bar|Seoul
43|Origin Bar|Singapore
44|Problem Child|Makati
45|The St. Regis Bar|Macau
46|The Hudson Rooms|Hanoi
47|Montana|Hong Kong
48|Aqua Bar|Bangkok
49|Penicillin|Hong Kong
50|Tiao|Beijing`,
  },
  {
    id: "asia-bars-51-2026", group: "asia-bars-2026", kind: "bar", label: "Asia's 50 Best Bars 2026 (51-100)", year: 2026, weight: 2,
    url: "https://www.the50.com/stories/News/asias-50-best-bars-2026-the-51-100-list-revealed.html",
    line: ranked("Asia's 50 Best Bars 2026"),
    rows: `51|Bar Outrigger|Goa
52|BOP|Singapore
53|Bar Trench|Tokyo
54|The Opposites|Hong Kong
55|The Enigma Mansion|Ho Chi Minh City
56|Vesper|Bangkok
57|Side Door|Singapore
58|The Elephant Room|Singapore
59|Yakoboku|Kumamoto
60|The Savory Project|Hong Kong
61|Barc|Kathmandu
62|Bar Benfiddich|Tokyo
63|Reka|Kuala Lumpur
64|Penrose|Kuala Lumpur
65|Cabinet 8|Kuala Lumpur
66|Backdoor Bodega|Penang
67|Moonrock|Tainan
68|Maltail|Kaohsiung
69|Messenger Service|Bangkok
70|Bar Nayuta|Osaka
71|Raa|Hiriketiya
72|Craftroom|Osaka
73|Between the Sips|Jakarta
74|Gong Gan|Seoul
75|The Bar at the Ritz-Carlton Tokyo|Tokyo
76|Mahaniyom Cocktail Bar|Bangkok
77|Hats Bar|Jakarta
78|Firefly|Bangkok
79|The Bellwood|Tokyo
80|Native|Singapore
81|Tell Camellia|Hong Kong
82|Bar Mood|Taipei
83|Coley|Kuala Lumpur
84|Stir|Ho Chi Minh City
85|Aabbcc|New Delhi
86|Cat Bite Club|Singapore
87|Charles H|Seoul
88|Le Chamber|Seoul
89|Soko|Seoul
90|Bar Bon Funk|Singapore
91|Chimney|Hangzhou
92|The Public House|Taipei
93|Ropewalk|Galle
94|Lamp Bar|Nara
95|Coa|Shanghai
96|Bar Long Fong|Beijing
97|Stay Gold Flamingo|Singapore
98|The Spirits Library|Makati
99|Lab|Taipei
100|Sora|Phnom Penh`,
  },
  {
    id: "world-bars-2026", kind: "bar", label: "The World's 50 Best Bars 2026", year: 2026, weight: 3.5,
    url: "https://www.maxim.com/food-drink/the-worlds-50-best-bars-for-2026-have-been-revealed-indulge-in-the-full-list-here/",
    line: ranked("the World's 50 Best Bars 2026"),
    rows: `1|Bar Leone|Hong Kong
2|Moebius Milano|Milan
3|Alquímico|Cartagena
4|Bar Us|Bangkok
5|Line|Athens
6|Handshake Speakeasy|Mexico City
7|Zest|Seoul
8|Connaught Bar|London
9|Lady Bee|Lima
10|Bar Mauro|Mexico City
11|Schmuck|New York
12|Hope & Sesame|Guangzhou
13|The Cambridge Public House|Paris
14|Sip & Guzzle|New York
15|Bar Nouveau|Paris
16|Sips|Barcelona
17|Paradiso|Barcelona
18|Jigger & Pony|Singapore
19|The Bar in Front of the Bar|Athens
20|Exímia|São Paulo
21|Tres Monos|Buenos Aires
22|Mamba Negra|Medellín
23|De Vie|Paris
24|Himkok|Oslo
25|Argo|Hong Kong
26|Danico|Paris
27|Dry Wave Cocktail Studio|Bangkok
28|El Gallo Altanero|Guadalajara
29|Satan's Whiskers|London
30|BKK Social Club|Bangkok
31|Victor Audio Bar|Buenos Aires
32|Waltz|London
33|Locale Firenze|Florence
34|Mirror Bar|Bratislava
35|Tan Tan|São Paulo
36|Montana|Hong Kong
37|Sastrería Martinez|Lima
38|Nutmeg & Clove|Singapore
39|Bar Carmen|Medellín
40|Barro Negro|Athens
41|Gokan|Hong Kong
42|Mimi Kakushi|Dubai
43|Nouvelle Vague|Tirana
44|Bar Benfiddich|Tokyo
45|Caretaker's Cottage|Melbourne
46|Martiny's|New York
47|Tlecān|Mexico City
48|Virtù|Tokyo
49|Bar Snack|New York
50|Angelita|Madrid`,
  },
  {
    id: "world-restaurants-2026", kind: "restaurant", label: "The World's 50 Best Restaurants 2026", year: 2026, weight: 3.5,
    url: "https://www.finedininglovers.com/explore/articles/50-best-restaurants-2026-full-list",
    line: ranked("the World's 50 Best Restaurants 2026"),
    rows: `1|Asador Etxebarri|Atxondo
2|Gaggan Anand/Gaggan|Bangkok
3|Alchemist|Copenhagen
4|Quintonil|Mexico City
5|Wing|Hong Kong
6|The Chairman|Hong Kong
7|Kjolle|Lima
8|Kadeau|Copenhagen
9|DiverXO|Madrid
10|Plénitude|Paris
11|Atomix|New York
12|Sorn|Bangkok
13|Mérito|Lima
14|Sühring|Bangkok
15|Odette|Singapore
16|Tuju|São Paulo
17|Mingles|Seoul
18|Nusara|Bangkok
19|Jan|Munich
20|Piazza Duomo|Alba
21|Meet the Bund|Shanghai
22|Boragó|Santiago
23|Vyn|Skillinge
24|Al Gatto Verde|Modena
25|Lasai|Rio de Janeiro
26|Masque|Mumbai
27|Reale|Castel di Sangro
28|Trèsind Studio|Dubai
29|Enigma|Barcelona
30|Steirereck|Vienna
31|Celele|Cartagena
32|Potong|Bangkok
33|Elkano|Getaria
34|Le Coquillage|Saint-Méloir-des-Ondes
35|La Colombe|Cape Town
36|Ru Yuan|Hangzhou
37|Nuema|Quito
38|Atelier Moessmer Norbert Niederkofler|Brunico
39|Schloss Schauenstein|Fürstenau
40|Jordnær|Copenhagen
41|Onjium|Seoul
42|Bozar|Brussels
43|Le Calandre|Rubano
44|Don Julio|Buenos Aires
45|Mayta|Lima
46|El Chato|Bogotá
47|Le Louis XV-Alain Ducasse à l'Hôtel de Paris|Monaco
48|Ikoyi|London
49|Naar|Kasauli
50|Saint Peter|Sydney`,
  },
  {
    id: "asia-restaurants-2026", kind: "restaurant", label: "Asia's 50 Best Restaurants 2026", year: 2026, weight: 3,
    url: "https://www.the50.com/stories/News/asias-50-best-restaurants-2026-1-50-list.html",
    line: ranked("Asia's 50 Best Restaurants 2026"),
    rows: `1|The Chairman|Hong Kong
2|Wing|Hong Kong
3|Gaggan Anand/Gaggan|Bangkok
4|Mingles|Seoul
5|Nusara|Bangkok
6|Meet the Bund|Shanghai
7|Chef Tam's Seasons|Macau
8|Gaggan at Louis Vuitton|Bangkok
9|Ling Long|Shanghai
10|Ru Yuan|Hangzhou
11|Fu He Hui|Shanghai
12|Sorn|Bangkok
13|La Cime|Osaka
14|Onjium|Seoul
15|Masque|Mumbai
16|Sézanne|Tokyo
17|Lamdre|Beijing
18|Sühring|Bangkok
19|Odette|Singapore
20|Seroja|Singapore
21|Sazenka|Tokyo
22|Logy|Taipei
23|Born|Singapore
24|Neighborhood|Hong Kong
25|Potong|Bangkok
26|Eatanic Garden|Seoul
27|Ms. Maria & Mr. Singh|Bangkok
28|Maz|Tokyo
29|102 House|Shanghai
30|Naar|Kasauli
31|Florilège|Tokyo
32|Estro|Hong Kong
33|Myoujyaku|Tokyo
34|Crony|Tokyo
35|Caprice|Hong Kong
36|Le Du|Bangkok
37|Narisawa|Tokyo
38|Les Amis|Singapore
39|Au Jardin|Penang
40|Labyrinth|Singapore
41|Mosu|Seoul
42|August|Jakarta
43|Bium|Seoul
44|Locavore NXT|Ubud
45|Nae:Um|Singapore
46|Mono|Hong Kong
47|Wana Yook|Bangkok
48|La Bourriche 133|Shanghai
49|7th Door|Seoul
50|JL Studio|Taichung`,
  },
  {
    id: "asia-restaurants-51-2026", group: "asia-restaurants-2026", kind: "restaurant", label: "Asia's 50 Best Restaurants 2026 (51-100)", year: 2026, weight: 2,
    url: "https://www.the50.com/stories/News/asias-50-best-restaurants-2026-the-51-100-list.html",
    line: ranked("Asia's 50 Best Restaurants 2026"),
    rows: `51|Den|Tokyo
52|Chef 1996|Beijing
53|Baan Tepa|Bangkok
54|San|Seoul
55|Solbam|Seoul
56|Born and Bred|Seoul
57|Alla Prima|Seoul
58|Thevar|Singapore
59|Burnt Ends|Singapore
60|Goh|Fukuoka
61|Mume|Taipei
62|Dewakan|Kuala Lumpur
63|Sushi Shunji|Tokyo
64|Silks House|Taipei
65|Fumée|Shenzhen
66|Papa's|Mumbai
67|Samrub Samrub Thai|Bangkok
68|Ta Vie|Hong Kong
69|Co-|Chengdu
70|Vea|Hong Kong
71|Toyo Eatery|Manila
72|Sushi Saito|Tokyo
73|The Table|Mumbai
74|Soigné|Seoul
75|Inja|New Delhi
76|Cenci|Kyoto
77|Meta|Singapore
78|Peach Blossoms|Singapore
79|Ensue|Shenzhen
80|Jade Dragon|Macau
81|Villa Aida|Wakayama
82|Kataori|Kanazawa
83|Farmlore|Bengaluru
84|Xin Rong Ji|Beijing
85|Jin Sha|Hangzhou
86|Anan Saigon|Ho Chi Minh City
87|Jungsik|Seoul
88|Andō|Hong Kong
89|Gēn|Penang
90|Amber|Hong Kong
91|Côte by Mauro Colagreco|Bangkok
92|Respiración|Kanazawa
93|Dewaya|Nishikawa
94|Ministry of Crab|Colombo
95|Gaa|Bangkok
96|Haoma|Bangkok
97|L'évo|Nanto
98|Kwonsooksoo|Seoul
99|Fiotto|Busan
100|Celera|Makati`,
  },
  {
    id: "michelin-sg-2026", kind: "restaurant", label: "the MICHELIN Guide Singapore 2026", year: 2026, weight: 3,
    url: "https://eatbook.sg/michelin-guide-singapore-2026/",
    // The rank column holds the stars. Hawker stalls with a star are left out: never a sit-down pick.
    line: (stars) => `${stars === 3 ? "Three" : stars === 2 ? "Two" : "One"} MICHELIN star${stars === 1 ? "" : "s"}, 2026 guide`,
    rows: `3|Les Amis|Singapore
3|Odette|Singapore
3|Zén|Singapore
2|1887 by André|Singapore
2|Cloudstreet|Singapore
2|Jaan by Kirk Westaway/Jaan|Singapore
2|Meta|Singapore
2|Saint Pierre|Singapore
2|Seroja|Singapore
2|Shoukouwa|Singapore
2|Sushi Sakuta|Singapore
2|Thevar|Singapore
1|Araya|Singapore
1|Born|Singapore
1|Buona Terra|Singapore
1|Burnt Ends|Singapore
1|Candlenut|Singapore
1|Cherry Garden by Chef Fei|Singapore
1|CUT|Singapore
1|Hamamoto|Singapore
1|Iggy's|Singapore
1|Imperial Treasure Fine Teochew Cuisine|Singapore
1|JAG|Singapore
1|Jin Ting Wan|Singapore
1|Labyrinth|Singapore
1|Lei Garden|Singapore
1|Lerouy|Singapore
1|Loca Niru|Singapore
1|Ma Cuisine|Singapore
1|Marguerite|Singapore
1|Nae:um/Naeum|Singapore
1|Nouri|Singapore
1|Omakase @ Stevens|Singapore
1|Pangium|Singapore
1|Shisen Hanten|Singapore
1|Summer Palace|Singapore
1|Summer Pavilion|Singapore
1|Sushi Ichi|Singapore
1|Sushi Kimura Plus|Singapore
1|Tenshima|Singapore
1|Waku Ghin|Singapore
1|Whitegrass|Singapore
1|Willow|Singapore
1|YongFu|Singapore`,
  },
  {
    id: "world-coffee-2026", kind: "coffee", label: "the World's 100 Best Coffee Shops 2026", year: 2026, weight: 3,
    url: "https://danielfooddiary.com/2026/02/19/worldsbestcoffee/",
    line: ranked("the World's 100 Best Coffee Shops 2026"),
    // Full list with cities: https://www.theatlasindex.com/awards/the-worlds-100-best-coffee-shops/ (43, 59, 69, 74 and 75 left out: unsure).
    rows: `1|Onyx Coffee Lab|Rogers
2|Tim Wendelboe|Oslo
3|Alquimia Coffee|San Salvador
4|Only Coffee Project|Sydney
5|Toby's Estate Coffee Roasters|Sydney
6|Apartment Coffee|Singapore
7|Gota Coffee Experts|Vienna
8|Story of Ono|Kuala Lumpur
8|Story of Ono|Petaling Jaya
9|Tropicalia Coffee|Bogotá
10|Tanat|Paris
11|FANKØR/Fankor|Quito
12|Arcane Estate Coffee|New York
13|Beta Coffee|Sydney
14|Nomadic Specialty Coffee/Nomadic|Cairo
15|Nemesis Coffee|Vancouver
16|Nomad Frutas Selectas|Barcelona
17|Kafi Wasi Café Tostaduría/Kafi Wasi|Arequipa
18|Benchmark Coffee|Sharjah
19|Hola Coffee|Madrid
20|BlendIn Coffee Club|Sugar Land
21|Holaste! Specialty Coffee/Holaste|Puerto Natales
22|Momos Coffee|Busan
23|Monotono Specialty Coffee/Monotono|Lima
24|Ult Coffee/Ult|Osaka
25|El Injerto|Guatemala City
26|Three Monkeys Coffee|Cusco
27|Proud Mary Coffee|Melbourne
28|Koffee Mameya Kakeru|Tokyo
29|Coffee Anthology|Brisbane
30|7g Roaster|Vila Nova de Gaia
31|Espresso Alchemy|Hong Kong
32|Coffeewerk + Press|Galway
33|Typica Café/Typica|La Paz
34|Yardstick|Makati
35|Histórico|San Cristóbal de las Casas
36|Coffee Sind|Taipei
37|DeLafinca Specialty Coffee/DeLaFinca|Managua
38|Ottoman Coffee House|Glasgow
39|Casa Canela|Caracas
40|Espresso Lab Microroasters/Espresso Lab|Cape Town
41|Seven Mystery|Toronto
42|Faro|Rome
44|Harvest Coffee|Doha
45|Origen Tostadores de Café|Lima
46|Keep Coffee Roastery/Keep Coffee|Kaohsiung
47|Meet Lab Coffee|Istanbul
48|Mulano Coffee Shop|Piñas
49|La Cabra|Copenhagen
50|Birch Coffee/Birch|Portree
51|Ruli Coffee|Seoul
52|Atte for Coffee|Antigua Guatemala
53|Single O|Sydney
54|Rubia Coffee Roasters|Kigali
55|Bob Coffee Lab|Bucharest
56|Unfiltered Coffee|Dublin
57|Tomorrow Coffee Roasters|Taichung
58|Ca Passe Crème|Lausanne
60|43.12 Coffee|Varna
61|Fika & Co. Cafe|Bangkok
62|Ditta Artigianale|Milan
63|Café Nativo|Tegucigalpa
64|Caferatto|Manizales
65|Kross Coffee Roasters|Chania
66|Prevail Coffee|Montgomery
67|MOK Coffee/MOK|Brussels
68|Azura The Coffee Company/Azura|Muscat
70|The Golden Pig|San Pedro Sula
71|Little Victories Coffee|Ottawa
72|Push x Pull/Push Pull|Portland
73|Galani Coffee|Addis Ababa
76|Café de Reyes|Quetzaltenango
77|Savaya Coffee Market/Savaya Coffee|Tucson
78|Coffee Stopover Black|Taichung
79|Fuku|Amsterdam
80|The Miners Coffee/The Miners|Prague
81|Cupping Café|São Paulo
82|Coffea Guatemala|Antigua Guatemala
83|D·Origen Coffee Roasters|Barcelona
84|Coffee Stain|Kuala Lumpur
85|The Dude Specialty Coffee|Skopje
86|Story and Soil Coffee|Hartford
87|Exploradores/Exploradores de Café|Mexico City
88|The Folks|Lisbon
89|Casa Barista & Co./Casa Barista|Santo Domingo
90|Cypher Urban Roastery/Cypher|Dubai
91|Cafetano Coffee Roasters/Cafetano|Tegucigalpa
92|Coffee Five|Rio de Janeiro
93|Kima Coffee|Málaga
94|Negro|Buenos Aires
95|Metric|Chicago
96|El Terrible Juan Café/El Terrible Juan|Guadalajara
97|Flat White Specialty Coffee|Doha
98|Cafeoteca|San José
99|Surry Hills Coffee|Buenos Aires
100|Vacation Coffee|Melbourne`,
  },
  {
    // The Indian rows: timeout.com/india, "Eight Indian cafes are on Asia Pacific's 100 Best Coffee Shops list 2026".
    id: "apac-coffee-2026", kind: "coffee", label: "Asia Pacific's 100 Best Coffee Shops 2026", year: 2026, weight: 2.5,
    url: "https://littlebigreddot.com/asia-pacific-100-best-coffee-shops-2026-singapore-apartment-coffee/",
    line: ranked("Asia Pacific's 100 Best Coffee Shops 2026"),
    rows: `1|Apartment Coffee|Singapore
36|Alchemist|Singapore
38|Homeground Coffee Roasters|Singapore
49|Quick Brown Fox Coffee Roasters|New Delhi
50|The Community Coffee|Singapore
55|Cata Coffee|Singapore
80|Nandan Coffee|Mumbai
90|Populus Cafe/The Populus|Singapore
99|The Craftery by Subko/Subko|Mumbai`,
  },
  {
    id: "timeout-sg-cafes", kind: "coffee", label: "Time Out's 50 best cafés in Singapore", year: 2025, weight: 1.5,
    url: "https://www.timeout.com/singapore/restaurants/50-best-cafes-singapore",
    line: () => "On Time Out's 50 best cafés in Singapore",
    rows: `|Dearborn|Singapore
|Micro Bakery & Kitchen|Singapore
|Hello Arigato|Singapore
|Pralet|Singapore
|Acoustics Coffee Bar|Singapore
|Oaks Coffee Co|Singapore
|Bingo|Singapore
|Punch|Singapore
|Syip|Singapore
|Ahimsa Sanctuary|Singapore
|Big Short Coffee|Singapore
|Kafe Utu|Singapore
|Apartment Coffee|Singapore
|Chu and Co|Singapore
|Rise Bakehouse|Singapore
|Surrey Hills Grocer|Singapore
|Maxi Coffee Bar|Singapore
|Kyuukei Coffee|Singapore
|Slow Bakes|Singapore
|Hvala|Singapore
|Kurasu|Singapore
|Tiong Hoe Specialty Coffee|Singapore
|Dawn Kissa/Dawn|Singapore
|Hellu Coffee|Singapore
|Alchemist|Singapore
|Great Nanyang Heritage Cafe|Singapore
|The Brewing Ground|Singapore
|Paaru|Singapore
|Naga House|Singapore
|The Glasshouse|Singapore
|Lola's Cafe|Singapore
|Folk Yard|Singapore
|Elijah Pies|Singapore
|Snap Cafe|Singapore
|Dough|Singapore
|Five Oars Coffee Roasters|Singapore
|La Levain|Singapore
|Rookie's Coffee Shop|Singapore
|Chye Seng Huat Hardware|Singapore
|Pocket|Singapore
|Tolido's Espresso Nook|Singapore
|Atlas Coffeehouse|Singapore
|Toby's Estate|Singapore
|Populus Cafe/The Populus|Singapore
|Pout|Singapore`,
  },
  {
    id: "tatler-sg-coffee", kind: "coffee", label: "Tatler's best coffee in Singapore", year: 2025, weight: 1.5,
    url: "https://www.tatlerasia.com/dining/drinks/best-coffee-in-singapore-guide",
    line: () => "On Tatler's best coffee in Singapore",
    rows: `|Corner Corner|Singapore
|Narrative Coffee Stand|Singapore
|Cata Coffee|Singapore
|Caracara|Singapore
|Pocket by Flip Coffee Roasters/Flip Coffee Roasters|Singapore
|Rookie's Coffee Shop|Singapore
|Ceres Haus|Singapore
|Hellu Coffee|Singapore
|Dawn Kissa/Dawn|Singapore
|Glass Roasters|Singapore
|Kings Cart Coffee Factory|Singapore
|Kurasu|Singapore
|Takagi Coffee|Singapore
|Foreword Coffee Roasters|Singapore
|Nylon Coffee Roasters|Singapore
|Maxi Coffee Bar|Singapore
|Mavrx Coffee Bar|Singapore
|Alchemist|Singapore
|Tiong Hoe Specialty Coffee|Singapore
|Chye Seng Huat Hardware|Singapore
|Round Boy Roasters|Singapore
|Apartment Coffee|Singapore
|Generation Coffee|Singapore
|PPP Coffee|Singapore
|Glyph Supply Co|Singapore`,
  },
  {
    id: "timeout-sg-roasters", kind: "coffee", label: "Time Out's best coffee roasters in Singapore", year: 2025, weight: 1.5,
    url: "https://www.timeout.com/singapore/restaurants/the-best-coffee-roasters-in-singapore",
    line: () => "On Time Out's best coffee roasters in Singapore",
    rows: `|Chye Seng Huat Hardware|Singapore
|Nylon Coffee Roasters|Singapore
|Tiong Hoe Specialty Coffee|Singapore
|Sarnies|Singapore
|Five Oars Coffee Roasters|Singapore
|Toby's Estate|Singapore
|Common Man Coffee Roasters|Singapore
|Dutch Colony Coffee Co|Singapore
|Yahava Koffeeworks|Singapore
|Pacamara Boutique Coffee Roasters|Singapore`,
  },
  // Chili's own Singapore picks: the founder's list of places he vouches for (names only; closed spots and chains out).
  // Boss's OK, 2026-12-12.
  {
    id: "na-restaurants-2026", kind: "restaurant", label: "North America's 50 Best Restaurants 2026", year: 2026, weight: 3,
    url: "https://www.the50.com/stories/News/north-americas-50-best-restaurants-2026-1-50-list.html",
    line: ranked("North America's 50 Best Restaurants 2026"),
    rows: `1|Smyth|Chicago
2|Eight|Calgary
3|Restaurant Pearl Morissette/Pearl Morissette|Lincoln
4|Dakar NOLA|New Orleans
5|Mon Lapin|Montreal
6|Albi|Washington DC
7|Atomix|New York
8|Quetzal|Toronto
9|Tanière3/Tanière|Quebec City
10|César|New York
11|Kalaya|Philadelphia
12|Le Veau d'Or|New York
13|Le Bernardin|New York
14|Kabawa|New York
15|Le Violon|Montreal
16|SingleThread|Healdsburg
17|Published on Main|Vancouver
18|Jungsik|New York
19|Penny|New York
20|Emeril's|New Orleans
21|Chubby Fish|Charleston
22|Saison|San Francisco
23|Aska|New York
24|Moon Rabbit|Washington DC
25|Edulis|Toronto
26|Holbox|Los Angeles
27|Beba|Montreal
28|Mhel|Toronto
29|Avize|Atlanta
30|Acamaya|New Orleans
31|Addison by William Bradley/Addison|San Diego
32|Providence|Los Angeles
33|Benu|San Francisco
34|Sabayon|Montreal
35|AnnaLena|Vancouver
36|Corima|New York
37|Dōgon by Kwame Onwuachi/Dōgon|Washington DC
38|Torrisi|New York
39|Tatiana by Kwame Onwuachi/Tatiana|New York
40|Friday Saturday Sunday|Philadelphia
41|Semma|New York
42|Pascual|Washington DC
43|Gramercy Tavern|New York
44|Atelier Crenn|San Francisco
45|Sons & Daughters|San Francisco
46|Somni|Los Angeles
47|Wild Blue|Whistler
48|The Pine|Collingwood
49|Kato|Los Angeles
50|Diane's Place|Minneapolis`,
  },
  {
    id: "na-bars-2026", kind: "bar", label: "North America's 50 Best Bars 2026", year: 2026, weight: 3,
    url: "https://www.the50.com/stories/News/north-americas-50-best-bars-2026-the-list.html",
    line: ranked("North America's 50 Best Bars 2026"),
    rows: `1|Sip & Guzzle|New York
2|Bar Mauro|Mexico City
3|Bar Snack|New York
4|Schmuck|New York
5|Tlecān|Mexico City
6|Jewel of the South|New Orleans
7|The Keefer Bar|Vancouver
8|Bar Pompette|Toronto
9|Superbueno|New York
10|El Gallo Altanero|Guadalajara
11|Kumiko|Chicago
12|Handshake Speakeasy/Handshake|Mexico City
13|Form + Matter|Mexico City
14|True Laurel|San Francisco
15|Clemente Bar|New York
16|Best Intentions|Chicago
17|June on Cambie|Vancouver
18|Mecenas|Guadalajara
19|Library Bar|Toronto
20|Licorería Limantour|Mexico City
21|Cure|New Orleans
22|Mother|Toronto
23|Martiny's|New York
24|Bekeb|San Miguel de Allende
25|Kaito del Valle|Mexico City
26|La Factoría|San Juan
27|Gus' Sip & Dip|Chicago
28|Mírate|Los Angeles
29|Civil Works|Toronto
30|Bisous|Chicago
31|Angel's Share|New York
32|Prophecy|Vancouver
33|Overstory|New York
34|Press Club|Washington DC
35|Double Chicken Please|New York
36|Bar Madonna|New York
37|Attaboy|New York
38|Botanist Bar/Botanist|Vancouver
39|Service Bar|Washington DC
40|Maison Premiere|New York
41|Pacific Cocktail Haven|San Francisco
42|Café La Trova|Miami
43|Selva|Oaxaca
44|Daisy Margarita Bar|Los Angeles
45|Employees Only|New York
46|Viceversa|Miami
47|Bandista|Houston
48|Baltra Bar|Mexico City
49|Library by the Sea|Grand Cayman
50|Bon Vivants|Nassau`,
  },
  {
    id: "na-bars-51-2026", group: "na-bars-2026", kind: "bar", label: "North America's 50 Best Bars 2026 (51-100)", year: 2026, weight: 2,
    url: "https://www.the50.com/stories/News/north-americas-50-best-bars-2026-51-100-list.html",
    line: ranked("North America's 50 Best Bars 2026 (51-100)"),
    rows: `51|Aruba Day Drink|Tijuana
52|Katana Kitten|New York
53|Humboldt Bar|Victoria
54|Civil Liberties|Toronto
55|Silver Lyan|Washington DC
56|Cloakroom|Montreal
57|Allegory|Washington DC
58|Dante|New York
59|Bagheera|Vancouver
60|Café de Nadie|Mexico City
61|Arca|Tulum
62|Atwater Cocktail Club|Montreal
63|Scotch Lodge|Portland
64|Meo|Vancouver
65|Meadowlark|Chicago
66|Seed Library|New York
67|Yacht Club|Denver
68|Vandell|Los Angeles
69|Cry Baby Gallery|Toronto
70|Bar Kaiju|Miami
71|The Portrait Bar|New York
72|Laowai|Vancouver
73|Identidad|San Juan
74|Suite 115|Toronto
75|Bar Bello|Montreal
76|Nine Bar|Chicago
77|Shinji's|New York
78|Proof|Calgary
79|Missy's|Calgary
80|Queen Mary|Chicago
81|Bar Leather Apron|Honolulu
82|No Vacancy|Toronto
83|Father Forgive Me|Detroit
84|Julep|Houston
85|Ticonderoga Club|Atlanta
86|The Wig Shop|Boston
87|Citrus & Cane|Victoria
88|Hecate Bar|Boston
89|Roquette|Seattle
90|Slice Of Life|Toronto
91|Mount Pleasant Vintage & Provisions|Vancouver
92|Thunderbolt|Los Angeles
93|Realm of 52 Remedies|San Diego
94|Bar Mordecai|Toronto
95|Zapote Bar|Playa del Carmen
96|Nickel City|Austin
97|The Coldroom|Montreal
98|Shelter|Calgary
99|Door No.4|Grand Cayman
100|Trick Dog|San Francisco`,
  },
  {
    id: "world-restaurants-51-2026", group: "world-restaurants-2026", kind: "restaurant", label: "The World's 50 Best Restaurants 2026 (51-100)", year: 2026, weight: 2.5,
    url: "https://www.finedininglovers.com/explore/articles/50-best-restaurants-2026-51-100-list",
    line: ranked("the World's 50 Best Restaurants 2026 (51-100)"),
    rows: `51|Uliassi|Senigallia
52|La Cime|Osaka
53|Ling Long|Shanghai
54|Nelita|São Paulo
55|Alcalde|Guadalajara
56|Sazenka|Tokyo
57|Koan|Copenhagen
58|Frantzén|Stockholm
59|Narisawa|Tokyo
60|Hiša Franko|Kobarid
61|Florilège|Tokyo
62|Fu He Hui|Shanghai
63|The Jane|Antwerp
64|Seroja|Singapore
65|Fyn|Cape Town
66|Willem Hiele|Oudenburg
67|Arpège|Paris
68|Evvai|São Paulo
69|Cocina Hermanos Torres|Barcelona
70|Kol|London
71|Salsify at the Roundhouse/Salsify|Cape Town
72|Eatanic Garden|Seoul
73|Chef Tam's Seasons|Macau
74|Le Du|Bangkok
75|Belcanto|Lisbon
76|Nobelhart & Schmutzig|Berlin
77|Caprice|Hong Kong
78|Mosu|Seoul
79|Huniik|Mérida
80|Txispa|Atxondo
81|Septime|Paris
82|Coda|Berlin
83|The Ledbury|London
84|Le Doyenné|Saint-Vrain
85|Tim Raue|Berlin
86|Eliane|Brussels
87|Arca|Tulum
88|FZN|Dubai
89|Burnt Ends|Singapore
90|Baan Tepa|Bangkok
91|Den|Tokyo
92|Lamdre|Beijing
93|SingleThread|Healdsburg
94|Neolokal|Istanbul
95|Mil|Cusco
96|Rosetta|Mexico City
97|Khufu's|Giza
98|Labyrinth|Singapore
99|Fauna|Valle de Guadalupe
100|Aponiente|El Puerto de Santa María`,
  },
  {
    id: "mena-restaurants-2026", kind: "restaurant", label: "Middle East & North Africa's 50 Best Restaurants 2026", year: 2026, weight: 3,
    url: "https://www.the50.com/stories/News/menas-50-best-restaurants-2026-1-50-list.html",
    line: ranked("MENA's 50 Best Restaurants 2026"),
    rows: `1|Khufu's|Giza
2|Kinoya|Dubai
3|Trèsind Studio|Dubai
4|Orfali Bros|Dubai
5|Beihouse|Beirut
6|Kuuru|Jeddah
7|Sufret Maryam|Dubai
8|Jun's|Dubai
9|Manāo|Dubai
10|Moonrise|Dubai
11|Table 3|Casablanca
12|Marble|Riyadh
13|Em Sherif|Beirut
14|11 Woodfire|Dubai
15|Kokoro|Dubai
16|Marmellata Bakery/Marmellata|Abu Dhabi
17|3Fils/3 Fils Dubai/3 Fils|Dubai
18|Cantina|Kuwait City
19|La Grande Table Marocaine|Marrakech
20|Reif Kushiyaki Cairo/Reif Kushiyaki|Cairo
21|Le Petit Cornichon|Marrakech
22|FZN|Dubai
23|TakaHisa|Dubai
24|Sesamo|Marrakech
25|Kazoku|Cairo
26|Shams El Balad|Amman
27|LPM Dubai/LPM|Dubai
28|Alee|Amman
29|Three Bros|Dubai
30|Dara Dining by Sara Aqel/Dara Dining|Amman
31|+61|Marrakech
32|Zooba (Zamalek)/Zooba|Cairo
33|Gaia|Dubai
34|Zuma|Dubai
35|Mimi Kakushi|Dubai
36|Row on 45|Dubai
37|Sachi Cairo/Sachi|Cairo
38|Niri|Abu Dhabi
39|Buco|Beirut
40|Chez Wam|Dubai
41|Boca|Dubai
42|3Fils Abu Dhabi/3Fils/3 Fils Abu Dhabi/3 Fils|Abu Dhabi
43|Girl and the Goose|Dubai
44|Idam|Doha
45|Myazu|Riyadh
46|Le Golfe|La Marsa
47|LPM Abu Dhabi/LPM|Abu Dhabi
48|Lyra|Manama
49|Farmers|Marrakech
50|Matbakhi|Kuwait City`,
  },
  {
    id: "latam-restaurants-2026", kind: "restaurant", label: "Latin America's 50 Best Restaurants 2026", year: 2026, weight: 3,
    url: "https://www.theworlds50best.com/latinamerica/en/",
    line: ranked("Latin America's 50 Best Restaurants 2026"),
    rows: `1|Kjolle|Lima
2|El Chato|Bogotá
3|Tuju|São Paulo
4|Mérito|Lima
5|Nuema|Quito
6|La Mar|Lima
7|Celele|Cartagena
8|Nelita|São Paulo
9|Boragó|Santiago
10|Quintonil|Mexico City
11|Don Julio|Buenos Aires
12|Casa Las Cujas|Santiago
13|Arca|Tulum
14|Mayta|Lima
15|Alcalde|Guadalajara
16|Evvai|São Paulo
17|Niño Gordo|Buenos Aires
18|Villa Torél|Ensenada
19|El Preferido de Palermo|Buenos Aires
20|Gran Dabbang|Buenos Aires
21|Metzi|São Paulo
22|Rafael|Lima
23|Fauna|Valle de Guadalupe
24|Afluente|Bogotá
25|Lasai|Rio de Janeiro
26|Maito|Panama City
27|Sublime|Guatemala City
28|Humo Negro|Bogotá
29|Cantina del Tigre|Panama City
30|Umi|Panama City
31|Shizen|Lima
32|Cosme|Lima
33|Julia|Buenos Aires
34|Trescha|Buenos Aires
35|Máximo|Mexico City
36|La Tapa del Coco|Panama City
37|Rosetta|Mexico City
38|Aramburu|Buenos Aires
39|Manuel|Barranquilla
40|Tributo|Quito
41|Cara de Vaca|Monterrey
42|Diacá|Guatemala City
43|Fujisawa|Santiago
44|Huniik|Mérida
45|Clara|Quito
46|Manu|Curitiba
47|Cordero|Caracas
48|Leo|Bogotá
49|Kotori|São Paulo
50|Yumcha|Santiago`,
  },
  // MICHELIN beyond Asia. The rank column holds the stars.
  {
    id: "michelin-gbi-2026", kind: "restaurant", label: "the MICHELIN Guide Great Britain & Ireland 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/gb/en/article/michelin-guide-ceremony/every-michelin-star-restaurant-in-great-britain-ireland",
    line: starLine("Great Britain & Ireland 2026"),
    rows: `3|Alain Ducasse at The Dorchester/Alain Ducasse|London
3|CORE by Clare Smyth/Core|London
3|Hélène Darroze at The Connaught/Hélène Darroze|London
3|L'Enclume|Cartmel
3|Moor Hall|Aughton
3|Restaurant Gordon Ramsay|London
3|Sketch, The Lecture Room & Library/Sketch|London
3|The Fat Duck/Fat Duck|Bray
3|The Ledbury/Ledbury|London
3|Waterside Inn/The Waterside Inn|Bray
2|A.Wong/A Wong|London
2|Alex Dilling at Hotel Café Royal/Alex Dilling|London
2|Bonheur by Matt Abé/Bonheur|London
2|Brooklands by Claude Bosi/Brooklands|London
2|Chapter One by Mickael Viljanen/Chapter One|Dublin
2|Da Terra|London
2|dede|Baltimore
2|Dinner by Heston Blumenthal/Dinner|London
2|Gymkhana|London
2|Hand and Flowers/The Hand and Flowers|Marlow
2|hide and fox|Saltwood
2|Humble Chicken|London
2|Ikoyi|London
2|Kitchen Table|London
2|Liath|Blackrock
2|Midsummer House|Cambridge
2|Opheem|Birmingham
2|Patrick Guilbaud/Restaurant Patrick Guilbaud|Dublin
2|Restaurant Andrew Fairlie/Andrew Fairlie|Auchterarder
2|Restaurant Sat Bains/Sat Bains|Nottingham
2|Restaurant Story/Story|London
2|Row on 5|London
2|Terre|Castlemartyr
2|The Clove Club/Clove Club|London
2|The Glenturret Lalique|Crieff
2|The Ritz Restaurant/The Ritz|London
2|Trivet|London
2|Ynyshir|Machynlleth
1|1887|Torridon
1|1890 by Gordon Ramsay|London
1|33 The Homend|Ledbury
1|64 Goodge Street|London
1|Àclèaf|Plymouth
1|Adam's|Birmingham
1|Akoko|London
1|alchemilla|Nottingham
1|Allium at Askham Hall/Askham Hall|Askham
1|Amaya|London
1|Ambassadors Clubhouse|London
1|Angler|London
1|AngloThai|London
1|Aniar|Galway
1|Artichoke|Amersham
1|Aulis|London
1|AVERY|Edinburgh
1|Ballyfin|Ballyfin
1|Bastible|Dublin
1|Bastion|Kinsale
1|Beach House|Oxwich
1|Behind|London
1|Ben Wilkinson at The Pass/The Pass|Horsham
1|Benares|London
1|Black Swan|Oldstead
1|Bohemia|St Helier
1|Brat|London
1|Bulrush|Bristol
1|Bybrook|Castle Combe
1|Cail Bruich|Glasgow
1|Campagne|Kilkenny
1|Caractère|London
1|Casa Fofō|London
1|Cedar Tree by Hrishikesh Desai|Brampton
1|Chestnut|Ballydehob
1|Chez Bruce|London
1|Chishuru|London
1|Condita|Edinburgh
1|Corenucopia by Clare Smyth/Corenucopia|London
1|Cornus|London
1|Cycene|London
1|Dining Room at The Goring/The Goring|London
1|Dog and Gun Inn|Skelton
1|D'Olier Street|Dublin
1|Dorian|London
1|Dysart Petersham|London
1|Elephant|Torquay
1|Elystan Street|London
1|Evelyn's Table|London
1|FIFTY TWO|Harrogate
1|Fordwich Arms|Fordwich
1|Forest Avenue|Dublin
1|Forest Side|Grasmere
1|Forge|Middleton Tyas
1|Frog by Adam Handling/Frog|London
1|Galvin La Chapelle|London
1|Gidleigh Park|Chagford
1|Glovers Alley|Dublin
1|Gorse|Cardiff
1|Grace & Savour|Hampton in Arden
1|Gravetye Manor|East Grinstead
1|Hambleton Hall|Hambleton
1|heft|Newton in Cartmel
1|Heron|Edinburgh
1|HIDE|London
1|Hinds Head|Bray
1|Home|Penarth
1|Homestead Cottage|Doolin
1|House|Ardmore
1|Interlude|Lower Beeding
1|Jamavar|London
1|John's House|Mountsorrel
1|JÖRO|Oughtibridge
1|Kerfield Arms|London
1|Killiecrankie House|Killiecrankie
1|Kitchen W8|London
1|KOL|London
1|La Trompette|London
1|Labombe by Trivet/Labombe|London
1|Lady Helen|Thomastown
1|Lake Road Kitchen|Ambleside
1|Latymer|Bagshot
1|Le Champignon Sauvage|Cheltenham
1|Legado|London
1|Lignum|Bullaun
1|Lita|London
1|Luca|London
1|Lumière|Cheltenham
1|LYLA|Edinburgh
1|Lympstone Manor|Lympstone
1|mana|Manchester
1|Maré by Rafael Cagali/Maré|Brighton
1|Martin Wishart/Restaurant Martin Wishart|Edinburgh
1|Mauro Colagreco at Raffles London at The OWO/Mauro Colagreco|London
1|Meadowsweet|Holt
1|Michael Caines at The Stafford|London
1|Morston Hall|Morston
1|Mountain|London
1|Murano|London
1|Muse by Tom Aikens/Muse|London
1|mýse|Hovingham
1|Northcote|Langho
1|Nut Tree Inn|Murcott
1|Old Stamp House|Ambleside
1|Olive Tree|Bath
1|OMA|London
1|Ormer Mayfair/Ormer|London
1|Osip|Bruton
1|Outlaw's Fish Kitchen|Port Isaac
1|OX|Belfast
1|Paul Ainsworth at No.6/Paul Ainsworth|Padstow
1|Pavyllon London/Pavyllon|London
1|Pea Porridge|Bury St Edmunds
1|Pentonbridge Inn|Penton
1|Pétrus by Gordon Ramsay/Pétrus|London
1|Pied à Terre|London
1|Pine|East Wallhouses
1|Pipe and Glass|South Dalton
1|Plates London/Plates|London
1|Portland|London
1|Quilon|London
1|Restaurant Gordon Ramsay High|London
1|Restaurant Hywel Jones by Lucknam Park/Restaurant Hywel Jones|Colerne
1|Restaurant Twenty-Two/Twenty-Two|Cambridge
1|River Café/The River Café|London
1|Rogan & Co|Cartmel
1|Roots|York
1|Sabor|London
1|Shaun Rankin at Grantley Hall|Ripon
1|Skof|Manchester
1|Sollip|London
1|Sō–Lō/So-Lo|Aughton
1|SOLSTICE BY KENNY ATKINSON/Solstice|Newcastle upon Tyne
1|Sosban & The Old Butchers|Menai Bridge
1|SOURCE at Gilpin Hotel/Source|Bowness-on-Windermere
1|St. Barts/St Barts|London
1|St. JOHN/St John|London
1|Star Inn at Harome/The Star Inn|Harome
1|Stark|East Mersea
1|Starling|Esher
1|Sushi Kanesaka|London
1|The Angel|Hetton
1|The Barn|Aughton
1|The Bishop's Buttery|Cashel
1|The Boat|Lichfield
1|The Coach|Marlow
1|The Cottage in the Wood|Braithwaite
1|The Cross|Kenilworth
1|The Dining Room|Malmesbury
1|The Harwood Arms/Harwood Arms|London
1|The Kitchin|Edinburgh
1|The Morrison Room|Maynooth
1|The Muddlers Club|Belfast
1|The Neptune|Hunstanton
1|The Ninth|London
1|The Oak Room|Adare
1|The Peat Inn|Peat Inn
1|The Pullman|Galway
1|The Royal Oak|Whatcote
1|The Samling|Ambleside
1|The Sportsman|Seasalter
1|The Tudor Pass|Egham
1|The White Swan|Fence
1|The Whitebrook|Whitebrook
1|The Wilderness|Birmingham
1|Timberyard|Edinburgh
1|Tom Brown at The Capital|London
1|Trinity|London
1|Trishna|London
1|Ugly Butterfly by Adam Handling/Ugly Butterfly|Newquay
1|Umu|London
1|Unalome by Graeme Cheevers/Unalome|Glasgow
1|Upstairs by Tom Shepherd|Lichfield
1|Variety Jones|Dublin
1|Veeraswamy|London
1|Vraic|Vale
1|Walnut Tree|Llanddewi Skirrid
1|Wild Honey St James/Wild Honey|London
1|Wilsons|Bristol
1|Winteringham Fields|Winteringham
1|Woven by Adam Smith/Woven|Ascot`,
  },
  {
    id: "michelin-pt-2026", kind: "restaurant", label: "the MICHELIN Guide Portugal 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/en/article/michelin-guide-ceremony/All%20MICHELIN-Starred%20Restaurants%20in%20Portugal%202026",
    line: starLine("Portugal 2026"),
    rows: `2|Vila Joya|Albufeira
2|Il Gallo d'Oro|Funchal
2|Casa de Chá da Boa Nova|Leça da Palmeira
2|Henrique Sá Pessoa|Lisbon
2|Belcanto|Lisbon
2|Fifty Seconds|Lisbon
2|Ocean|Porches
2|Antiqvvm|Porto
2|The Yeatman/The Yeatman Gastronomic Restaurant|Vila Nova de Gaia
1|Gusto by Heinz Beck/Gusto|Almancil
1|Largo do Paço|Amarante
1|Palatial|Braga
1|G Pousada|Bragança
1|Fortaleza do Guincho|Cascais
1|Kappo|Cascais
1|A Cozinha do Paço|Évora
1|Alameda|Faro
1|Desarma|Funchal
1|William|Funchal
1|A Cozinha|Guimarães
1|Bon Bon|Lagoa
1|2Monkeys|Lisbon
1|CURA|Lisbon
1|Encanto|Lisbon
1|EPUR|Lisbon
1|Feitoria|Lisbon
1|Grenache|Lisbon
1|Kabuki Lisboa/Kabuki|Lisbon
1|Kanazawa|Lisbon
1|Loco|Lisbon
1|Marlene|Lisbon
1|SÁLA de João Sá/SÁLA|Lisbon
1|YŌSO/Yoso|Lisbon
1|MAPA|Montemor-o-Novo
1|Mesa de Lemos|Passos de Silgueiros
1|Schistó|Peso da Régua
1|Vista|Portimão
1|Blind|Porto
1|dop/DOP|Porto
1|Éon|Porto
1|Euskalduna Studio|Porto
1|Gastro by Elemento/Elemento|Porto
1|In Diferente|Porto
1|Pedro Lemos|Porto
1|Le Monument|Porto
1|Vila Foz|Porto
1|Herdade do Esporão|Reguengos de Monsaraz
1|Ó Balcão|Santarém
1|Lab by Sergi Arola|Sintra
1|Midori|Sintra
1|A Ver Tavira|Tavira
1|Oculto|Vila do Conde
1|Vinha|Vila Nova de Gaia`,
  },
  {
    id: "michelin-pl-2026", kind: "restaurant", label: "the MICHELIN Guide Poland 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/pl/en/article/michelin-guide-ceremony/the-full-list-of-michelin-star-restaurants-in-poland",
    line: starLine("Poland 2026"),
    rows: `2|Bottiglieria 1881|Kraków
1|Alon Omakase|Warsaw
1|Arco by Paco Pérez/Arco|Gdańsk
1|BABA|Wrocław
1|Giewont|Kościelisko
1|hub.praga|Warsaw
1|Most|Wrocław
1|Muga|Poznań
1|NUTA|Warsaw
1|Rozbrat 20|Warsaw
1|Steampunk|Pszczyna`,
  },
  {
    id: "michelin-ca-2026", kind: "restaurant", label: "the MICHELIN Guide California 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/us/en/article/michelin-guide-ceremony/guide-michelin-california",
    line: starLine("California 2026"),
    rows: `3|SingleThread|Healdsburg
3|Providence|Los Angeles
3|Addison|San Diego
3|Atelier Crenn|San Francisco
3|Benu|San Francisco
3|Californios|San Francisco
3|Quince|San Francisco
3|Enclos|Sonoma
3|Somni|West Hollywood
3|The French Laundry/French Laundry|Yountville
2|Aubergine|Carmel-by-the-Sea
2|Vespertine|Culver City
2|Harbor House Inn/Harbor House|Elk
2|Hayato|Los Angeles
2|Kato|Los Angeles
2|Commis|Oakland
2|Acquerello|San Francisco
2|Birdsong|San Francisco
2|Kiln|San Francisco
2|Lazy Bear|San Francisco
2|Saison|San Francisco
2|Sons & Daughters|San Francisco
2|Mélisse|Santa Monica
1|Selby's|Atherton
1|Miura|Beverly Hills
1|Nozawa Bar|Beverly Hills
1|Auro|Calistoga
1|Jeune et Jolie|Carlsbad
1|Lilo|Carlsbad
1|Chez Noir|Carmel-by-the-Sea
1|Pasta Bar|Encino
1|Shin Sushi|Encino
1|Cyrus|Geyserville
1|Troubadour|Healdsburg
1|R.O. Rebel Omakase/Rebel Omakase|Laguna Beach
1|Lucien|La Jolla
1|Heritage|Long Beach
1|Bell's|Los Alamos
1|Corridor 109|Los Angeles
1|Holbox|Los Angeles
1|Kali|Los Angeles
1|KOJIMA|Los Angeles
1|Lielle|Los Angeles
1|Meteora|Los Angeles
1|Mori Nozomi|Los Angeles
1|N Naka|Los Angeles
1|Orsa & Winston|Los Angeles
1|Osteria Mozza|Los Angeles
1|Restaurant Ki|Los Angeles
1|Sushi Kaneyoshi|Los Angeles
1|Caruso's|Montecito
1|Sun Moon Studio|Oakland
1|Protégé|Palo Alto
1|Six Test Kitchen|Paso Robles
1|The Restaurant at JUSTIN|Paso Robles
1|Auberge du Soleil|Rutherford
1|Localis|Sacramento
1|The Kitchen|Sacramento
1|Press|St. Helena
1|Madcap|San Anselmo
1|Soichi|San Diego
1|7 Adams|San Francisco
1|Angler SF/Angler|San Francisco
1|Hilda and Jesse|San Francisco
1|Kin Khao|San Francisco
1|Mister Jiu's|San Francisco
1|Naides|San Francisco
1|Nari|San Francisco
1|Niku Steakhouse|San Francisco
1|Nisei|San Francisco
1|San Ho Won|San Francisco
1|Sorrel|San Francisco
1|Ssal|San Francisco
1|State Bird Provisions|San Francisco
1|The Progress|San Francisco
1|Wolfsbane|San Francisco
1|Wakuriya|San Mateo
1|Silvers Omakase|Santa Barbara
1|Citrin|Santa Monica
1|Seline|Santa Monica
1|Plumed Horse|Saratoga
1|Sushi Inaba|Torrance
1|The Village Pub|Woodside`,
  },
  {
    id: "michelin-es-2026", kind: "restaurant", label: "the MICHELIN Guide Spain 2026", year: 2026, weight: 3,
    group: "michelin-es",
    url: "https://guide.michelin.com/gb/en/article/michelin-guide-ceremony/all-michelin-star-restaurants-in-spain-2026-the-full-list",
    line: starLine("Spain 2026"),
    rows: `3|Casa Marcial|Arriondas
3|ABaC|Barcelona
3|Cocina Hermanos Torres|Barcelona
3|Disfrutar|Barcelona
3|Lasarte|Barcelona
3|Atrio|Cáceres
3|Noor|Córdoba
3|Quique Dacosta|Dénia
3|Akelaŕe/Akelarre|San Sebastián
3|Arzak|San Sebastián
3|Aponiente|El Puerto de Santa María
3|El Celler de Can Roca|Girona
3|Azurmendi|Larrabetzu
3|Martín Berasategui|Lasarte-Oria
3|DiverXO|Madrid
3|Cenador de Amós|Villaverde de Pontones
2|El Rincón de Juan Carlos|Adeje
2|Maralba|Almansa
2|Aleia|Barcelona
2|Enigma|Barcelona
2|Cinc Sentits|Barcelona
2|Enoteca Paco Pérez|Barcelona
2|Mont Bar|Barcelona
2|La Boscana|Bellvís
2|Voro|Canyamel
2|Alevante|Chiclana de la Frontera
2|L'Escaleta|Cocentaina
2|Bo.TiC|Corçà
2|Venta Moncalvillo|Daroca de Rioja
2|Amelia by Paulo Airaudo/Amelia|San Sebastián
2|Cabaña Buenavista|El Palmar
2|Mugaritz|Errenteria
2|El Portal de Echaurren|Ezcaray
2|M.B|Guía de Isora
2|LÚ Cocina y Alma|Jerez de la Frontera
2|Miramar|Llançà
2|Coque|Madrid
2|Deessa|Madrid
2|DSTAgE|Madrid
2|Paco Roncero|Madrid
2|Ramón Freixa Atelier|Madrid
2|Smoked Room|Madrid
2|Skina|Marbella
2|Culler de Pau|O Grove
2|Les Cols|Olot
2|Pepe Vieira|Raxó
2|Bardal|Ronda
2|Retiro da Costiña|Santa Comba
2|Iván Cerdeño|Toledo
2|El Molino de Urdániz|Urdaitz
2|El Poblet|València
2|Ricard Camarena|València
2|BonAmb|Xàbia
1|Ibaya|Soldeu
1|Árbore da Veira|A Coruña
1|Donaire|Adeje
1|Haydée by Víctor Suárez|Adeje
1|Il Bocconcino by Royal Hideaway|Adeje
1|Nub|Adeje
1|San-Hô|Adeje
1|Callizo|Ainsa
1|Baeza & Rufete|Alicante
1|Ababol|Albacete
1|Mesón Sabor Andaluz|Alcalá del Valle
1|Citrus del Tancat|Alcanar
1|Atalaya|Alcossebre
1|Boroa|Amorebieta-Etxano
1|La Revelía|Amorebieta-Etxano
1|Solana|Ampuero
1|Ansils|Anciles
1|L'Aliança d'Anglès|Anglès
1|Les Magnòlies|Arbúcies
1|El Corral del Indianu|Arriondas
1|Barro|Ávila
1|Etxebarri/Asador Etxebarri|Axpe
1|Txispa|Axpe
1|Vandelvira|Baeza
1|Alkimia|Barcelona
1|Angle|Barcelona
1|Atempo|Barcelona
1|Caelis|Barcelona
1|COME by Paco Méndez|Barcelona
1|Dos Palillos|Barcelona
1|Fishølogy|Barcelona
1|Hisop|Barcelona
1|Hofmann|Barcelona
1|Kamikaze|Barcelona
1|Koy Shunka|Barcelona
1|MAE Barcelona|Barcelona
1|Moments|Barcelona
1|Prodigi|Barcelona
1|Quirat|Barcelona
1|SCAPAR|Barcelona
1|Slow & Low|Barcelona
1|Suto|Barcelona
1|Teatro kitchen & bar/Teatro|Barcelona
1|Via Veneto|Barcelona
1|As Garzas|Barizo
1|El Ermitaño|Benavente
1|Raúl Resino|Benicarló
1|Casa Bernardi|Benissa
1|Islares|Bilbao
1|Mina|Bilbao
1|Nerua Guggenheim Bilbao/Nerua|Bilbao
1|Ola Martín Berasategui|Bilbao
1|Zarate|Bilbao
1|Cobo Evolución|Burgos
1|Ricardo Temiño|Burgos
1|Código de Barra|Cádiz
1|Mare|Cádiz
1|Can Jubany|Calldetenes
1|Audrey's|Calp
1|Beat|Calp
1|Orobianco|Calp
1|Yayo Daporta|Cambados
1|Can Bosch|Cambrils
1|Rincón de Diego|Cambrils
1|Canfranc Express|Canfranc-Estación
1|Pico Velasco|Carasa
1|Origen|Carcaixent
1|Magoga|Cartagena
1|Oba|Casas-Ibáñez
1|Emporium|Castelló d'Empúries
1|Lera|Castroverde de Campos
1|Choco|Córdoba
1|ReComiendo|Córdoba
1|Quatre Molins|Cornudella de Montsant
1|Casas Colgadas Restaurante|Cuenca
1|Peix & Brases|Dénia
1|Garena|Dima
1|iBAi by Paulo Airaudo/iBAi|San Sebastián
1|Itzuli|San Sebastián
1|Kokotxa|San Sebastián
1|La Gaia|Ibiza
1|Omakase by Walt|Ibiza
1|La Costa|El Ejido
1|Tresmacarrons|El Masnou
1|La Finca|Elche
1|Sa Clastra|Es Capdellà
1|Terra|Fisterra
1|Sollo|Fuengirola
1|Andra Mari|Galdakao
1|Elkano|Getaria
1|Auga|Gijón
1|Marcos|Gijón
1|Malena|Gimenells
1|Divinum|Girona
1|Massana|Girona
1|Faralá|Granada
1|La Fonda Xesc|Gombrèn
1|Nublo|Haro
1|Alameda|Hondarribia
1|La Bicicleta|Hoznayo
1|Lillas Pastia|Huesca
1|Tatau|Huesca
1|El Bohío|Illescas
1|Bagá|Jaén
1|Dama Juana|Jaén
1|Malak|Jaén
1|Radis|Jaén
1|Mantúa|Jerez de la Frontera
1|El Xato|La Nucia
1|Ca l'Enric|La Vall de Bianya
1|Eneko|Larrabetzu
1|Muxgo|Las Palmas de Gran Canaria
1|Poemas by Hermanos Padrón|Las Palmas de Gran Canaria
1|Tabaiba|Las Palmas de Gran Canaria
1|Cocinandos|León
1|Pablo|León
1|Els Tinars|Llagostera
1|El Retiro|Llanes
1|Andreu Genestra|Llucmajor
1|Ajonegro|Logroño
1|Ikaro|Logroño
1|Kiro Sushi|Logroño
1|Ochando|Los Rosales
1|A'Barra|Madrid
1|CEBO|Madrid
1|Chispa Bistró|Madrid
1|Clos Madrid|Madrid
1|Corral de la Morería Gastronómico/Corral de la Morería|Madrid
1|Desde 1911|Madrid
1|El Invernadero|Madrid
1|EMi|Madrid
1|Èter|Madrid
1|Gaytán|Madrid
1|Gofio|Madrid
1|La Tasquería|Madrid
1|OSA|Madrid
1|Pabú|Madrid
1|Quimbaya|Madrid
1|RavioXO|Madrid
1|Ricardo Sanz Wellington|Madrid
1|Saddle|Madrid
1|Santerra|Madrid
1|Sen Omakase|Madrid
1|Toki|Madrid
1|Ugo Chan|Madrid
1|VelascoAbellà|Madrid
1|Yugo The Bunker|Madrid
1|Blossom|Málaga
1|José Carlos García|Málaga
1|Kaleja|Málaga
1|Palodú|Málaga
1|BACK|Marbella
1|Messina|Marbella
1|Nintai|Marbella
1|La Botica de Matapozuelos|Matapozuelos
1|Alejandro Serrano|Miranda de Ebro
1|Erre de Roca|Miranda de Ebro
1|Los Guayres|Mogán
1|Bakea|Mungia
1|Almo de Juan Guillamón|Murcia
1|Frases|Murcia
1|Fusion19|Muro
1|La Lobita|Navaleno
1|Sala|Olost
1|Casa Pepa|Ondara
1|Llavor|Oropesa del Mar
1|Ferpel Gastronómico|Ortiguera
1|Ceibe|Ourense
1|Nova|Ourense
1|Miguel González|Ourense
1|NM|Oviedo
1|O'Pazo|Padrón
1|DINS Santi Taura|Palma
1|Marc Fosh|Palma
1|Zaranda|Palma
1|Es Fum|Palmanova
1|Europa|Pamplona
1|Kabo|Pamplona
1|Rodero|Pamplona
1|La Aquarela|Patalavaca
1|Ambivium|Peñafiel
1|Castell Peralada|Peralada
1|Taste 1973|Playa de las Américas
1|Kamezí|Playa Blanca
1|Mu•na|Ponferrada
1|Eirado|Pontevedra
1|Voramar|Portbou
1|Maca de Castro|Port d'Alcúdia
1|Ancestral|Pozuelo de Alarcón
1|Casa Gerardo|Prendes
1|El Taller Seve Díaz|Puerto de la Cruz
1|Taller Arzuaga|Quintanilla de Onésimo
1|Ayalga|Ribadesella
1|Els Casals|Sagàs
1|Arrels|Sagunt
1|En la Parra|Salamanca
1|Víctor Gutiérrez|Salamanca
1|Real Balneario|Salinas
1|Deliranto|Salou
1|Simposio|San Antonio de Benagéber
1|Monte|San Feliz
1|Montia|San Lorenzo de El Escorial
1|Solla|San Salvador de Poio
1|L'Ó|Sant Fruitós de Bages
1|Unic|Sant Josep de sa Talaia
1|Esperit Roca|Sant Julià de Ramis
1|Casa Nova|Sant Martí Sarroca
1|Lluerna|Santa Coloma de Gramenet
1|ARREA!|Santa Cruz de Campezo
1|Casona del Judío|Santander
1|El Serbal|Santander
1|A Tafona|Santiago de Compostela
1|Casa Marcelo|Santiago de Compostela
1|Simpar|Santiago de Compostela
1|La Era de los Nogales|Sardas
1|Refectorio|Sardón de Duero
1|Abantal|Seville
1|Cañabota|Seville
1|El Doncel|Sigüenza
1|El Molino de Alcuneza|Sigüenza
1|Vértigo|Sober
1|Béns d'Avall|Sóller
1|Fogony|Sort
1|Raíces-Carlos Maldonado|Talavera de la Reina
1|Casa Rubén|Tella
1|Ama|Tolosa
1|Epílogo|Tomelloso
1|Coto de Quevedo Evolución|Torre de Juan Abad
1|Retama|Torrenueva
1|Regueiro|Tox
1|Hospedería El Batán|Tramacastilla
1|L'Antic Molí|Ulldecona
1|Les Moles|Ulldecona
1|La Casa de Manolo Franco|Valdemorillo
1|Chirón|Valdemoro
1|Fierro|València
1|Fraula|València
1|Kaido Sushi Bar|València
1|La Salita|València
1|Lienzo|València
1|Riff|València
1|Cal Paradís|Vall d'Alba
1|Alquimia – Laboratorio/Alquimia|Valladolid
1|Trigo|Valladolid
1|Casa Arcas|Villanova
1|Maruja Limón|Vigo
1|Silabario|Vigo
1|Rubén Miralles|Vinaròs
1|Tula|Xàbia
1|Villa Retiro|Xerta
1|Barahonda|Yecla
1|Gente Rara|Zaragoza
1|La Prensa|Zaragoza
1|Versátil|Zarza de Granadilla`,
  },
  {
    // Every two- and three-star table, and the one-stars in the cities people live in and visit most (Paris, Lyon,
    // Marseille, Nice, Bordeaux, Lille, Toulouse, Strasbourg, Nantes, Montpellier, Monaco, the Riviera and the Alps).
    id: "michelin-fr-2026", kind: "restaurant", label: "the MICHELIN Guide France 2026 (top tables and big cities)", year: 2026, weight: 3,
    url: "https://guide.michelin.com/us/en/article/news-and-views/michelin-star-restaurants-france-full-list",
    line: starLine("France 2026"),
    rows: `3|Le Clos des Sens|Annecy
3|L'Oustau de Baumanière|Les Baux-de-Provence
3|La Villa Madie|Cassis
3|La Table du Castellet|Le Castellet
3|Maison Lameloise|Chagny
3|Le 1947 à Cheval Blanc/Le 1947|Courchevel
3|Les Prés d'Eugénie - Michel Guérard/Les Prés d'Eugénie|Eugénie-les-Bains
3|Auberge du Vieux Puits|Fontjoncouse
3|La Marine|L'Herbaudière
3|Les Morainières|Jongieux
3|AM par Alexandre Mazzia|Marseille
3|Le Petit Nice|Marseille
3|Flocons de Sel|Megève
3|Mirazur|Menton
3|Le Louis XV - Alain Ducasse à l'Hôtel de Paris/Le Louis XV|Monaco
3|Troisgros - Le Bois sans Feuilles/Troisgros|Ouches
3|Kei|Paris
3|Plénitude - Cheval Blanc Paris/Plénitude|Paris
3|Arpège|Paris
3|Alléno Paris au Pavillon Ledoyen/Alléno Paris/Pavillon Ledoyen|Paris
3|Le Cinq|Paris
3|Épicure|Paris
3|Le Gabriel - La Réserve Paris/Le Gabriel|Paris
3|Pierre Gagnaire|Paris
3|Le Pré Catelan|Paris
3|Assiette Champenoise|Reims
3|Christopher Coutanceau|La Rochelle
3|Restaurant Marcon|Saint-Bonnet-le-Froid
3|Le Coquillage|Saint-Méloir-des-Ondes
3|La Vague d'Or - Cheval Blanc St-Tropez/La Vague d'Or|Saint-Tropez
3|Pic|Valence
2|Maison Benoît Vidal|Annecy
2|Cyril Attrazic|Aumont-Aubrac
2|Christophe Hay - Fleur de Loire/Christophe Hay|Blois
2|Lalique|Bommes
2|La Table des Amis|Bonnieux
2|Maison Nouvelle|Bordeaux
2|L'Observatoire du Gabriel|Bordeaux
2|Le Pressoir d'Argent - Gordon Ramsay/Le Pressoir d'Argent|Bordeaux
2|La Table de Christophe Dufossé|Busnes
2|La Villa Archange|Le Cannet
2|La Table de Franck Putelat|Carcassonne
2|Frédéric Doucet|Charolles
2|Serge Vieira|Chaudes-Aigues
2|Ekaitza|Ciboure
2|Le Pré - Xavier Beaudiment/Le Pré|Clermont-Ferrand
2|Paul Bocuse|Collonges-au-Mont-d'Or
2|JY'S|Colmar
2|Baumanière 1850|Courchevel
2|Le Sarkara|Courchevel
2|Sylvestre Wahid - Les Grandes Alpes/Sylvestre Wahid|Courchevel
2|William Frachot|Dijon
2|La Chèvre d'Or|Èze
2|Michel Kayser - Restaurant Alexandre/Michel Kayser|Garons
2|Auberge de l'Ill|Illhaeusern
2|La Côte Saint-Jacques|Joigny
2|La Table d'Olivier Nasti|Kaysersberg
2|Bulle d'Osier|Langres
2|La Merise|Laubach
2|Mère Brazier|Lyon
2|Le Neuvième Art|Lyon
2|Takao Takano|Lyon
2|La Grenouillère|La Madelaine-sous-Montreuil
2|Rozó|Marcq-en-Barœul
2|La Grand'Vigne - Les Sources de Caudalie/La Grand'Vigne|Martillac
2|L'Abysse Monte-Carlo|Monaco
2|Les Ambassadeurs by Christophe Cussac|Monaco
2|Blue Bay Marcel Ravin/Blue Bay|Monaco
2|La Table Lionel Giraud|Narbonne
2|Flaveur|Nice
2|Duende|Nîmes
2|La Fourchette des Ducs|Obernai
2|Hakuba|Paris
2|Restaurant Le Meurice Alain Ducasse/Le Meurice|Paris
2|Sushi Yoshinaga|Paris
2|L'Ambroisie|Paris
2|Alliance|Paris
2|Guy Savoy/Restaurant Guy Savoy|Paris
2|Marsan par Hélène Darroze/Marsan|Paris
2|David Toutain|Paris
2|Le Jules Verne|Paris
2|L'Abysse Paris/L'Abysse|Paris
2|Le Clarence|Paris
2|Le Grand Restaurant - Jean-François Piège/Le Grand Restaurant|Paris
2|L'Orangerie|Paris
2|La Scène|Paris
2|Le Taillevent/Taillevent|Paris
2|Table - Bruno Verjus/Table|Paris
2|Virtus|Paris
2|Blanc|Paris
2|L'Oiseau Blanc|Paris
2|Maison Rostang|Paris
2|Anne de Bretagne|La Plaine-sur-Mer
2|L'Auberge des Glazicks|Plomodiern
2|Casadelmar|Porto-Vecchio
2|Le Skiff Club|Pyla-sur-Mer
2|La Voile - La Réserve Ramatuelle/La Voile|Ramatuelle
2|Arbane|Reims
2|Le Parc Les Crayères|Reims
2|Racine|Reims
2|La Table de Pavie|Saint-Émilion
2|Maison Ronan Kervarrec|Saint-Grégoire
2|René et Maxime Meilleur|Saint-Martin-de-Belleville
2|Cédric Burtin|Saint-Rémy
2|L'Auberge de Saint-Rémy - Fanny Rey & Jonathan Wahid/L'Auberge de Saint-Rémy|Saint-Rémy-de-Provence
2|La Côte d'Or|Saulieu
2|L'Auberge de Montmin|Talloires-Montmin
2|Jean Sulpice|Talloires-Montmin
2|Py-r|Toulouse
2|Maison Aribert|Uriage-les-Bains
2|La Table de Yoann Conte|Veyrier-du-Lac
2|La Pyramide - Maison Henriroux/La Pyramide|Vienne
2|Le Corot|Ville-d'Avray
2|Georges Blanc|Vonnas
2|Villa René Lalique|Wingen-sur-Moder
1|L'Esquisse|Annecy
1|La Rotonde des Trésoms|Annecy
1|Le Baudelaire|Paris
1|Espadon|Paris
1|Granite|Paris
1|Jin|Paris
1|Maison Ruggieri Palais Royal/Maison Ruggieri|Paris
1|Nhome|Paris
1|Omar Dhiab|Paris
1|Pantagruel|Paris
1|Le Tout-Paris|Paris
1|Accents Table Bourse|Paris
1|Fleur de Pavé|Paris
1|Frenchie|Paris
1|Pur' - Jean-François Rouquette/Pur'|Paris
1|Shabour|Paris
1|Sushi B|Paris
1|Anne|Paris
1|Datil|Paris
1|Aldehyde|Paris
1|Restaurant H|Paris
1|Le Sergent Recruteur|Paris
1|AT|Paris
1|Baieta|Paris
1|Mavrommatis|Paris
1|Sola|Paris
1|Solstice|Paris
1|Tour d'Argent/La Tour d'Argent|Paris
1|Armani Ristorante|Paris
1|Quinsou|Paris
1|Relais Louis XIII|Paris
1|Yoshinori|Paris
1|Ze Kitchen Galerie|Paris
1|Aida|Paris
1|Auguste|Paris
1|Divellec|Paris
1|ES|Paris
1|Gaya par Pierre Gagnaire/Gaya|Paris
1|HANADA|Paris
1|Nakatani|Paris
1|Pertinence|Paris
1|Prévelle|Paris
1|Tomy & Co|Paris
1|Le Violon d'Ingres|Paris
1|Akrame|Paris
1|Apicius|Paris
1|L'Arôme|Paris
1|L'Atelier de Joël Robuchon - Étoile/L'Atelier de Joël Robuchon|Paris
1|114, Faubourg|Paris
1|Contraste|Paris
1|Galanga|Paris
1|Le George|Paris
1|Héritages|Paris
1|Il Carpaccio|Paris
1|Imperial Treasure|Paris
1|Irwin|Paris
1|Jean Imbert au Plaza Athénée|Paris
1|Lasserre|Paris
1|Lucas Carton|Paris
1|Maison Dubois|Paris
1|Monsieur Dior by Yannick Alléno/Monsieur Dior|Paris
1|Onor|Paris
1|Origines Restaurant/Origines|Paris
1|Pavyllon Paris/Pavyllon|Paris
1|Trente-Trois|Paris
1|NESO|Paris
1|Amâlia|Paris
1|Automne|Paris
1|FIEF|Paris
1|Géosmine|Paris
1|Qui Plume la Lune|Paris
1|Septime|Paris
1|Vaisseau|Paris
1|MoSuke|Paris
1|Chakaiseiki Akiyoshi|Paris
1|Neige d'Été|Paris
1|Pilgrim|Paris
1|Alan Geaam|Paris
1|L'Archeste|Paris
1|Astrance|Paris
1|Bellefeuille - Saint James Paris/Bellefeuille|Paris
1|Comice|Paris
1|Don Juan II|Paris
1|Geoélia|Paris
1|La Grande Cascade|Paris
1|Nomicos|Paris
1|Ōrtensia|Paris
1|Pages|Paris
1|Substance|Paris
1|Zostera|Paris
1|Agapé|Paris
1|Anona|Paris
1|Épisodes|Paris
1|Le Faham|Paris
1|Frédéric Simonin|Paris
1|Jacques Faussat|Paris
1|Mallory Gabsi|Paris
1|Oxte|Paris
1|La Scène Thélème|Paris
1|L'Arcane|Paris
1|Sushi Shunei|Paris
1|L'Atelier des Augustins|Lyon
1|Au 14 Février|Lyon
1|Burgundy by Matthieu|Lyon
1|Circle|Lyon
1|Les Loges|Lyon
1|Miraflores|Lyon
1|Ombellule|Lyon
1|Prairial|Lyon
1|Rustique|Lyon
1|Têtedoie|Lyon
1|Auffo|Marseille
1|Belle de Mars|Marseille
1|Une Table, au Sud|Marseille
1|Les Agitateurs|Nice
1|L'Aromate|Nice
1|Le Chantecler|Nice
1|Épicentre|Nice
1|JAN|Nice
1|ONICE|Nice
1|Racines - Bruno Cirino/Racines|Nice
1|Amicis|Bordeaux
1|Cent33|Bordeaux
1|L'Oiseau Bleu|Bordeaux
1|Le Pavillon des Boulevards|Bordeaux
1|Ressources|Bordeaux
1|Soléna|Bordeaux
1|La Table d'Hôtes - Le Quatrième Mur/La Table d'Hôtes|Bordeaux
1|Tentazioni|Bordeaux
1|Ginko|Lille
1|Pureté|Lille
1|Le Restaurant du Cerisier|Lille
1|Acte 2 Yannick Delpech|Toulouse
1|Agapes|Toulouse
1|L'Écorce|Toulouse
1|Michel Sarran|Toulouse
1|SEPT|Toulouse
1|Stéphane Tournié - Les Jardins de l'Opéra/Stéphane Tournié|Toulouse
1|Au Crocodile|Strasbourg
1|de:ja|Strasbourg
1|1741|Strasbourg
1|Les Funambules|Strasbourg
1|Guillaume Scheer - Les Plaisirs Gourmands/Guillaume Scheer|Strasbourg
1|Umami|Strasbourg
1|L'Atlantide 1874 - Maison Guého/L'Atlantide 1874|Nantes
1|Les Cadets|Nantes
1|Freia|Nantes
1|LuluRouget|Nantes
1|Le Manoir de la Régate|Nantes
1|Omija|Nantes
1|Ébullition|Montpellier
1|Jardin des Sens|Montpellier
1|Leclere|Montpellier
1|Pastis Restaurant/Pastis|Montpellier
1|Reflet d'Obione|Montpellier
1|La Réserve Rimbaud|Montpellier
1|Elsa Marcel Ravin/Elsa|Monaco
1|Le Grill|Monaco
1|Pavyllon Monte-Carlo|Monaco
1|Robuchon Monaco|Monaco
1|La Table d'Antonio Salvatore au Rampoldi|Monaco
1|La Palme d'Or|Cannes
1|Le Millénaire|Reims
1|L'Impertinent|Biarritz
1|La Table d'Aurélien Largeau|Biarritz
1|Arnaud Donckele & Maxime Frédéric at Louis Vuitton|Saint-Tropez
1|Colette|Saint-Tropez
1|La Terrasse - Cheval Blanc St-Tropez/La Terrasse|Saint-Tropez
1|Alpage|Courchevel
1|L'Altitude|Courchevel
1|Le Chabichou by Stéphane Buron/Le Chabichou|Courchevel
1|Le Farçon|Courchevel
1|La Table de l'Alpaga|Megève
1|Vous|Megève`,
  },
  {
    // Every two- and three-star table, and one-stars in the big cities, the Amalfi Coast, Capri, Taormina and Cortina.
    id: "michelin-it-2027", kind: "restaurant", label: "the MICHELIN Guide Italy 2027 (top tables and big cities)", year: 2027, weight: 3,
    url: "https://www.cookist.it/ristoranti-stellati-michelin-2027-lelenco-completo-in-italia-regione-per-regione/",
    line: starLine("Italy 2027"),
    rows: `3|Piazza Duomo|Alba
3|Atelier Moessmer Norbert Niederkofler/Atelier Moessmer|Brunico
3|Da Vittorio|Brusaporto
3|Reale|Castel di Sangro
3|Enoteca Pinchiorri|Florence
3|Enrico Bartolini al Mudec/Enrico Bartolini|Milan
3|Osteria Francescana|Modena
3|Villa Crespi|Orta San Giulio
3|La Pergola|Rome
3|Le Calandre|Rubano
3|Dal Pescatore|Runate
3|La Rei Natura by Michelangelo Mammoliti/La Rei Natura|Serralunga d'Alba
3|Casa Perbellini 12 Apostoli/Casa Perbellini|Verona
2|Antica Corona Reale|Cervere
2|Locanda Sant'Uffizio Enrico Bartolini/Locanda Sant'Uffizio|Cioccaro
2|Villa Elena|Bergamo
2|Villa Feltrinelli|Gargnano
2|D'O|Cornaredo
2|Seta by Antonio Guida/Seta|Milan
2|Andrea Aprea|Milan
2|Verso Capitaneo|Milan
2|Terra The Magic Place/Terra|Sarentino
2|Castel fine dining|Tirolo
2|Antica Osteria Cera|Lughetto
2|Glam Enrico Bartolini/Glam|Venice
2|La Peca|Lonigo
2|Famiglia Rana|Oppeano
2|Harry's Piccolo|Trieste
2|Agli Amici|Godia
2|Magnolia|Longiano
2|Al Gatto Verde|Modena
2|Caino|Montemerano
2|Il Piccolo Principe|Viareggio
2|Arnolfo|Colle di Val d'Elsa
2|Campo del Drago|Montalcino
2|Uliassi|Senigallia
2|Madonnina del Pescatore|Marzocca
2|Il Pagliaccio|Rome
2|Acquolina|Rome
2|Enoteca La Torre|Rome
2|Orma Roma/Orma|Rome
2|Pascucci al Porticciolo|Fiumicino
2|Krèsios|Telese
2|Taverna Estia|Brusciano
2|L'Olivo|Anacapri
2|Piazzetta Milù|Castellammare di Stabia
2|daní maison|Ischia
2|George Restaurant|Naples
2|Torre del Saracino|Vico Equense
2|La Madia|Licata
2|St. George by Heinz Beck|Taormina
2|I Tenerumi|Isola Vulcano
2|Duomo|Ragusa
1|Cracco in Galleria/Cracco|Milan
1|Berton|Milan
1|Sadler|Milan
1|Contraste|Milan
1|Iyo|Milan
1|Il Luogo Aimo e Nadia/Il Luogo di Aimo e Nadia|Milan
1|Sine by Di Pinto|Milan
1|Moebius Sperimentale/Moebius|Milan
1|Iyo Kaiseki|Milan
1|Anima|Milan
1|Procaccini|Milan
1|Abba|Milan
1|Horto|Milan
1|Joia|Milan
1|Pulejo|Rome
1|INEO|Rome
1|Pipero Roma/Pipero|Rome
1|Il Convivio Troiani|Rome
1|Per Me Giulio Terrinoni|Rome
1|Achilli al Parlamento|Rome
1|Imàgo|Rome
1|Moma|Rome
1|La Terrazza|Rome
1|Marco Martini Restaurant|Rome
1|Aroma|Rome
1|All'Oro|Rome
1|Glass Hostaria|Rome
1|Zia|Rome
1|Idylio by Apreda|Rome
1|Atto di Vito Mollica|Florence
1|Luca's by Paulo Airaudo|Florence
1|Gucci Osteria da Massimo Bottura/Gucci Osteria|Florence
1|Il Palagio|Florence
1|Borgo San Jacopo|Florence
1|Saporium Firenze/Saporium|Florence
1|ARIA|Naples
1|Veritas|Naples
1|Il Ristorante Alain Ducasse Napoli|Naples
1|Quadri|Venice
1|Local|Venice
1|Oro Restaurant|Venice
1|Wistèria|Venice
1|Andrea Larossa|Turin
1|Condividere|Turin
1|Del Cambio|Turin
1|Vintage 1997|Turin
1|Piano35|Turin
1|I Portici|Bologna
1|Il Marin|Genoa
1|San Giorgio|Genoa
1|Iris Ristorante|Verona
1|Il Desco|Verona
1|Mec Restaurant|Palermo
1|Kitchen|Como
1|Le Monzù|Capri
1|Sensi|Amalfi
1|La Caravella dal 1959/La Caravella|Amalfi
1|Glicine|Amalfi
1|Alici|Amalfi
1|Zass|Positano
1|Li Galli|Positano
1|Il Buco|Sorrento
1|Terrazza Bosquet|Sorrento
1|Lorelei|Sorrento
1|La Capinera|Taormina
1|Otto Geleng|Taormina
1|Principe Cerami|Taormina
1|Vineria Modì|Taormina
1|Tivoli|Cortina d'Ampezzo
1|SanBrite|Cortina d'Ampezzo
1|Nomos Ante|Rome
1|Quid|Rome
1|Autem|Milan
1|Venissa|Venice
1|Akoya|Turin
1|La Limonaia|Turin
1|1224 Restaurant Cortina|Cortina d'Ampezzo
1|Sala dei Grappoli|Montalcino
1|L'Erba del Re|Modena
1|Inkiostro|Parma
1|Coria|Catania
1|Sapio|Catania
1|Charleston by Giovanni Solofra|Palermo
1|Primo Restaurant|Lecce
1|Vitantonio Lombardo|Matera
1|Ada|Perugia`,
  },
  {
    // Italy's everyday tables: the stars alone made every trip a tasting menu. Sixty of the 61 that got the top mark.
    id: "tre-gamberi-2027", kind: "restaurant", label: "Gambero Rosso's best trattorias 2027", year: 2027, weight: 2.5,
    url: "https://joinpearl.co/lists/gambero-rosso-ristoranti-ditalia-2027-tre-gamberi",
    line: () => "Tre Gamberi, Gambero Rosso's top mark for a trattoria, 2027",
    rows: `|4 Archi|Milo
|Abbamele Osteria|Mamoiada
|Agra Mater|Colmurano
|Ahimè|Bologna
|Al Callianino|Pergola
|Al Convento/Al Convento - Casa Torrente|Cetara
|All'Osteria Bottega|Bologna
|Amerigo/Da Amerigo|Savigno
|Angiolina|Pisciotta
|Antica Osteria del Mirasole|San Giovanni in Persiceto
|Antica Trattoria del Gallo|Gaggiano
|Antichi Sapori|Andria
|Arieddas/Arieddas - La Cucina della Marmilla|Sanluri
|Buatta Cucina Popolana/Buatta|Palermo
|Caffè La Crepa|Isola Dovarese
|Consorzio|Turin
|Da Burde|Florence
|Da Michele|Rome
|DLR DopoLavoroRicreativo|Frascati
|Franceschetta 58|Modena
|Futura Osteria|Monteriggioni
|I Sapori di Marianna|Maratea
|Il Capanno|Spoleto
|La Brinca|Ne
|La Cuccagna/La Cuccagna - Giro di Vite|Crispiano
|La Grotta di zì Concetta|Campobasso
|La Madia|Brione
|La Piola|Alba
|Lerchner's In Runggen|San Lorenzo di Sebato
|Lo Stuzzichino|Sant'Agata sui Due Golfi
|Locanda Mariella|Calestano
|Masseria Barbera|Minervino Murge
|Mimì alla Ferrovia|Naples
|Nerodiseppia|Trieste
|Nidaba|Montebelluna
|Nomisan|Rome
|Nú Trattoria Italiana dal 1960/Nú Trattoria|Acuto
|Osteria dei Maltagliati|Torano Nuovo
|Osteria del Maiale Nero|Raccuja
|Osteria della Villetta|Palazzolo sull'Oglio
|Osteria Fratelli Pavesi|Podenzano
|Osteria La Sangiovesa/La Sangiovesa|Santarcangelo di Romagna
|Osteria Lagrandissima|Milan
|Pretzhof|Val di Vizze
|SantoPalato|Rome
|Scannabue/Scannabue Caffè Restaurant|Turin
|Sora Maria e Arcangelo|Olevano Romano
|Stella|Perugia
|Taverna del Porto|Tricase
|Tischi Toschi|Taormina
|Ai Due Platani/Trattoria Ai Due Platani|Parma
|Trattoria Buccia/Buccia|Sabaudia
|Trattoria Da Cesare al Casaletto/Da Cesare al Casaletto|Rome
|Trattoria del Cimino dal 1895/Trattoria del Cimino|Caprarola
|Trattoria del Nuovo Macello|Milan
|Vino e Cibo/Trattoria Vino e Cibo|Senigallia
|Trattoria Visconti|Ambivere
|Trippa|Milan
|Vecchia Marina|Roseto degli Abruzzi
|Villa Rosa di Nonna Rosa/Villa Rosa|Vico Equense`,
  },
  {
    // The 37 new for 2027. The full 2027 list isn't published by town yet.
    id: "bib-it-2027", kind: "restaurant", label: "the MICHELIN Guide Italy 2027's new Bib Gourmands", year: 2027, weight: 2,
    group: "bib-it",
    url: "https://www.cookist.it/guida-michelin-2027-i-37-nuovi-bib-gourmand-dove-si-mangia-a-prezzi-accessibili/",
    line: () => "Bib Gourmand, MICHELIN Guide Italy 2027",
    rows: `|Toe Drûe|Genoa
|Il Michelaccio|Genoa
|Ciccio Bistrot|Tortona
|Osteria Dell'Unione|Treiso
|Pesceria San Martino|Ciriè
|Antica Trattoria Cirio|Turin
|Trattoria Rensin|Campomorone
|Osteria Stella|Masone
|Olio Fishbar|Saronno
|Il Favri|San Giorgio della Richinvelda
|Antica Osteria Al Forno|Refrontolo
|Stella d'Italia|Pastrengo
|Zivieri|Bologna
|Da Noemi|Ferrara
|Quel Fantastico Giovedì|Ferrara
|Entrà|Finale Emilia
|Trattoria Leoni|Barbiano
|La Marianna|Rimini
|L'Oca Bonda|Impruneta
|Il Pozzo|Sant'Angelo in Colle
|Elementi|Latina
|Tinello Bistrot|Castel Gandolfo
|AVUS|Marino
|Sora Maria e Arcangelo|Olevano Romano
|Mamma Orso|Rome
|Shiroya|Rome
|Trattoria del Cimino dal 1895/Trattoria del Cimino|Caprarola
|Convivial|Tuscania
|Casa Scarica Cucina Da Vivere/Casa Scarica|Gragnano
|Luminist Cafè Bistrot/Luminist|Naples
|Entroterra Trattoria Sostenibile/Entroterra|Teramo
|Ausa|Isernia
|Osteria Terra Arsa|Foggia
|Abbamele Osteria|Mamoiada
|Origini|Narcao
|Osteria Mercede|Palermo
|Trattoria da Pina di Maniaci|Vulcano`,
  },
  {
    // The bigger cities only. Sixteen of the 255 lost it for 2027 and aren't named, so these say 2026.
    id: "bib-it-2026", kind: "restaurant", label: "the MICHELIN Guide Italy 2026 Bib Gourmands (big cities)", year: 2026, weight: 2,
    group: "bib-it",
    url: "https://www.scattidigusto.it/255-ristoranti-bib-gourmand-guida-michelin-2026",
    line: () => "Bib Gourmand, MICHELIN Guide Italy 2026",
    rows: `|53 Untitled|Rome
|Domenico dal 1968|Rome
|Green T.|Rome
|Hosteria Grappolo d'Oro/Grappolo d'Oro|Rome
|Osteria della Trippa|Rome
|Romanè|Rome
|Trattoria Pennestri/Pennestri|Rome
|Da Giannino - L'Angolo d'Abruzzo/Da Giannino|Milan
|Dongiò|Milan
|Trippa|Milan
|Da Burde|Florence
|Il Latini|Florence
|L'Ortone|Florence
|Trattoria Cibrèo/Cibrèino|Florence
|Zeb|Florence
|La Locanda Gesù Vecchio/Locanda Gesù Vecchio|Naples
|Ostaria Pignatelli|Naples
|Consorzio|Turin
|Contesto Alimentare|Turin
|Fratelli Bruzzone|Turin
|L'Acino|Turin
|Magazzino 52|Turin
|Scannabue/Scannabue Caffè Restaurant|Turin
|Ahimè|Bologna
|Al Cambio|Bologna
|Osteria Bartolini|Bologna
|Trattoria di Via Serra|Bologna
|Al Bersagliere|Verona
|Osteria Mondo d'Oro|Verona
|Brisla Trattoria/Brisla|Parma
|I Tri Siochètt|Parma
|Me Cumpari Turiddu|Catania
|Buatta Cucina Popolana/Buatta|Palermo
|Rosmarino|Genoa
|CUCINA.eat|Cagliari
|Old Friend|Cagliari
|Sot'Ajarchi|Ancona
|La Torre|Massa Lubrense
|Lo Stuzzichino|Sant'Agata sui Due Golfi`,
  },
  {
    // Two places share second.
    id: "top-pizza-it-2026", kind: "restaurant", label: "50 Top Pizza Italia 2026", year: 2026, weight: 2.5,
    url: "https://www.scattidigusto.it/50-top-pizza-2026-classifica-italia",
    line: ranked("50 Top Pizza Italia 2026"),
    rows: `1|Confine|Milan
2|I Masanielli/I Masanielli Francesco Martucci|Caserta
2|Seu Pizza Illuminati/Seu|Rome
3|Palazzo Petrucci Pizzeria/Palazzo Petrucci|Naples
4|I Tigli|San Bonifacio
5|50 Kalò|Naples
6|Avenida Calò|Rome
7|Dry|Milan
8|Cambia-Menti|Caserta
9|Sasà Martucci|Caserta
10|Bob Alchimia a Spicchi|Montepaone
11|Cascina dei Sapori|Rezzato
12|La Notizia|Naples
13|Sestogusto|Turin
14|Clementina|Fiumicino
15|La Bolla|Caserta
16|Giuseppe Bove|Montesarchio
17|180 Grammi|Rome
18|La Fenice|Pistoia
19|Modus|Milan
20|I Vesuviani|Casoria
21|Da Lioniello|Succivo
22|Apogeo|Pietrasanta
23|Bro'|Naples
24|Salvo|Naples
25|O Fiore Mio|Faenza
26|Raf Bonetta|Naples
27|Saccharum|Altavilla Milicia
28|Giotto|Florence
29|Gigi Pipa|Este
30|Giangi|Arielli
31|Pepe in Grani|Caiazzo
32|Acquaefarina|Trento
33|O' Scugnizzo|Arezzo
34|Le Grotticelle|Caggiano
35|I Fontana|Somma Vesuviana
36|Lisola|Forio
37|I Borboni|Pontecagnano Faiano
38|Re Mi|Sassari
39|La Gatta Mangiona|Rome
40|La Contrada|Aversa
41|L'Orso|Messina
42|Luca!|Frosinone
43|Grigoris|Mestre
44|Giovanni Santarpia|Florence
45|Tac Thin and Crunchy/TAC|Rome
46|Il Vecchio e il Mare|Florence
47|Pizza & Bolle|Rome
48|La Piedigrotta|Varese
49|L'Ammaccata|Casal Velino
50|Archestrato di Gela|Palermo`,
  },
  {
    // Cafés and pastry shops with all three cups. The ones whose town the page doesn't give are left out.
    id: "gambero-bars-2027", kind: "coffee", label: "Gambero Rosso's best cafés 2027", year: 2027, weight: 2.5,
    url: "https://www.ilfattoquotidiano.it/2026/09/30/i-migliori-bar-ditalia-2027-sec",
    line: () => "Three cups, Gambero Rosso's top mark for a café, 2027",
    rows: `|Baratti & Milano|Turin
|Bar Zucca|Turin
|Caffè San Carlo|Turin
|Converso|Bra
|Bedussi|Brescia
|Caffè Cavour 1880|Bergamo
|Cafezal|Milan
|L'Île Douce|Milan
|Loste Café|Milan
|Pan e Pavé|Milan
|Douce|Genoa
|La Corte Romanengo|Genoa
|Antico Caffè San Marco|Trieste
|Caffè Vatta|Trieste
|Caffetteria Torinese|Palmanova
|MAMM Pane, Vino e Cucina/MAMM|Udine
|Biasetto|Padua
|Grancaffè Quadri|Venice
|Gustificio|Carmignano di Brenta
|Il Chiosco|Lonigo
|Olivieri 1882|Arzignano
|Allegra|Bologna
|Forno Brisa|Bologna
|Gino Fabbri Pasticcere|Bologna
|Bar Roma|Novellara
|Gabriele Spinelli Pasticcere|Pianoro
|Nuova Pasticceria Lady|San Secondo Parmense
|Staccoli Caffè|Cattolica
|Ditta Artigianale|Florence
|Gilli|Florence
|Paszkowski|Florence
|Tuttobene|Campi Bisenzio
|Picchio|Loreto
|Barnum Café/Barnum|Rome
|Faro/Faro - Luminari del Caffè|Rome
|Spazio Niko Romito Bar e Cucina/Spazio Niko Romito|Rome
|Walter Musco|Rome
|Bar Molino Centumbrie|Magione
|Bistrot Zì Rosa|Sant'Anastasia
|Ritorno|Acerra
|Sal De Riso Costa d'Amalfi/Sal De Riso|Minori
|300mila|Lecce
|DaMa Italian Bakery|Bari
|Caffè Sicilia|Noto
|Charleston Café|Palermo
|Morettino Caffè Palermo|Palermo
|Morettino Lab|Palermo
|Sciampagna|Palermo`,
  },
  {
    // Everyday tables, so a trip isn't a star every night. London is the guide's own full list (May 2026); elsewhere, the ones new for 2026.
    id: "bib-gbi-2026", kind: "restaurant", label: "the MICHELIN Guide GB & Ireland 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/gb/en/article/travel/affordable-restaurants-london-best-value",
    line: () => "Bib Gourmand, MICHELIN Guide GB & Ireland 2026",
    rows: `|AGORA|London
|Akara|London
|Artusi|London
|Bancone|London
|Berenjak|London
|Trattoria Brutto/Brutto|London
|Cadet|London
|Cálong|London
|Canteen|London
|Donia|London
|Elsa|London
|Empire Empire|London
|Farang|London
|Goodbye Horses|London
|Gunpowder Spitalfields/Gunpowder|London
|Hoppers|London
|Imad's Syrian Kitchen|London
|Josephine Bouchon/Joséphine Bouchon|London
|Kiln|London
|Kolae|London
|Kricket|London
|Kruk|London
|Lai Rai|London
|Legare|London
|Les 2 Garçons|London
|Mambow|London
|Manteca|London
|Miga|London
|Mignonette|London
|Morchella|London
|Oren|London
|Padella|London
|The Palomar/Palomar|London
|Plaquemine Lock|London
|Plaza Khao Gaeng|London
|Primeur|London
|Provender|London
|Singburi|London
|Smokestak|London
|Ssam Ssam|London
|St. JOHN Bread and Wine|London
|Tamila|London
|The Barbary|London
|The Hero|London
|The Pelican|London
|Upstairs at Trinity/Upstairs|London
|Westerns Laundry|London
|Gina|London
|Café Spice Namasté|London
|BIGFAN|Dublin
|BORGO|Dublin
|Forêt|Dublin
|Farmgate Lismore|Lismore
|Beau|Belfast
|The Gaff|Abergavenny
|Purple Poppadom|Cardiff
|Mara|Aberdeen
|Sebb's|Glasgow
|The Clarence|Glasgow
|Alba|St Peter Port
|Norman's Neighbourhood Kitchen|Kirkburton
|Almanac|Glossop
|Erst|Manchester
|Cantaloupe|Stockport
|Piccalilli|Nottingham
|The Yurt at Nicholsons|North Aston
|The Oarsman|Marlow
|Shwen Shwen|Sevenoaks
|Jai Ho|Bishop's Cleeve
|RAGÙ|Bristol
|Counter Culture|Newquay`,
  },
  {
    // What the guide's own pages name, December 2026. Not the full list.
    id: "bib-es-2027", kind: "restaurant", label: "the MICHELIN Guide Spain Bib Gourmands (some cities)", year: 2027, weight: 2,
    url: "https://guide.michelin.com/es/es/best-of/las-mejores-mesas-a-menos-de-40-eu-en-madrid",
    line: () => "Bib Gourmand, MICHELIN Guide Spain",
    rows: `|Agarimo|Madrid
|Bacira|Madrid
|Gala|Madrid
|Gianna Ristorante|Madrid
|In-Pulso|Madrid
|La Barra de la Tasquería|Madrid
|La MaMá|Madrid
|La Montería|Madrid
|Las Tortillas de Gabino|Madrid
|Nacha|Madrid
|Quinqué|Madrid
|Sisapo|Madrid
|Trèsde|Madrid
|Tres por Cuatro|Madrid
|Treze|Madrid
|Uskar|Madrid
|AÜC|Barcelona
|Berbena|Barcelona
|Bardeni-Caldeni/Bardeni|Barcelona
|Chambacú|Barcelona
|Cruix|Barcelona
|Glug|Barcelona
|La Sosenga|Barcelona
|Saó|Barcelona
|Oníric|Barcelona
|Base9|Málaga
|La Cosmo|Málaga
|Mala Hierba|Valencia
|Kimua|Vitoria-Gasteiz
|Surco|Ávila`,
  },
  {
    // New for 2026 in and around Paris. Not the full list.
    id: "bib-fr-2026", kind: "restaurant", label: "the MICHELIN Guide France 2026's new Bib Gourmands in Paris", year: 2026, weight: 2,
    url: "https://guide.michelin.com/en/best-of/affordable-restaurants-paris",
    line: () => "Bib Gourmand, MICHELIN Guide France 2026",
    rows: `|Le Savarin|Paris
|Le Coucou|Paris
|Épopée|Paris
|Adami|Paris
|À L'Improviste|Paris
|Lissit|Paris
|Jip|Paris
|Le Cornichon|Paris
|Kodawari Ramen - Yokochō/Kodawari Ramen|Paris
|Tata Yoyo|La Garenne-Colombes
|Farouche|Montrouge
|Cabane|Nanterre`,
  },
  {
    // What the guide's Lisbon page names, and the two new for 2026. Not the full list.
    id: "bib-pt-2026", kind: "restaurant", label: "the MICHELIN Guide Portugal Bib Gourmands (some cities)", year: 2026, weight: 2,
    url: "https://guide.michelin.com/pt/pt_PT/best-of/os-restaurantes-com-a-melhor-relacao-qualidade-preco-de-lisboa",
    line: () => "Bib Gourmand, MICHELIN Guide Portugal",
    rows: `|Canalha|Lisbon
|Carnal|Lisbon
|Ofício|Lisbon
|Pigmeu|Lisbon
|Zunzum Gastrobar|Lisbon
|Mesa15|Leiria
|Taberna Sakra|Alverca do Ribatejo`,
  },
  {
    // Spain's new and promoted stars for 2027, over the 2026 list. Who lost one isn't published by name yet.
    id: "michelin-es-new-2027", kind: "restaurant", label: "the MICHELIN Guide Spain 2027's new stars", year: 2027, weight: 3.1,
    group: "michelin-es",
    url: "https://www.michelin.com/en/publications/products-and-services/the-michelin-guide-spain-andorra-2027",
    line: starLine("Spain 2027"),
    rows: `3|Voro|Canyamel
2|EMi|Madrid
2|Vandelvira|Baeza
2|Villa Retiro|Xerta
1|Espacio Montoro|Alicante
1|Caleña|Ávila
1|DIREKTE/Direkte|Barcelona
1|Melós|Barcelona
1|Bruno Oteiza|San Sebastian
1|Kamín|León
1|La Sociedad Gastronomika|Madrid
1|René|Málaga
1|Aquiara|Ciutadella de Menorca
1|Can Simoneta Gastronòmic|Canyamel
1|Bevir by Lopesan|Meloneras
1|Cráter - Identidad Canaria/Cráter|Adeje
1|El Pellizco by Rigoberto Almeida/El Pellizco|Costa Calma
1|Lava|Puerto de la Cruz`,
  },
  {
    // Every two- and three-star table, and one-stars in Berlin, Munich, Hamburg, Frankfurt, Cologne, Düsseldorf, Stuttgart and more.
    id: "michelin-de-2026", kind: "restaurant", label: "the MICHELIN Guide Germany 2026 (top tables and big cities)", year: 2026, weight: 3,
    url: "https://www.michelin.com/en/publications/products-and-services/michelin-guide-germany-2026",
    line: starLine("Germany 2026"),
    rows: `3|Restaurant Bareiss/Bareiss|Baiersbronn
3|Schwarzwaldstube|Baiersbronn
3|Rutz|Berlin
3|L.A. Jordan|Deidesheim
3|Waldhotel Sonnora/Sonnora|Dreis
3|ES:SENZ|Grassau
3|Restaurant Haerlin/Haerlin|Hamburg
3|The Table Kevin Fehling/The Table|Hamburg
3|JAN|Munich
3|Tohru in der Schreiberei/Tohru|Munich
3|Victor's Fine Dining by christian bau|Perl
3|schanz. restaurant./schanz|Piesport
2|AUGUST|Augsburg
2|PUR|Berchtesgaden
2|Vendôme|Bergisch Gladbach
2|CODA Dessert Dining/CODA|Berlin
2|FACIL|Berlin
2|Horváth|Berlin
2|Tim Raue|Berlin
2|Ösch Noir|Donaueschingen
2|Lafleur|Frankfurt
2|RAUSCH|Frankfurt
2|the dune|Frankfurt
2|Meierei Dirk Luther|Glücksburg
2|100 200 Kitchen|Hamburg
2|Lakeside|Hamburg
2|Jante|Hanover
2|Votum|Hanover
2|sein|Karlsruhe
2|Gotthardt's by Yannick Noack|Koblenz
2|Ox & Klee|Cologne
2|Ophelia|Konstanz
2|IKIGAI|Krün
2|OPUS V|Mannheim
2|Alois - Dallmayr Fine Dining/Alois|Munich
2|Atelier|Munich
2|KOMU|Munich
2|THE CLOUD by Käfer|Munich
2|Tantris|Munich
2|Coeur D'Artichaut|Münster
2|Steinheuers Restaurant/Steinheuers|Bad Neuenahr-Ahrweiler
2|Obendorfers Eisvogel|Neunburg vorm Wald
2|Essigbrätlein|Nuremberg
2|etz|Nuremberg
2|Le Pavillon|Bad Peterstal-Griesbach
2|Gourmetrestaurant Dichter|Rottach-Egern
2|ammolite - The Lighthouse Restaurant/ammolite|Rust
2|Esplanade|Saarbrücken
2|GästeHaus Klaus Erfort|Saarbrücken
2|LOUIS restaurant|Saarlouis
2|ATAMA by Martin Stopp/ATAMA|Sankt Ingbert
2|Mühle|Schluchsee
2|Speisemeisterei|Stuttgart
2|Hirschen|Sulzburg
2|Söl'ring Hof|Sylt
2|Oswald's Gourmetstube|Teisnach
2|Intense|Wachenheim an der Weinstraße
2|Pietsch|Wernigerode
2|AURA by Alexander Herrmann & Tobias Bätz|Wirsberg
2|Le Cerf|Zweiflingen
1|Le Jardin de France im Stahlbad/Le Jardin de France|Baden-Baden
1|Maltes hidden kitchen|Baden-Baden
1|Bandol sur mer|Berlin
1|Bonvivant|Berlin
1|Bricole|Berlin
1|Cookies Cream|Berlin
1|GOLVET|Berlin
1|hallmann & klee|Berlin
1|Hugos|Berlin
1|Irma la Douce|Berlin
1|Lorenz Adlon Esszimmer|Berlin
1|Loumi|Berlin
1|Matthias|Berlin
1|Nobelhart & Schmutzig|Berlin
1|pars Restaurant|Berlin
1|tulus lotrek|Berlin
1|elements|Dresden
1|Genuss-Atelier|Dresden
1|Heiderand|Dresden
1|1876 Daniel Dal-Ben|Düsseldorf
1|Agata's|Düsseldorf
1|Im Schiffchen|Düsseldorf
1|Jae|Düsseldorf
1|LA VIE by thomas bühner|Düsseldorf
1|Nagaya|Düsseldorf
1|Setzkasten|Düsseldorf
1|Yoshi by Nagaya|Düsseldorf
1|Zwanzig23 by Lukas Jakobi|Düsseldorf
1|bidlabu|Frankfurt
1|Erno's Bistro|Frankfurt
1|Lohninger|Frankfurt
1|MAIN TOWER Restaurant & Lounge|Frankfurt
1|Masa Japanese Cuisine|Frankfurt
1|Restaurant Villa Merton/Villa Merton|Frankfurt
1|Seven Swans|Frankfurt
1|Sommerfeld|Frankfurt
1|Arc Restaurant|Hamburg
1|Atlantic Restaurant|Hamburg
1|GLORIE|Hamburg
1|HAEBEL|Hamburg
1|Heimatjuwel|Hamburg
1|Jellyfish|Hamburg
1|Koer|Hamburg
1|Landhaus Scherrer|Hamburg
1|Petit Amour|Hamburg
1|Piment|Hamburg
1|THE LISBETH|Hamburg
1|Zeik|Hamburg
1|Handwerk|Hanover
1|Marie|Hanover
1|La Cuisine Rademacher|Cologne
1|La Société|Cologne
1|Le Moissonnier Bistro/Le Moissonnier|Cologne
1|maximilian lorenz|Cologne
1|NeoBiota|Cologne
1|Pottkind|Cologne
1|Sahila - The Restaurant/Sahila|Cologne
1|taku|Cologne
1|Zur Tant|Cologne
1|Frieda|Leipzig
1|Kuultivo|Leipzig
1|Stadtpfeiffer|Leipzig
1|1804 Hirschau|Munich
1|Brothers|Munich
1|Gabelspiel|Munich
1|Les Deux|Munich
1|Mountain Hub Gourmet|Munich
1|Sparkling Bistro|Munich
1|Tantris DNA|Munich
1|Werneckhof Sigi Schelling/Werneckhof|Munich
1|Entenstuben|Nuremberg
1|Tisane|Nuremberg
1|Veles|Nuremberg
1|Waidwerk|Nuremberg
1|Wonka|Nuremberg
1|ZweiSinn Meiers|Nuremberg
1|5 Fünf/Fünf|Stuttgart
1|Délice|Stuttgart
1|Der Zauberlehrling|Stuttgart
1|Hupperts|Stuttgart
1|Laesâ|Stuttgart
1|Wielandshöhe|Stuttgart
1|ZUR WEINSTEIGE|Stuttgart`,
  },
  {
    // MICHELIN's Northeast Cities guide (14 Dec 2026): New York, Chicago, Washington DC, Boston and Philadelphia, one list per city.
    id: "michelin-nyc-2026", kind: "restaurant", label: "the MICHELIN Guide New York 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/us/en/article/michelin-guide-ceremony/michelin-starred-restaurant-in-northeast-cities-2026",
    line: starLine("New York 2026"),
    rows: `3|Eleven Madison Park|New York
3|Jungsik New York/Jungsik|New York
3|Le Bernardin|New York
3|Per Se|New York
3|Sushi Sho|New York
3|Blue Hill at Stone Barns/Blue Hill|Tarrytown
2|Aquavit|New York
2|Aska|New York
2|Atera|New York
2|Atomix|New York
2|César/Cesar|New York
2|Chef's Table at Brooklyn Fare/Brooklyn Fare|New York
2|Frevo|New York
2|Gabriel Kreuther|New York
2|Jean-Georges|New York
2|Joo Ok|New York
2|Masa|New York
2|Odo|New York
2|Saga|New York
2|Sushi Noz|New York
2|The Modern|New York
1|arthur|New York
1|Bar Miller|New York
1|bōm|New York
1|Bridges|New York
1|Café Boulud at Maison Barnes/Café Boulud|New York
1|Casa Mono|New York
1|Corima|New York
1|Cote|New York
1|Crown Shy|New York
1|Cynthia|New York
1|Daniel|New York
1|Dirt Candy|New York
1|Essential by Christophe|New York
1|Estela|New York
1|Family Meal at Blue Hill|New York
1|Francie|New York
1|Gramercy Tavern|New York
1|Huso|New York
1|I Cavallini|New York
1|Jeju Noodle Bar|New York
1|Jōji|New York
1|Jua|New York
1|Kochi|New York
1|Kosaka|New York
1|L'Abeille|New York
1|La Bastide by Andrea Calstier/La Bastide|North Salem
1|Le Pavillon|New York
1|Manhatta|New York
1|Mari|New York
1|Meju|New York
1|Muku|New York
1|Noda|New York
1|Nōksu|New York
1|Noz 17|New York
1|Oiji Mi|New York
1|Or'esh|New York
1|Oxomoco|New York
1|Restaurant Yuu/Yuu|New York
1|Rezdôra|New York
1|Semma|New York
1|Shota Omakase|New York
1|Sixty Three Clinton/63 Clinton|New York
1|Sushi Nakazawa New York/Sushi Nakazawa|New York
1|Tempura Matsui|New York
1|The Four Horsemen|New York
1|Torien|New York
1|Torrisi|New York
1|Tsukimi|New York
1|Yamada|New York
1|YingTao|New York
1|Yoshino|New York
1|Yūgin|New York`,
  },
  {
    id: "michelin-chicago-2026", kind: "restaurant", label: "the MICHELIN Guide Chicago 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/us/en/article/michelin-guide-ceremony/michelin-starred-restaurant-in-northeast-cities-2026",
    line: starLine("Chicago 2026"),
    rows: `3|Smyth|Chicago
2|Alinea|Chicago
2|Ever|Chicago
2|Kasama|Chicago
2|Oriole|Chicago
1|All Well|Chicago
1|Boka|Chicago
1|Cariño|Chicago
1|Elske|Chicago
1|Esmé|Chicago
1|Feld|Chicago
1|Galit|Chicago
1|Indienne|Chicago
1|Mako|Chicago
1|Moody Tongue|Chicago
1|Next|Chicago
1|Sepia|Chicago
1|Topolobampo|Chicago`,
  },
  {
    id: "michelin-dc-2026", kind: "restaurant", label: "the MICHELIN Guide Washington DC 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/us/en/article/michelin-guide-ceremony/michelin-starred-restaurant-in-northeast-cities-2026",
    line: starLine("Washington DC 2026"),
    rows: `2|The Inn at Little Washington/Inn at Little Washington|Washington
2|Jônt|Washington DC
2|minibar by José Andrés/minibar|Washington DC
1|Albi|Washington DC
1|Bresca|Washington DC
1|Causa|Washington DC
1|Elcielo Washington DC/Elcielo|Washington DC
1|Fiola|Washington DC
1|Imperfecto: The Chef's Table/Imperfecto|Washington DC
1|Little Pearl|Washington DC
1|Masseria|Washington DC
1|MITA|Washington DC
1|Omakase at Barracks Row|Washington DC
1|Oyster Oyster|Washington DC
1|Pineapple and Pearls|Washington DC
1|Rania|Washington DC
1|Rooster & Owl|Washington DC
1|Rye Bunny|Washington DC
1|Sushi Nakazawa Washington DC/Sushi Nakazawa|Washington DC
1|The Dabney|Washington DC`,
  },
  {
    id: "michelin-boston-2026", kind: "restaurant", label: "the MICHELIN Guide Boston 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/us/en/article/michelin-guide-ceremony/michelin-starred-restaurant-in-northeast-cities-2026",
    line: starLine("Boston 2026"),
    rows: `1|311 Omakase|Boston`,
  },
  {
    id: "michelin-philly-2026", kind: "restaurant", label: "the MICHELIN Guide Philadelphia 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/us/en/article/michelin-guide-ceremony/michelin-starred-restaurant-in-northeast-cities-2026",
    line: starLine("Philadelphia 2026"),
    rows: `1|Friday Saturday Sunday|Philadelphia
1|Her Place Supper Club|Philadelphia
1|Provenance|Philadelphia`,
  },
  {
    // Good food at a fair price. Poland has few stars, so its Bibs carry the everyday picks. Not stars: not "michelin-*".
    id: "bib-pl-2026", kind: "restaurant", label: "the MICHELIN Guide Poland 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://www.michelin.com/en/publications/products-and-services/the-michelin-guide-poland-2026",
    line: () => "Bib Gourmand, MICHELIN Guide Poland 2026",
    rows: `|Kwestia Czasu/NAGO|Białystok
|Sztuka Chleba i Wina|Białystok
|KRZYWA Sztuka Wina|Katowice
|Farmer & Sons|Skórzewo
|The Moment|Kielce
|Piernicova|Toruń
|Naama|Rzeszów
|Da Andrea|Olsztyn
|Acanti|Łódź
|Biblioteka|Wałbrzych
|2PiEr|Lublin
|Blisko Bar|Warsaw
|WIN wine bar & shop/WIN|Warsaw
|WANDAL|Warsaw
|AHAAN|Warsaw
|Nat Bistro|Kraków
|Bufet KRK|Kraków
|Pijalni|Wrocław
|Brut Bistro|Gdańsk
|IDA kuchnia i wino|Wrocław
|Tarasowa|Wrocław
|NOAH|Kraków
|Stary Niedźwiedź|Zakopane
|Posto|Poznań
|Wyraj|Warsaw
|Hewelke|Gdańsk
|Treinta y Tres|Gdańsk
|Folga|Kraków
|MOLÁM|Kraków
|Fromażeria|Poznań
|SPOT.|Poznań
|TU.REStAURANT|Poznań
|1911 Restaurant|Sopot
|Vinissimo|Sopot
|Ceviche Bar|Warsaw
|Kieliszki na Próżnej|Warsaw
|Koneser Grill|Warsaw
|kontakt|Warsaw
|Le Braci|Warsaw`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-dubai-2026", kind: "restaurant", label: "the MICHELIN Guide Dubai 2026", year: 2026, weight: 3,
    url: "https://whatson.ae/2026/10/michelin-guide-dubai-2026/",
    line: starLine("Dubai 2026"),
    rows: `3|FZN by Björn Frantzén/FZN|Dubai
3|Trèsind Studio/Tresind Studio|Dubai
2|Orfali Bros/Orfali Bros Bistro|Dubai
2|Il Ristorante - Niko Romito/Il Ristorante by Niko Romito|Dubai
2|Row on 45|Dubai
2|STAY by Yannick Alléno/Stay|Dubai
1|Birch|Dubai
1|KIGO|Dubai
1|11 Woodfire|Dubai
1|Al Muntaha|Dubai
1|avatara|Dubai
1|Dinner by Heston Blumenthal|Dubai
1|Hakkasan Dubai/Hakkasan|Dubai
1|Hōseki|Dubai
1|Jamavar|Dubai
1|Manāo|Dubai
1|moonrise|Dubai
1|Ossiano|Dubai
1|Smoked Room|Dubai
1|Tasca by José Avillez/Tasca|Dubai`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-abudhabi-2026", kind: "restaurant", label: "the MICHELIN Guide Abu Dhabi", year: 2026, weight: 3,
    url: "https://guide.michelin.com/ae-az/en/article/michelin-guide-ceremony/full-list-michelin-guide-abu-dhabi-selection",
    line: starLine("Abu Dhabi"),
    rows: `1|Erth|Abu Dhabi
1|Hakkasan|Abu Dhabi
1|Talea by Antonio Guida/Talea|Abu Dhabi`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-th-2026", kind: "restaurant", label: "the MICHELIN Guide Thailand 2027", year: 2027, weight: 3,
    url: "https://www.visitthailandtoday.com/guides/michelin-restaurants-bangkok",
    line: starLine("Thailand 2027"),
    rows: `3|Sorn|Bangkok
3|Sühring|Bangkok
2|Mia|Bangkok
2|Blue by Alain Ducasse|Bangkok
2|Le Normandie by Anne-Sophie Pic/Anne-Sophie Pic at Le Normandie/Le Normandie|Bangkok
2|INDDEE|Bangkok
2|Gaa|Bangkok
2|Baan Tepa|Bangkok
2|Côte by Mauro Colagreco|Bangkok
2|Chef's Table|Bangkok
2|Mezzaluna|Bangkok
1|Raan Jay Fai/Jay Fai|Bangkok
1|Saneh Jaan|Bangkok
1|Aksorn|Bangkok
1|Chim by Siam Wisdom|Bangkok
1|Coda|Bangkok
1|etcha|Bangkok
1|Juksunchae|Bangkok
1|MACHRI|Bangkok
1|THARN|Bangkok
1|POTONG|Bangkok
1|Nusara|Bangkok
1|Le Du|Bangkok
1|80 20|Bangkok
1|Bo.lan|Bangkok
1|R-Haan|Bangkok
1|Nahm|Bangkok
1|Samrub Samrub Thai|Bangkok
1|Wana Yook|Bangkok
1|NAWA|Bangkok
1|GOAT|Bangkok
1|Gaggan Anand/Gaggan|Bangkok
1|Haoma|Bangkok
1|Signature|Bangkok
1|Liana|Bangkok
1|Elements/Elements, Inspired by Ciel Bleu|Bangkok
1|IGNIV|Bangkok
1|Maison Dunand|Bangkok
1|AVANT|Bangkok
1|Resonance|Bangkok
1|Sushi Saito|Bangkok
1|Cannubi by Umberto Bombana|Bangkok
1|Sartoria by Paulo Airaudo|Bangkok
1|The China House|Bangkok
1|Duet by David Toutain|Bangkok
1|I-SANG|Bangkok
2|PRU|Phuket
1|Jaras|Phuket
1|Omemo|Phuket
1|Belén by Paulo Airaudo|Chiang Mai`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-hk-2026", kind: "restaurant", label: "the MICHELIN Guide Hong Kong & Macau 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/hk/en/article/michelin-guide-ceremony/hong-kong-macau-full-list",
    line: starLine("Hong Kong & Macau 2026"),
    rows: `3|8½ Otto e Mezzo Bombana/8 ½ Otto e Mezzo - Bombana|Hong Kong
3|Amber|Hong Kong
3|Caprice|Hong Kong
3|Forum|Hong Kong
3|Sushi Shikon|Hong Kong
3|Ta Vie|Hong Kong
3|T'ang Court|Hong Kong
2|Cristal Room by Anne-Sophie Pic|Hong Kong
2|L'Atelier de Joël Robuchon|Hong Kong
1|Ami|Hong Kong
1|Andō|Hong Kong
1|Arcane|Hong Kong
1|Beefbar|Hong Kong
1|Belon|Hong Kong
1|Chaat|Hong Kong
1|China Tang|Hong Kong
1|Duddell's|Hong Kong
1|Épure|Hong Kong
1|Estro|Hong Kong
1|Feuille|Hong Kong
1|Fook Lam Moon|Hong Kong
1|Fu Ho|Hong Kong
1|Gaddi's|Hong Kong
1|Godenya|Hong Kong
1|Hansik Goo|Hong Kong
1|Ho Hung Kee|Hong Kong
1|I M Teppanyaki & Wine|Hong Kong
1|Imperial Treasure Fine Chinese Cuisine|Hong Kong
1|Kam's Roast Goose|Hong Kong
1|Kappo Rin|Hong Kong
1|Liu Yuan Pavilion|Hong Kong
1|Loaf On|Hong Kong
1|Louise|Hong Kong
1|Man Ho|Hong Kong
1|Man Wah|Hong Kong
1|Mono|Hong Kong
1|Mora|Hong Kong
1|Nagamoto|Hong Kong
1|Neighborhood|Hong Kong
1|New Punjab Club|Hong Kong
1|Pang's Kitchen|Hong Kong
1|Petrus|Hong Kong
1|Plaisance by Mauro Colagreco|Hong Kong
1|Racines|Hong Kong
1|Roganic|Hong Kong
1|Ryota Kappou Modern|Hong Kong
1|Seventh Son|Hong Kong
1|Shang Palace|Hong Kong
1|Spring Moon|Hong Kong
1|Summer Palace|Hong Kong
1|Sun Tung Lok|Hong Kong
1|Sushi Takeshi|Hong Kong
1|Sushi Wadatsumi|Hong Kong
1|The Chairman|Hong Kong
1|The Legacy House|Hong Kong
1|Tosca di Angelo|Hong Kong
1|Tuber Umberto Bombana|Hong Kong
1|Vea|Hong Kong
1|Whey|Hong Kong
1|Xin Rong Ji|Hong Kong
1|Yardbird|Hong Kong
1|Yat Lok|Hong Kong
1|Yat Tung Heen|Hong Kong
1|Yè Shanghai|Hong Kong
1|Yong Fu|Hong Kong
1|Zhejiang Heen|Hong Kong`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-my-2026", kind: "restaurant", label: "the MICHELIN Guide Malaysia 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/my/en/article/michelin-guide-ceremony/full-list-michelin-guide-my-2026",
    line: starLine("Malaysia 2026"),
    rows: `2|Dewakan|Kuala Lumpur
1|Akar|Kuala Lumpur
1|Beta|Kuala Lumpur
1|Chim by Chef Noom|Kuala Lumpur
1|DC. by Darren Chin/DC Restaurant|Kuala Lumpur
1|Molina|Kuala Lumpur
1|Terra Dining|Kuala Lumpur
1|Au Jardin|Penang
1|Auntie Gaik Lean's Old School Eatery|Penang`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-tw-2026", kind: "restaurant", label: "the MICHELIN Guide Taiwan 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/tw/en/article/michelin-guide-ceremony/taiwan-full-list",
    line: starLine("Taiwan 2026"),
    rows: `3|Le Palais|Taipei
3|Taïrroir|Taipei
2|Eika|Taipei
2|L'Atelier de Joël Robuchon|Taipei
2|logy|Taipei
2|Mizue|Taipei
2|Molino de Urdániz|Taipei
2|Mudan|Taipei
2|NOBUO|Taipei
2|Yu Kapo|Taipei
1|ZEA|Taipei
1|Ya Ge|Taipei
1|Wok by O'BOND|Taipei
1|Tien Hsiang Lo|Taipei
1|The Guest House|Taipei
1|T+T|Taipei
1|Sushiyoshi|Taipei
1|Sushi Ryu|Taipei
1|Sushi Kajin|Taipei
1|Sushi Akira|Taipei
1|Silks House|Taipei
1|Shin Yeh Taiwanese Signature|Taipei
1|SENS|Taipei
1|Restaurant 12|Taipei
1|Mume|Taipei
1|Mountain and Sea House|Taipei
1|Motoichi|Taipei
1|Mipon|Taipei
1|Ming Fu|Taipei
1|La Vie by Thomas Bühner|Taipei
1|Kitcho|Taipei
1|Kiku|Taipei
1|Ken Anhe|Taipei
1|INITA|Taipei
1|Impromptu by Paul Lee|Taipei
1|Hosu|Taipei
1|Golden Formosa|Taipei
1|Fujin Tree Taiwanese Cuisine & Champagne|Taipei
1|FRASSI|Taipei
1|de nuit|Taipei
1|Chuan Ya|Taipei
1|Ban Bo|Taipei
1|aMaze|Taipei
1|Ad Astra|Taipei
1|A Cut|Taipei`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-vn-2026", kind: "restaurant", label: "the MICHELIN Guide Vietnam 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/en/article/michelin-guide-ceremony/michelin-guide-vietnam-2026",
    line: starLine("Vietnam 2026"),
    rows: `1|ONVIT|Hanoi
1|Gia|Hanoi
1|Hibana by Koki|Hanoi
1|Tầm Vị|Hanoi
1|Upstairs|Ho Chi Minh City
1|Long Triều|Ho Chi Minh City
1|Ănăn Saigon/Anan Saigon|Ho Chi Minh City
1|Akuna|Ho Chi Minh City
1|CieL|Ho Chi Minh City
1|CoCo Dining|Ho Chi Minh City
1|La Maison 1888|Da Nang`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-tr-2026", kind: "restaurant", label: "the MICHELIN Guide Türkiye 2026", year: 2026, weight: 3,
    url: "https://blog.turkishairlines.com/en/a-gastronomic-perspective-on-travel-turkiyes-michelin-starred-restaurants/",
    line: starLine("Türkiye 2026"),
    rows: `2|TURK Fatih Tutak|Istanbul
2|Vino Locale|Izmir
1|Araf Istanbul/Araf|Istanbul
1|Neolokal|Istanbul
1|Arkestra|Istanbul
1|Sankai by Nagaya|Istanbul
1|Nicole|Istanbul
1|Mikla|Istanbul
1|Araka|Istanbul
1|OD Urla|Izmir
1|Teruar Urla|Izmir
1|Mezra Yalıkavak|Bodrum
1|Kitchen|Bodrum
1|Maçakızı|Bodrum
1|Revithia|Ürgüp`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-gr-2026", kind: "restaurant", label: "the MICHELIN Guide Greece 2027", year: 2027, weight: 3,
    url: "https://www.travel.gr/en/food-and-drink-en/michelin-guide-greece-2027-all-62-restaurants-and-where-the-stars-landed/",
    line: starLine("Greece 2027"),
    rows: `2|Lycabettus|Santorini
1|Aleria|Athens
1|SENSE|Athens
1|Simul|Athens
1|Delta|Athens
1|Selene|Santorini
1|Lauda|Santorini
1|Botrini's Santorini/Botrini's|Santorini`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-at-2026", kind: "restaurant", label: "the MICHELIN Guide Austria 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/at/en/article/michelin-guide-ceremony/all-starred-restaurants---michelin-guide-austria-2026",
    line: starLine("Austria 2026"),
    rows: `3|Amador|Vienna
3|Steirereck im Stadtpark/Steirereck|Vienna
2|Doubek|Vienna
2|Konstantin Filippou|Vienna
2|Mraz & Sohn|Vienna
2|Silvio Nickol Gourmet Restaurant/Silvio Nickol|Vienna
1|[aend]/aend|Vienna
1|Addiert|Vienna
1|APRON|Vienna
1|Edvard|Vienna
1|Esszimmer - Everybody's Darling|Vienna
1|Glasswing by Alexandru Simon/Glasswing|Vienna
1|Herzig|Vienna
1|JOLA|Vienna
1|OPUS|Vienna
1|Pramerl & the Wolf|Vienna
1|TIAN|Vienna
1|Z'SOM|Vienna
2|Ikarus|Salzburg
2|SENNS.Restaurant/SENNS|Salzburg
1|Esszimmer|Salzburg
1|Pfefferschiff|Salzburg
1|The Glass Garden|Salzburg
1|Artis|Graz
1|Genießerei am Markt|Graz
1|Zur goldenen Birn|Graz`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-cz-2026", kind: "restaurant", label: "the MICHELIN Guide Czechia 2025", year: 2026, weight: 3,
    url: "https://www.visitczechia.com/en-us/news/2025/11/n-michelin-guide-czechia-2025",
    line: starLine("Czechia 2025"),
    rows: `1|Taro|Prague
1|Zlatá Praha|Prague
1|Reason|Prague
1|Salabka|Prague
1|LEVITATE|Prague
1|Casa De Carli|Prague
1|Štangl|Prague
1|Field|Prague
1|La Degustation Bohême Bourgeoise|Prague`,
  },
  {
    // The rank column holds the stars.
    id: "michelin-jp-kansai-2026", kind: "restaurant", label: "the MICHELIN Guide Kyoto & Osaka 2026", year: 2026, weight: 3,
    url: "https://guide.michelin.com/qa/en/article/michelin-guide-ceremony/michelin-guide-kyoto-osaka-2026-stars-reveal",
    line: starLine("Kyoto & Osaka 2026"),
    rows: `3|Miyamasou/Miyamaso|Kyoto
3|Kashiwaya Osaka Senriyama|Osaka
2|Doppo|Kyoto
2|Tokuhamotonari/Tokuha Motonari|Kyoto
2|Higashiyama Yoshihisa|Kyoto
2|Muromachi Yui|Kyoto
2|Kodaiji Wakuden|Kyoto
2|Teruya|Osaka
1|Higashiyama Tsukasa|Kyoto
1|Miyagawacho Hotta|Kyoto
1|YOKOI|Kyoto
1|Sokkon Fujimoto|Kyoto
1|Germoglio|Kyoto
1|KOGA|Kyoto
1|MUBE|Kyoto
1|Higashiyama Ogata|Kyoto
1|Manjuji Hakuran|Kyoto
1|ima|Kyoto
1|LURRA|Kyoto
1|Tosara|Osaka
1|Numata Sou|Osaka
1|atelier HANADA|Osaka
1|Ukitacho Ima|Osaka
1|Empathie|Osaka
1|Sushi Shigenaga|Osaka
1|Hachi|Osaka`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-dubai-2026", kind: "restaurant", label: "the MICHELIN Guide Dubai 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://whatson.ae/2026/10/michelin-guide-dubai-2026/",
    line: () => "Bib Gourmand, MICHELIN Guide Dubai 2026",
    rows: `|Middle Child|Dubai
|S.E.A. Bistrot|Dubai
|Three Bros|Dubai
|YUBI|Dubai
|21 Grams|Dubai
|3Fils|Dubai
|Al Khayma Heritage Restaurant/Al Khayma Heritage|Dubai
|Bait Maryam|Dubai
|Berenjak|Dubai
|DUO Gastrobar|Dubai
|Goldfish|Dubai
|Harummanis|Dubai
|Hawkerboi|Dubai
|Khadak|Dubai
|Kinoya|Dubai
|Konjiki Hototogisu|Dubai
|REIF Japanese Kushiyaki/Reif Kushiyaki|Dubai
|Revelry|Dubai
|Shabestan|Dubai
|Sufret Maryam|Dubai`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-abudhabi-2026", kind: "restaurant", label: "the MICHELIN Guide Abu Dhabi Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/ae-az/en/article/michelin-guide-ceremony/full-list-michelin-guide-abu-dhabi-selection",
    line: () => "Bib Gourmand, MICHELIN Guide Abu Dhabi",
    rows: `|3Fils Abu Dhabi/3Fils|Abu Dhabi
|Almayass|Abu Dhabi
|Al Mrzab|Abu Dhabi
|Beirut Sur Mer|Abu Dhabi
|Bua Thai Café|Abu Dhabi
|Goldfish|Abu Dhabi
|Mika|Abu Dhabi
|Otoro|Abu Dhabi
|ryba|Abu Dhabi
|ťazal|Abu Dhabi`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-th-2026", kind: "restaurant", label: "the MICHELIN Guide Thailand 2027 Bib Gourmands", year: 2027, weight: 2,
    url: "https://www.thaiholidayguide.com/michelin-restaurants-thailand/",
    line: () => "Bib Gourmand, MICHELIN Guide Thailand 2027",
    rows: `|Krua Apsorn|Bangkok
|Baan Pee Lek|Bangkok
|Thien Duong|Bangkok
|Maan Muang|Bangkok
|Plu|Bangkok
|Keawloon|Bangkok
|Rung Rueang Tung Pork Noodle/Rung Rueang Pork Noodle|Bangkok
|Lucky Seafood|Bangkok
|Bunloet|Bangkok
|Somsak Pu Ob|Bangkok
|Janhom|Bangkok
|Kin Kub Koi|Bangkok
|Aunglo by Yangrak|Bangkok
|Ann Tha Din Daeng|Bangkok
|Kolun.h|Bangkok
|No Name Noodle|Bangkok
|Phed Phed Bistro|Bangkok
|Thai Niyom|Bangkok
|Bokkia Tha Din Daeng|Bangkok
|Pad Thai Fai Ta Lu|Bangkok
|K. Panich|Bangkok
|Beer Hima|Bangkok
|Samlor|Bangkok
|Thai Tham|Bangkok
|Ten Suns|Bangkok
|Urai Braised Goose|Bangkok
|Pae Brass Pot Porridge 38 Years|Bangkok
|Gim Nguan Noodle|Bangkok
|Hia Wan Khao Tom Pla|Bangkok
|Prik-Yuak|Bangkok
|Mae Thum Padthai Kheng|Bangkok
|Mae Prapha Crispy Pancake|Bangkok
|Duck Noodle House|Bangkok
|Jay Ngor Beef Noodle|Bangkok
|Kao Soy Prin/Khao Soi Prin|Bangkok
|SANE|Bangkok
|Gokfayuen|Bangkok
|Kamkinsuk|Bangkok
|Rue Poh|Bangkok
|Jaan Joor|Chiang Mai
|Huan Soontaree/Huen Soontaree|Chiang Mai
|Roti Pa Day|Chiang Mai
|Lung Khajohn Wat Ket|Chiang Mai
|Meena/Meena Rice Based Cuisine|Chiang Mai
|Tue Ka Ko Na Prince|Chiang Mai
|Sanae|Chiang Mai
|Khao Soi Mae Sai|Chiang Mai
|Saiyut and Doctor Sai Kitchen|Chiang Mai
|Lhongkhao Kitchen|Chiang Mai
|Euang Kam Sai|Chiang Mai
|Guay Jub Chang Moi Tat Mai|Chiang Mai
|Gongkham|Chiang Mai
|Dan Chicken Rice|Chiang Mai
|Rasik Local Kitchen|Chiang Mai
|Huen Jai Yong|Chiang Mai
|Baan Nam Ngiew Wieng Kao|Chiang Mai
|CHAWEE|Chiang Mai
|Magnolia Café|Chiang Mai
|Huen Muan Jai|Chiang Mai
|lob-baan|Phuket
|Phakakrong|Phuket
|A Pong Mae Sunee|Phuket
|Chuan Chim|Phuket
|Go Benz|Phuket
|Khao Tom Dibuk|Phuket
|Kin-Kub-Ei/Kin Kub Ei|Phuket
|Krua Baan Platong|Phuket
|Krua Kao Kuk|Phuket
|Krua Praya|Phuket
|Mor Mu Dong|Phuket
|Naam Yoi|Phuket
|One Chun/One Chun Cafe & Restaurant|Phuket
|Pa Thong Ko Mae Prani/Pathongko Mae Pranee|Phuket
|Roti Chaofa|Phuket
|Roti Thaew Nam|Phuket
|Surf & Turf by Soul Kitchen|Phuket
|The Charm Dining Gallery|Phuket
|Toh Daeng|Phuket
|Ton Mayom|Phuket`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-hk-2026", kind: "restaurant", label: "the MICHELIN Guide Hong Kong & Macau 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/hk/en/article/michelin-guide-ceremony/hong-kong-macau-full-list",
    line: () => "Bib Gourmand, MICHELIN Guide Hong Kong & Macau 2026",
    rows: `|Ah Chun Shandong Dumpling|Hong Kong
|Ăn Chơi|Hong Kong
|Art & Taste|Hong Kong
|Ba Yi|Hong Kong
|Banana Boy|Hong Kong
|Café Hunan|Hong Kong
|Cheung Hing Kee|Hong Kong
|Chiu Ka Banquet|Hong Kong
|Chiuchow Delicacies|Hong Kong
|Din Tai Fung|Hong Kong
|Dragon Inn|Hong Kong
|Dragons' Den|Hong Kong
|Eng Kee Noodle Shop|Hong Kong
|Eton|Hong Kong
|Fiata|Hong Kong
|Fisholic|Hong Kong
|Fung Shing|Hong Kong
|Glorious Cuisine|Hong Kong
|Hao Tang Hao Mian|Hong Kong
|Heartwarming|Hong Kong
|Ho Ho Chak|Hong Kong
|Ho To Tai|Hong Kong
|Hung's Delicacies|Hong Kong
|Ju Xing Home|Hong Kong
|Juno|Hong Kong
|Kai Kai/Kai Kai Dessert|Hong Kong
|Kau Kee|Hong Kong
|Keung Kee|Hong Kong
|Kung Wo Beancurd Factory|Hong Kong
|Kwan Kee Bamboo Noodles|Hong Kong
|Kwan Kee Clay Pot Rice|Hong Kong
|Lai's Kitchen|Hong Kong
|Lau Sum Kee|Hong Kong
|Little Napoli|Hong Kong
|Lucky Indonesia|Hong Kong
|Lulu Baobao|Hong Kong
|Mak Man Kee|Hong Kong
|Megan's Kitchen|Hong Kong
|Po Kee|Hong Kong
|Putien|Hong Kong
|Samsen|Hong Kong
|Sang Kee|Hong Kong
|Saya|Hong Kong
|She Wong Leung|Hong Kong
|Shek Kee Kitchen|Hong Kong
|Ship Kee|Hong Kong
|Shugetsu Ramen/Shugetsu|Hong Kong
|Siaw|Hong Kong
|Sing Kee|Hong Kong
|Sister Wah|Hong Kong
|Tai Wai Dining Room|Hong Kong
|Tai Wing Wah|Hong Kong
|Tai Woo|Hong Kong
|Tak Kee|Hong Kong
|Takeya|Hong Kong
|Tasty|Hong Kong
|Thai Pai Dong|Hong Kong
|Tim Ho Wan|Hong Kong
|Tin Hung|Hong Kong
|Trusty Congee King|Hong Kong
|Tsim Chai Kee|Hong Kong
|Twins Liangpi|Hong Kong
|Uncle Quek|Hong Kong
|Wang Fu|Hong Kong
|Wing Lai Yuen|Hong Kong
|Yi Jia|Hong Kong
|Yuan is Here|Hong Kong
|Yue Kee|Hong Kong`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-my-2026", kind: "restaurant", label: "the MICHELIN Guide Malaysia 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/my/en/article/michelin-guide-ceremony/full-list-michelin-guide-my-2026",
    line: () => "Bib Gourmand, MICHELIN Guide Malaysia 2026",
    rows: `|Ah Hei Bak Kut Teh|Kuala Lumpur
|Aliyaa|Kuala Lumpur
|Anak Baba|Kuala Lumpur
|Coast by Kayra|Kuala Lumpur
|Congkak|Kuala Lumpur
|De. Wan 1958/De Wan 1958|Kuala Lumpur
|Foong Lian|Kuala Lumpur
|Gulainya|Kuala Lumpur
|Hai Kah Lang|Kuala Lumpur
|Heun Kee Claypot Chicken Rice|Kuala Lumpur
|Hing Kee Bakuteh|Kuala Lumpur
|Hor Poh Cuisine|Kuala Lumpur
|Jalan Ipoh Claypot Chicken Rice|Kuala Lumpur
|Lai Foong Lala Noodles|Kuala Lumpur
|Lama|Kuala Lumpur
|Leen's|Kuala Lumpur
|MTR 1924|Kuala Lumpur
|Nam Heong Chicken Rice|Kuala Lumpur
|Nasi Ayam Hainan Chee Meng|Kuala Lumpur
|Nirwana|Kuala Lumpur
|Roti by d'Tandoor|Kuala Lumpur
|Sao Nam|Kuala Lumpur
|Sek Yuen|Kuala Lumpur
|Sin Kiew Yee Shin Kee Beef Noodles|Kuala Lumpur
|Wong Mei Kee|Kuala Lumpur
|Ah Boy Koay Teow Th'ng|Penang
|Awesome Char Koay Teow|Penang
|Bee Hwa Cafe|Penang
|Bibik's Kitchen|Penang
|Bridge Street Prawn Noodle|Penang
|Communal Table by Gēn|Penang
|Duck Blood Curry Mee|Penang
|Ghee Lian|Penang
|Green House Prawn Mee & Loh Mee|Penang
|Hot Bowl White Curry Mee|Penang
|Ivy's Nyonya Cuisine|Penang
|Laksalicious|Penang
|Ming Qin Charcoal Duck Egg Char Koay Teow|Penang
|Moh Teng Pheow Nyonya Koay|Penang
|My Own Café|Penang
|Neighbourwood|Penang
|Penang Road Famous Laksa|Penang
|Rasa Rasa|Penang
|Ravi's Famous Apom Manis|Penang
|Sardaarji|Penang
|Siam Road Char Koay Teow|Penang
|Sifu|Penang
|Sister Yao's Char Koay Kak|Penang
|Taman Bukit Curry Mee|Penang
|Teksen|Penang
|Thara|Penang
|Wan Dao Tou Assam Laksa|Penang
|Winn's Cafe|Penang`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-jp-kansai-2026", kind: "restaurant", label: "the MICHELIN Guide Kyoto & Osaka 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/en/jp/kyoto-region/kyoto/restaurants/bib-gourmand",
    line: () => "Bib Gourmand, MICHELIN Guide Kyoto & Osaka 2026",
    rows: `|Kiichi/Kombu to Men Kiichi|Kyoto
|Teuchisoba Kanei|Kyoto
|Itsutsu|Kyoto
|Ikkon Uehara|Kyoto
|Noodle Shop Rennosuke|Kyoto
|KOKAGE|Kyoto
|Chikuyuan Taro no Atsumori|Kyoto
|KASHIWAI|Kyoto
|Saryo Tesshin|Kyoto
|Shichiku Kiko|Kyoto
|Bistro Cerisier|Kyoto
|Sambongi Shoten|Kyoto
|Eitaroya|Kyoto
|Soba Rojina|Kyoto
|UZU Kyoto|Kyoto
|Sushizen|Kyoto
|Fuyacho Kuraku|Kyoto
|Bistro Yanagihara|Kyoto
|Sumiyakisosaitoriya Hitomi|Kyoto
|Ramenya Fujitora|Kyoto
|Kyogoku Kaneyo|Kyoto
|Washoku Haru|Kyoto
|Deux Filles|Kyoto
|Lapintaika|Kyoto
|Izugen|Kyoto
|Saketosakana DNA|Kyoto
|Muromachi Kaji|Kyoto
|Kanesho|Kyoto
|Izuu|Kyoto
|Bocca del Vino|Kyoto
|Gombei|Kyoto
|Komedokoro Inamoto|Kyoto
|Oito|Kyoto
|Tan|Kyoto
|Gion Yorozuya|Kyoto
|Choshoku Kishin|Kyoto
|Ryoriya Otaya|Kyoto
|Asperge Blanche|Kyoto
|Juu-go|Kyoto
|Canton Shunsai Ikki|Kyoto
|Ramen Touhichi|Kyoto
|sonoba|Kyoto
|KORISU|Kyoto
|Kikunoi Mugesambo|Kyoto
|Muginoyoake|Kyoto
|Shigetsu|Kyoto
|Jukuseibuta Kawamura|Kyoto
|Chukashunsai Morimoto|Osaka
|Tonkatsu Minato|Osaka
|PRESTAU|Osaka
|Daidokoro Kamiya|Osaka
|Macauda|Osaka
|Ramen Kuon|Osaka
|Sumibi Iwata|Osaka
|Sumitakumi Mikuriya/Sumisho Mikuriya|Osaka
|Ueroku wine|Osaka
|Kyomachibori Nakamura|Osaka
|AKA to SHIRO|Osaka
|La bonne tâche|Osaka
|il luogo di TAKEUCHI|Osaka
|Sushidokoro Kaihara|Osaka
|tanpopo|Osaka
|Shokudo Akari|Osaka
|Az|Osaka
|Shuko Osaka Manpukudou|Osaka
|Mugito Mensuke|Osaka
|kushiage 010|Osaka
|Ayamuya|Osaka
|Oribe|Osaka
|Oudon Yomogi|Osaka
|Sakamoto Sushi|Osaka
|Kamigata Rainbow|Osaka
|Tonkatsu Fujii|Osaka
|Tonkatsu KATSU Hana|Osaka
|PITAK GOHAN|Osaka
|Ramen Hayato|Osaka
|Sobakiri Gaku|Osaka
|DIVA|Osaka
|Chukasoba Mugen|Osaka
|Naniwa Okina|Osaka
|Sobakiri Arabompu|Osaka
|Suigyo Murabayashi|Osaka
|Sushitsune|Osaka
|Aozora blue|Osaka
|Sobakiri Karani|Osaka
|Benikurage|Osaka
|gastroteka bimendi|Osaka
|au soleil couchant|Osaka
|Osteria La Cicerchia|Osaka
|Sakeya Sakana Yoshimura|Osaka
|Ayamedo|Osaka
|Udondokoro Shigemi|Osaka
|Mendokoro Subete|Osaka
|bistrot neuf|Osaka
|Tenboshi|Osaka`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-tokyo-2026", kind: "restaurant", label: "the MICHELIN Guide Tokyo 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/jp/en/article/michelin-guide-ceremony/michelin-guide-tokyo-2026-bib-gourmand",
    line: () => "Bib Gourmand, MICHELIN Guide Tokyo 2026",
    rows: `|Loiseau de France|Tokyo
|Yaesu Unagi Hashimoto|Tokyo
|Teuchi Asama|Tokyo
|Biriyani Osawa|Tokyo
|Sobakiri Suzuki|Tokyo
|Shinrakuki|Tokyo
|Night Market|Tokyo
|Yoshoku Edoya|Tokyo
|Zupperia Osteria Pitigliano|Tokyo
|Ginza Katsukami II|Tokyo
|Sobakappo Nagano|Tokyo
|Shokudo Wata|Tokyo
|Gigio|Tokyo
|Ginza HARU CHAN Ramen|Tokyo
|Shutei Tanaka|Tokyo
|Teuchisoba Jiyusan|Tokyo`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-vn-2026", kind: "restaurant", label: "the MICHELIN Guide Vietnam 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/en/article/michelin-guide-ceremony/michelin-guide-vietnam-2026",
    line: () => "Bib Gourmand, MICHELIN Guide Vietnam 2026",
    rows: `|Bánh Cuốn Gia Truyền Thanh Vân|Hanoi
|Mammom|Hanoi
|Phở Hà Hàng Hòm|Hanoi
|Bánh Canh Cua Bà Ba|Ho Chi Minh City
|Bánh Cuốn Tây Hồ 127|Ho Chi Minh City
|Bún Riêu Yến|Ho Chi Minh City
|Chị Mơ|Ho Chi Minh City
|La Lola|Ho Chi Minh City
|Bà Vui|Da Nang
|Bánh Bèo - Bánh Đập|Da Nang
|Lê Gia Khang|Da Nang`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-tr-2026", kind: "restaurant", label: "the MICHELIN Guide Türkiye Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/kr/ko/selection/turkey/restaurants/bib-gourmand",
    line: () => "Bib Gourmand, MICHELIN Guide Türkiye",
    rows: `|Ali Ocakbaşı Karaköy/Ali Ocakbaşı|Istanbul
|SADE Beş Denizler Mutfağı/Sade|Istanbul
|Cuma|Istanbul
|Foxy Nişantaşı/Foxy|Istanbul
|Mahir Lokantası|Istanbul
|Nazende Cadde|Istanbul
|Tershane|Istanbul
|Tavacı Recep Usta Bostancı/Tavacı Recep Usta|Istanbul
|Pandeli|Istanbul
|Casius Antioch Kitchen|Istanbul
|Tatbak|Istanbul
|Ahmet Ustam Ocakbaşı|Istanbul
|mutfakkoz|Istanbul
|Karaköy Lokantası|Istanbul
|Yanyalı Fehmi Lokantası|Istanbul
|Mandalya|Bodrum
|Otantik Ocakbaşı|Bodrum
|Bağarası|Bodrum
|Beynel|Bodrum
|Arka Ristorante Pizzeria|Bodrum
|Kısmet Lokantası|Bodrum
|Partal Kardeşler Balık Restorant/Partal Kardeşler|Izmir
|Beğendik Abi|Izmir
|Tavacı Recep Usta Alsancak/Tavacı Recep Usta|Izmir
|Kemal'in Yeri|Izmir
|Ayşa Boşnak Börekçisi|Izmir
|Aslında Meyhane|Izmir
|Adil Müftüoğlu|Izmir
|LA Mahzen|Izmir
|7 Kapı Ocakbaşı|Antalya
|Volkan Şişçi Kadir'in Yeri|Antalya
|Vahap Restaurant|Antalya
|Sıralı Kebap|Antalya
|Kasap Şeref Izgara|Antalya
|Halis Erzurum Cağ Kebabı|Antalya
|Boğaziçi Lokantası|Ankara
|Düveroğlu|Ankara
|Kebapçı Emin Usta|Ankara
|Göksu Lokantası|Ankara
|Afitap Meyhane Tunus|Ankara
|Halden Bistro|Ankara
|Mutlu Döner|Ankara
|Taka Balık|Ankara
|Old Greek House|Ürgüp
|Aravan Evi|Ürgüp
|Babayan Evi Restaurant/Babayan Evi|Ürgüp
|Happena|Nevşehir
|Topdeck Cave|Nevşehir
|İmam Çağdaş|Gaziantep`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-gr-2026", kind: "restaurant", label: "the MICHELIN Guide Greece 2027 Bib Gourmands", year: 2027, weight: 2,
    url: "https://www.travel.gr/en/food-and-drink-en/michelin-guide-greece-2027-all-62-restaurants-and-where-the-stars-landed/",
    line: () => "Bib Gourmand, MICHELIN Guide Greece 2027",
    rows: `|Zohos|Athens
|Upon|Athens
|Akra|Athens
|Pharaoh|Athens
|Nolan|Athens
|Deka Trapezia|Thessaloniki
|Menou me… Nou/Menou me Nou|Thessaloniki
|+Trofi/Trofi|Thessaloniki
|Tria Gourounakia|Thessaloniki
|To Manitari|Thessaloniki`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-at-2026", kind: "restaurant", label: "the MICHELIN Guide Austria 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://www.1000thingsmagazine.com/de/a/2188854/bib-gourmand-oesterreich-2026/",
    line: () => "Bib Gourmand, MICHELIN Guide Austria 2026",
    rows: `|Gasthaus Tante Liesl|Vienna
|Rosi|Vienna
|TIAN Bistro am Spittelberg/TIAN Bistro|Vienna
|Brandstätter|Salzburg
|Rauch & Rebe|Graz`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-at-2025", kind: "restaurant", label: "the MICHELIN Guide Austria 2025 Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/at/en/article/michelin-guide-ceremony/43-bib-gourmands-for-austria-guide-michelin",
    line: () => "Bib Gourmand, MICHELIN Guide Austria 2025",
    rows: `|Chez Bernard|Vienna
|LOLA|Vienna
|MAST Weinbistro/MAST|Vienna
|Meierei im Stadtpark|Vienna
|Mochi|Vienna
|Woracziczky|Vienna
|Mohrenwirt|Graz`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-cz-2026", kind: "restaurant", label: "the MICHELIN Guide Czechia Bib Gourmands", year: 2026, weight: 2,
    url: "https://foodle.pro/restaurants/michelin-star-restaurants/bib-gourmand/c-czechia/prague/year-2026",
    line: () => "Bib Gourmand, MICHELIN Guide Czechia",
    rows: `|Biskup|Prague
|Sugo Pasta Bar|Prague
|SKÔ|Prague
|Šnycl|Prague
|PHO 100|Prague
|U Matěje|Prague
|Výčep|Prague
|U Kalendů|Prague
|The Eatery|Prague
|Dejvická 34/Dejvická 34 by Tomáš Černý|Prague
|Na Kopci|Prague
|Alma|Prague
|Bar ATELIER & Bistro/Atelier|Brno
|Valoria|Brno`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-hu-2026", kind: "restaurant", label: "the MICHELIN Guide Hungary 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://www.offbeatbudapest.com/top10/michelin-bib-gourmand-restaurants-budapest/",
    line: () => "Bib Gourmand, MICHELIN Guide Hungary 2026",
    rows: `|N28 Wine and Kitchen/N28|Budapest
|Cabrio|Budapest
|Goli|Budapest`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-nl-2026", kind: "restaurant", label: "the MICHELIN Guide Netherlands 2026 Bib Gourmands", year: 2026, weight: 2,
    url: "https://www.yourlittleblackbook.me/fr/nieuwe-bib-gourmand-restaurants-nederland-2026/",
    line: () => "Bib Gourmand, MICHELIN Guide Netherlands 2026",
    rows: `|FuLu Mandarin|Amsterdam
|Utage|Amsterdam
|Boon & De Koot|Amsterdam
|Ramen Kitanoya|The Hague`,
  },
  {
    // Good food at a fair price: the everyday tables beside the stars.
    id: "bib-nl-2025", kind: "restaurant", label: "the MICHELIN Guide Netherlands 2025 Bib Gourmands", year: 2026, weight: 2,
    url: "https://guide.michelin.com/nl/nl/article/michelin-guide-ceremony/de-volledige-lijst-van-de-bib-gourmand-restaurants-in-de-michelin-gids-nederland-2025",
    line: () => "Bib Gourmand, MICHELIN Guide Netherlands 2025",
    rows: `|A-Fusion|Amsterdam
|Alba|Amsterdam
|Auberge|Amsterdam
|Fa. Pekelhaaring/Pekelhaaring|Amsterdam
|Gitane|Amsterdam
|Marie|Amsterdam
|Oriole|Amsterdam
|Rijsel|Amsterdam
|Scheepskameel|Amsterdam
|Sea Palace|Amsterdam
|Serre|Amsterdam
|Wils Bakery Café|Amsterdam
|Asian Glories|Rotterdam
|Rotonde|Rotterdam
|Vineum|Rotterdam
|Basaal|The Hague
|De Basiliek|The Hague
|Restaurant ñ|The Hague
|Resumé by 6&24/Resumé|The Hague
|Tapisco|The Hague
|Restaurant Blauw/Blauw|Utrecht
|Héron|Utrecht`,
  },
  {
    id: "chili-picks-restaurant", group: "chili-picks", kind: "restaurant", label: "Chili's picks", year: 2026, weight: 2, url: "",
    line: () => "A Chili pick",
    rows: `|1-Atico/1-Altitude Atico|Singapore
|27 Degrees West|Singapore
|Artemis Grill|Singapore
|Atlas Coffeehouse|Singapore
|Bee's Knees|Singapore
|Bhoomi by Milind Sovani|Singapore
|Buona Terra|Singapore
|Burnt Ends|Singapore
|Burrata Joy|Singapore
|Como Cuisine|Singapore
|Coucou|Singapore
|Dumpling Darlings|Singapore
|Dusk Restaurant & Bar|Singapore
|Firangi Superstar|Singapore
|FIRE Restaurant/FIRE|Singapore
|Flutes|Singapore
|Italian Osterria|Singapore
|JAAN|Singapore
|KOMA|Singapore
|La Pizzaiola|Singapore
|Lavi Taco|Singapore
|LAVO|Singapore
|Level 33|Singapore
|Limoncello|Singapore
|Margarita's Dempsey/Margarita's|Singapore
|Mercí Marcel|Singapore
|Monti|Singapore
|NOX - Dine in the Dark/NOX|Singapore
|Restaurant Labyrinth|Singapore
|Revolver|Singapore
|Shikar|Singapore
|Spago|Singapore
|Super Loco|Singapore
|The Cliff|Singapore
|The Coconut Club|Singapore
|The Glasshouse|Singapore
|Thevar|Singapore
|Trapizza|Singapore
|VUE|Singapore
|Chip Bee Bistro|Singapore
|Cha Cha Cha|Singapore
|Hot Chix|Singapore
|The SummerHouse|Singapore
|La Vache|Singapore
|Temper|Singapore
|FURA|Singapore
|Belimbing|Singapore
|Sophia|Singapore
|Leila|Singapore
|HighHouse|Singapore
|ANJU|Singapore
|Siri House|Singapore
|Appetite|Singapore
|Maggie's|Singapore
|Cudo|Singapore
|Pasta Grove|Singapore
|Jungle|Singapore
|Claudine|Singapore
|Smolder Seafood Grill|Singapore
|Born|Singapore
|NAEUM|Singapore
|Pasta Bar|Singapore
|Mama Shelter|Singapore`,
  },
  {
    id: "chili-picks-coffee", group: "chili-picks", kind: "coffee", label: "Chili's picks", year: 2026, weight: 2, url: "",
    line: () => "A Chili pick",
    rows: `|Baker & Cook|Singapore
|Common Man Coffee Roasters|Singapore
|Big Short Coffee|Singapore
|June Coffee|Singapore
|Puzzle Coffee|Singapore
|Acoustics Coffee Bar|Singapore
|Nickel|Singapore
|King's Cart Coffee Factory|Singapore
|Strangers at Work|Singapore
|Atlas Coffeehouse|Singapore
|Tolido's Espresso Nook|Singapore
|Bearded Bella|Singapore
|SYIP|Singapore
|The Glasshouse|Singapore
|Bee Hoe Coffee|Singapore
|Kopi Khoo|Singapore
|Champion Bolo Bun|Singapore
|Pout Rooftop Cafe|Singapore
|Sojourner|Singapore
|Hello Arigato|Singapore
|Open Secret|Singapore
|Abseil|Singapore
|Together|Singapore
|2050 Coffee|Singapore
|Trifecta Rider's Lounge|Singapore
|Lazy Cloud|Singapore
|Analogue Anonymous|Singapore
|Romme|Singapore
|The Ice Bath Club|Singapore
|Borderless Coffee|Singapore
|Alchemist|Singapore
|Nylon|Singapore
|Glass Roasters|Singapore
|Ceres|Singapore
|Homeground Coffee Roasters|Singapore
|Koki Alternative Bread Bar|Singapore`,
  },
  {
    id: "chili-picks-bar", group: "chili-picks", kind: "bar", label: "Chili's picks", year: 2026, weight: 2, url: "",
    line: () => "A Chili pick",
    rows: `|Emerald Hill No. 5|Singapore
|El Chido|Singapore
|Roxy Bar|Singapore
|Taylor Adam|Singapore
|Jigger & Pony|Singapore
|Last Word|Singapore
|Atlas|Singapore
|Offtrack|Singapore
|Nutmeg & Clove|Singapore
|Native|Singapore
|Manhattan|Singapore
|Long Bar|Singapore
|Lantern|Singapore
|Live Twice|Singapore
|Dimple|Singapore
|Moonstone|Singapore
|Secret Mermaid|Singapore
|28 Hong Kong Street|Singapore
|Juice|Singapore
|Bar Bon Funk|Singapore
|Aniba|Singapore
|North Miznon|Singapore
|Tippling Club|Singapore
|Wildcard|Singapore
|Night Hawk|Singapore
|Republic Hall|Singapore
|Bitters & Love|Singapore
|Casa Vostra|Singapore
|Gotti|Singapore
|Bar Somma|Singapore
|Origin Bar|Singapore
|Side Door|Singapore
|Cat Bite Club|Singapore
|Sago House|Singapore
|Employees Only|Singapore
|Fura|Singapore
|Silly Goose|Singapore
|RPM by D. Bespoke|Singapore
|Bartenders of Pony|Singapore
|Mr. Stork|Singapore
|Stay Gold|Singapore`,
  },
];

/** The world's old institutions, each known for one dish: everyday places, so they count as local. */
const LEGENDS: GuideList = {
  id: "tasteatlas-legends", kind: "restaurant", label: "TasteAtlas' 100 legendary restaurants", year: 2026, weight: 2.5, local: true,
  url: "https://www.tasteatlas.com/best/legendary-restaurants",
  line: () => "On TasteAtlas' 100 legendary restaurants",
  rows: `|La Fonda del Tío|Bariloche
|Don Julio|Buenos Aires
|El Cuartito|Buenos Aires
|Güerrín|Buenos Aires
|St. Peter Stiftskulinarium|Salzburg
|Figlmüller|Vienna
|Chez Léon|Brussels
|Ćevabdžinica Željo/Željo|Sarajevo
|Bolinha|São Paulo
|Mocotó|São Paulo
|La Banquise|Montreal
|Schwartz's Deli/Schwartz's|Montreal
|Quanjude Roast Duck/Quanjude|Beijing
|Mak's Noodle|Hong Kong
|Restaurante Fernando/Fernando's|Macau
|La Puerta Falsa|Bogotá
|Café Imperial|Prague
|Koshary Abou Tarek/Abou Tarek|Cairo
|Sobhy Kaber|Cairo
|E Pellicci/E. Pellicci|London
|Goddards at Greenwich|London
|Poppies Fish and Chips/Poppies|London
|Rules Restaurant/Rules|London
|Brasserie Georges|Lyon
|Au Pied de Cochon|Paris
|Bouillon Chartier|Paris
|Le Procope|Paris
|Le Relais de l'Entrecôte|Paris
|Früh am Dom|Cologne
|Hofbräuhaus München/Hofbräuhaus|Munich
|O Thanasis|Athens
|Strofi|Athens
|Gundel|Budapest
|Peter Cat|Kolkata
|Paragon Restaurant/Paragon|Kozhikode
|Tunday Kababi|Lucknow
|Gulati|New Delhi
|Karim's|New Delhi
|Warung Mak Beng|Sanur
|Trattoria della Gigina|Bologna
|Trattoria Mario|Florence
|Antica Trattoria della Pesa|Milan
|Gino e Toto Sorbillo/Sorbillo|Naples
|The Ancient Pizzeria by Michele/L'Antica Pizzeria da Michele/Da Michele|Naples
|Trattoria da Nennella/Da Nennella|Naples
|Pizzeria Starita a Materdei/Starita|Naples
|Felice a Testaccio|Rome
|Da Enzo al 29|Rome
|Trattoria Al Gazzettino|Venice
|Antica Bottega del Vino|Verona
|Bannai Shokudo|Kitakata
|Sapporo Beer Garden|Sapporo
|Okonomiyaki Mizuno/Mizuno|Osaka
|Jabri Restaurant/Jabri|Amman
|The Carnivore/Carnivore|Nairobi
|Senoji Kibininė|Trakai
|Karne Garibaldi|Guadalajara
|Café de Tacuba|Mexico City
|El Cardenal|Mexico City
|Los Panchos|Mexico City
|El Rey del Cabrito|Monterrey
|Caesar's|Tijuana
|Bolsi|Asunción
|El Bolivariano|Lima
|Cafe Adriatico|Manila
|Pod Aniolami/Pod Aniołami|Krakow
|Stary Dom|Warsaw
|Adega das Gravatas|Lisbon
|Laurentina Restaurante/Laurentina - O Rei do Bacalhau/Laurentina|Lisbon
|Café Santiago|Porto
|Tri Šešira|Belgrade
|Jumbo Seafood|Singapore
|Tosokchon|Seoul
|7 Portes|Barcelona
|Can Culleretes|Barcelona
|El Faro de Cádiz|Cádiz
|Sobrino de Botín/Restaurante Botín|Madrid
|Casa Alberto|Madrid
|Casa Labra|Madrid
|El Pimpi|Málaga
|Gandarias/Taberna Gandarias|San Sebastián
|El Rinconcillo|Seville
|Swiss Chuchi|Zürich
|Zeughauskeller|Zürich
|Thipsamai|Bangkok
|Uludağ Kebapçısı Cemal & Cemil Usta/Uludağ Kebapçısı|Bursa
|İmam Çağdaş|Gaziantep
|Hacı Abdullah Lokantası|Istanbul
|Union Oyster House|Boston
|82 Queen|Charleston
|Hyman's Seafood|Charleston
|Musso & Frank Grill|Los Angeles
|Joe's Stone Crab|Miami Beach
|Antoine's Restaurant/Antoine's|New Orleans
|Commander's Palace|New Orleans
|Mother's Restaurant/Mother's|New Orleans
|Katz's Delicatessen|New York
|Tadich Grill|San Francisco
|Skylight Inn/The Skylight Inn|Ayden
|Phở Gia Truyền Bát Đàn/Phở Bát Đàn|Hanoi`,
};

/** data/locals.ts as lists. One publisher's lists for a city share a group, so they count as one voice. */
const LOCALS: GuideList[] = LOCAL_ROWS.trim().split("\n").map((row, i) => {
  const [kind, city, type, by, url, names] = row.split("|");
  return {
    id: `local-${i}`, group: `local-${by}-${city}`, kind: kind as GuideKind, label: by, year: 2026, url, weight: 2, local: true,
    line: () => `A ${type === "classic" ? "local classic" : "city favourite"}, from ${by}`,
    rows: names.split(";").map((n) => `|${n}|${city}`).join("\n"),
  };
});

export const GUIDE_LISTS: GuideList[] = [...AWARDS, LEGENDS, ...LOCALS];
