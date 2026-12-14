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
  /** How a place on it is described: "No. 9 on Asia's 50 Best Bars 2026". */
  line: (rank?: number, award?: string) => string;
  rows: string;
};

const ranked = (label: string) => (rank?: number) => (rank ? `No. ${rank} on ${label}` : `On ${label}`);

export const GUIDE_LISTS: GuideList[] = [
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
2|Gaggan|Bangkok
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
3|Gaggan|Bangkok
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
    // Only shops whose city is certain; the list itself names countries.
    rows: `2|Tim Wendelboe|Oslo
4|Only Coffee Project|Sydney
5|Toby's Estate Coffee Roasters|Sydney
6|Apartment Coffee|Singapore
7|Gota Coffee Experts|Vienna
8|Story of Ono|Kuala Lumpur
9|Tropicalia Coffee|Bogotá
10|Tanat|Paris
15|Nemesis Coffee|Vancouver
19|Hola Coffee|Madrid
22|Momos Coffee|Busan
27|Proud Mary Coffee|Melbourne
28|Koffee Mameya Kakeru|Tokyo
29|Coffee Anthology|Melbourne
34|Yardstick|Makati
42|Faro|Rome
54|Single O|Sydney
63|Ditta Artigianale|Florence
83|D·Origen Coffee Roasters|Barcelona
95|Metric|Chicago`,
  },
  {
    id: "apac-coffee-2026", kind: "coffee", label: "Asia Pacific's 100 Best Coffee Shops 2026", year: 2026, weight: 2.5,
    url: "https://littlebigreddot.com/asia-pacific-100-best-coffee-shops-2026-singapore-apartment-coffee/",
    line: ranked("Asia Pacific's 100 Best Coffee Shops 2026"),
    rows: `1|Apartment Coffee|Singapore
36|Alchemist|Singapore
38|Homeground Coffee Roasters|Singapore
50|The Community Coffee|Singapore
55|Cata Coffee|Singapore
90|Populus Cafe/The Populus|Singapore`,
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
17|3 Fils Dubai/3 Fils|Dubai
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
42|3 Fils Abu Dhabi/3 Fils|Abu Dhabi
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
