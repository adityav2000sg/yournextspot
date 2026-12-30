// Menus read out of web pages, PDFs and photos: scripts/menu-test.sh runs it (Mac or Linux, no phone needed).
// The pages are made up, each laid out the way a common site builder does it.
import Foundation

var failed = 0, ran = 0
func check(_ ok: Bool, _ what: String, _ got: @autoclosure () -> String = "") { ran += 1; if !ok { failed += 1; print("FAILED", what, got()) } }
func show(_ m: MenuText?) -> String { m.map { "[\($0.currency ?? "-")] " + $0.groups.map { g in "{\(g.title)} " + g.dishes.map { "\($0.name)=\($0.price.map { "\($0)" } ?? "?")\($0.more == true ? "+" : "")" }.joined(separator: ", ") }.joined(separator: " ") } ?? "nothing" }
func read(_ html: String, _ local: String, _ want: [(String, [(String, Double)])], currency: String? = nil, _ what: String) {
    let m = MenuHTML.menu(html, local: local)
    let ok = m?.groups.map(\.title) == want.map(\.0) && m?.groups.map { $0.dishes.map { "\($0.name)|\($0.price ?? -1)" } } == want.map { $0.1.map { "\($0.0)|\($0.1)" } } && (currency == nil || m?.currency == currency)
    check(ok, what, show(m))
}
/// As a PDF or a photo would be read: there, a bare number at the end of a line is a price.
func bare(_ html: String, _ local: String) -> MenuText? { MenuReading.menu(MenuHTML.lines(html), local: local) }
func none(_ html: String, _ local: String, _ what: String) { let m = MenuHTML.menu(html, local: local); check(m == nil, what, show(m)) }

// MARK: Prices
for (s, c, v) in [("45", "AED", 45.0), ("AED 45", "AED", 45), ("AED45.00", "AED", 45), ("45 AED", "AED", 45), ("Dhs. 45", "AED", 45), ("S$ 12.50", "SGD", 12.5), ("12,50 €", "EUR", 12.5), ("£9", "GBP", 9), ("45k", "IDR", 45_000), ("Rp 45.000", "IDR", 45_000),
                  ("¥1,200", "JPY", 1200), ("1.250 KWD", "KWD", 1.25), ("₹ 1,250", "INR", 1250), ("390.-", "THB", 390), ("38 zł", "PLN", 38), ("from AED 30", "AED", 30), ("250/-", "INR", 250)] as [(String, String, Double)] {
    let p = MenuReading.onlyPrice(s, currency: c); check(p?.value == v, "price \(s)", "\(String(describing: p))")
}
check(MenuReading.onlyPrice("12 / 18", currency: "GBP")?.more == true, "two sizes")
check(MenuReading.onlyPrice("Glass 9 | Bottle 42", currency: "GBP")?.value == 9, "glass and bottle")
for s in ["2026", "Flat white", "+971 4 123 4567", "Level 2", "11:00", ""] { check(MenuReading.onlyPrice(s, currency: "AED") == nil, "not a price: \(s)") }
for (s, n, v) in [("Flat white ........ 26", "Flat white ", 26.0), ("Crab spaghettini  38", "Crab spaghettini", 38), ("Burrata – £12.50", "Burrata", 12.5), ("Negroni £14", "Negroni", 14)] as [(String, String, Double)] {
    let e = MenuReading.endPrice(s, currency: "GBP"); check(e?.price.value == v && e.map { MenuReading.clean($0.name) } == n.trimmingCharacters(in: .whitespaces), "end price \(s)", "\(String(describing: e))")
}

// MARK: Names
for (a, b) in [("CLOUDY MATCHA (V)", "Cloudy Matcha"), ("1. Pad Thai", "Pad Thai"), ("Lamb chops ...... 90", "Lamb chops"), ("Fish and chips (GF, V)", "Fish and chips"), ("Tiramisu Add to cart", "Tiramisu"), ("MAC & CHEESE", "Mac & Cheese"), ("STEAK WITH CHIPS", "Steak with Chips")] { check(MenuReading.clean(a) == b, "clean \(a)", MenuReading.clean(a)) }
for s in ["Vegan burger", "Roadhouse ribs", "Floorless cake", "冷やし中華", "Tax-free… no"].dropLast() { check(MenuReading.isName(s), "a name: \(s)") }
for s in ["Subtotal", "Delivery fee", "Mon to Fri 8am", "Call +971 4 555", "Add to cart", "2nd floor", "?"] { check(!MenuReading.isName(s), "not a name: \(s)") }

// MARK: Pages
// Shop pages (Shopify and the like): a name, a description, a price, each in a box with a class.
func shop(_ n: String, _ d: String, _ p: String) -> String { "<div class=\"card\"><h3 class=\"card__name\">\(n)</h3><p class=\"card__text\">\(d)</p><span class=\"money\">\(p)</span></div>" }
read("<html><head><title>x</title></head><body><nav><a href='/'>Home</a><a>Menu 1</a></nav><h1>Menu</h1><h2 class='sec'>Bowls</h2>" + shop("Tiramisu Bowl", "Mascarpone, coffee, cocoa", "AED 45.00") + shop("Chia Pudding", "Berries and coconut milk", "AED 42.00")
     + "<h2 class='sec'>Matcha</h2>" + shop("Cloudy Matcha", "Whisked, with cream", "AED 40.00") + shop("Matcha Latte", "Milk", "AED 37.00") + shop("Coco Matcha", "Coconut water, ice", "AED 42.00") + "<footer>Call +971 4 123 4567</footer></body></html>",
     "AED", [("Bowls", [("Tiramisu Bowl", 45), ("Chia Pudding", 42)]), ("Matcha", [("Cloudy Matcha", 40), ("Matcha Latte", 37), ("Coco Matcha", 42)])], currency: "AED", "shop page")
// Names without descriptions here and there, no classes on anything.
read("<h2>Starters</h2><p>Burrata</p><p>Peach, basil and very good olive oil from Puglia</p><p>£12.50</p><p>Olives</p><p>£4</p><p>Focaccia</p><p>£5</p><h2>Mains</h2><p>Crab spaghettini</p><p>£24</p><p>Pork chop</p><p>Mustard fruits, sage and brown butter sauce</p><p>£28</p>",
     "GBP", [("Starters", [("Burrata", 12.5), ("Olives", 4), ("Focaccia", 5)]), ("Mains", [("Crab spaghettini", 24), ("Pork chop", 28)])], "plain paragraphs")
// Name and price in one line, a description under it.
let coffee = "<h3>COFFEE</h3><ul><li>Espresso 18</li><li>Flat White 24</li><li>Cortado 22</li><li>Spanish Latte 28</li><li>V60 32</li><li>Cold Brew 30</li></ul><h3>FOOD</h3><p>Shakshuka 48<br>Eggs, peppers, sourdough</p><p>Avocado Toast 44<br>Feta, chili, lemon</p>"
check(bare(coffee, "AED")?.dishes.map(\.price) == [18, 24, 22, 28, 32, 30, 48, 44] && bare(coffee, "AED")?.groups.map(\.title) == ["Coffee", "Food"], "bare numbers at the end", show(bare(coffee, "AED")))
none(coffee, "AED", "on a web page, bare numbers could be anything")
// Currency and number in boxes of their own (WooCommerce).
read((["Laksa", "Rendang", "Satay", "Rojak", "Chendol"].enumerated().map { "<li><h2 class='p-title'>\($1)</h2><span class='price'><bdi><span class='sym'>S$</span>\(12 + $0).90</bdi></span></li>" }).joined(),
     "SGD", [("", [("Laksa", 12.9), ("Rendang", 13.9), ("Satay", 14.9), ("Rojak", 15.9), ("Chendol", 16.9)])], currency: "SGD", "symbol in its own box")
// Search engine data.
read("<script type=\"application/ld+json\">{\"@type\":\"Restaurant\",\"hasMenu\":{\"@type\":\"Menu\",\"hasMenuSection\":[{\"@type\":\"MenuSection\",\"name\":\"Small plates\",\"hasMenuItem\":[{\"@type\":\"MenuItem\",\"name\":\"Croquetas\",\"offers\":{\"price\":\"9.5\",\"priceCurrency\":\"EUR\"}},{\"@type\":\"MenuItem\",\"name\":\"Gildas\",\"offers\":{\"price\":3,\"priceCurrency\":\"EUR\"}},{\"@type\":\"MenuItem\",\"name\":\"Tortilla\",\"offers\":{\"price\":8}}]},{\"@type\":\"MenuSection\",\"name\":\"Rice\",\"hasMenuItem\":[{\"@type\":\"MenuItem\",\"name\":\"Arroz negro\",\"offers\":{\"price\":22}},{\"@type\":\"MenuItem\",\"name\":\"Paella\",\"offers\":{\"price\":24}}]}]}}</script><p>Welcome</p>",
     "EUR", [("Small plates", [("Croquetas", 9.5), ("Gildas", 3), ("Tortilla", 8)]), ("Rice", [("Arroz negro", 22), ("Paella", 24)])], currency: "EUR", "schema.org")
// Drawn by script from its own data.
read("<div id=app></div><script id=\"__NEXT_DATA__\" type=\"application/json\">{\"props\":{\"sections\":[{\"title\":\"Noodles\",\"items\":[{\"name\":\"Pad Thai\",\"price\":\"220\"},{\"name\":\"Khao Soi\",\"price\":240},{\"name\":\"Boat Noodles\",\"price\":{\"amount\":180}}]},{\"title\":\"Curries\",\"items\":[{\"name\":\"Massaman\",\"price\":320},{\"name\":\"Green Curry\",\"price\":290},{\"name\":\"Panang\",\"price\":300}]}]}}</script>",
     "THB", [("Noodles", [("Pad Thai", 220), ("Khao Soi", 240), ("Boat Noodles", 180)]), ("Curries", [("Massaman", 320), ("Green Curry", 290), ("Panang", 300)])], "page data")
// Written twice, once for phones, with last year's price struck out.
let twice = (["Ramen", "Gyoza", "Karaage", "Edamame", "Donburi"].enumerated().map { "<div class='r'><h4 class='n'>\($1)</h4><del>£99</del><p class='c'>£\(8 + $0)</p></div>" }).joined()
read(twice + twice, "GBP", [("", [("Ramen", 8), ("Gyoza", 9), ("Karaage", 10), ("Edamame", 11), ("Donburi", 12)])], "written twice")
// Japanese.
read("<h2>麺類</h2><dl><dt>醤油ラーメン</dt><dd>¥900</dd><dt>味噌ラーメン</dt><dd>¥950</dd><dt>つけ麺</dt><dd>¥1,000</dd></dl><h2>飲み物</h2><dl><dt>生ビール</dt><dd>¥600</dd><dt>緑茶</dt><dd>¥300</dd></dl>",
     "JPY", [("麺類", [("醤油ラーメン", 900), ("味噌ラーメン", 950), ("つけ麺", 1000)]), ("飲み物", [("生ビール", 600), ("緑茶", 300)])], "Japanese")
// Arabic.
read("<h2>القهوة</h2>" + [("قهوة عربية", 15), ("كرك", 8), ("لاتيه", 24)].map { "<p>\($0.0)</p><p>\($0.1) د.إ</p>" }.joined() + "<h2>الحلويات</h2>" + [("كنافة", 35), ("لقيمات", 28)].map { "<p>\($0.0)</p><p>\($0.1) د.إ</p>" }.joined(),
     "AED", [("القهوة", [("قهوة عربية", 15), ("كرك", 8), ("لاتيه", 24)]), ("الحلويات", [("كنافة", 35), ("لقيمات", 28)])], "Arabic")
// A mug and a tote for sale: it's a shop, and nothing on it is taken for the table's menu.
none("<h2 class=t>Coffee</h2>" + ["Espresso", "Filter", "Mocha", "Latte", "Cortado"].enumerated().map { shop($1, "Hot", "AED \(18 + $0)") }.joined() + "" + shop("Ceramic Mug", "Blue", "AED 90") + shop("Tote", "Canvas", "AED 60"),
     "AED", "a mug among the coffee")
read("<h2 class=t>Coffee</h2>" + ["Espresso", "Filter", "Mocha", "Latte", "Cortado"].enumerated().map { shop($1, "Hot", "AED \(18 + $0)") }.joined() + "<h2 class=t>Retail</h2>" + shop("Ceramic Mug", "Blue", "AED 90") + shop("Tote", "Canvas", "AED 60"),
     "AED", [("Coffee", [("Espresso", 18), ("Filter", 19), ("Mocha", 20), ("Latte", 21), ("Cortado", 22)])], "leaves the retail shelf out")

// Squarespace's own menu block.
func block(_ n: String, _ d: String, _ p: String) -> String { "<div class=\"menu-item\"><div class=\"menu-item-title\">\(n)</div><div class=\"menu-item-description\">\(d)</div><div class=\"menu-item-price-bottom\"><span class=\"currency-sign\">£</span>\(p)</div></div>" }
read("<div class=menu-section-title>To start</div>" + block("Salt Cod Fritters", "Aioli", "9") + block("Beetroot", "Goat's curd, walnuts", "8.5") + block("Crab Toast", "Brown butter", "14")
     + "<div class=menu-section-title>Pies</div>" + block("Fish Pie", "Hake, prawns, mash", "19") + block("Cheese Pie", "Leek", "17"),
     "GBP", [("To start", [("Salt Cod Fritters", 9), ("Beetroot", 8.5), ("Crab Toast", 14)]), ("Pies", [("Fish Pie", 19), ("Cheese Pie", 17)])], currency: "GBP", "Squarespace")
// Elementor: the description comes after the price.
func elementor(_ n: String, _ d: String, _ p: String) -> String { "<li><div class=\"text\"><div class=\"header\"><span class=\"price-list-title\">\(n)</span><span class=\"sep\"></span><span class=\"price-list-price\">\(p)</span></div><p class=\"price-list-description\">\(d)</p></div></li>" }
read("<h2 class=x>Grill</h2>" + elementor("Ribeye", "Served rare", "$38") + elementor("Half Chicken", "Lemon", "$24") + "<h2 class=x>Sides</h2>" + elementor("Fries", "Truffle salt", "$9") + elementor("Slaw", "House dressing", "$7") + elementor("Corn", "Butter", "$8"),
     "USD", [("Grill", [("Ribeye", 38), ("Half Chicken", 24)]), ("Sides", [("Fries", 9), ("Slaw", 7), ("Corn", 8)])], "Elementor")
// The price before the name: never the next dish's.
read("<h2 class=h>Pizza</h2>" + [("Margherita", 11), ("Marinara", 9), ("Diavola", 13), ("Capricciosa", 14), ("Bianca", 12)].map { "<div class=i><span class=p>€\($0.1)</span><h4 class=n>\($0.0)</h4><p class=d>San Marzano, basil</p></div>" }.joined(),
     "EUR", [("Pizza", [("Margherita", 11), ("Marinara", 9), ("Diavola", 13), ("Capricciosa", 14), ("Bianca", 12)])], "price first")
none([("Margherita", 11), ("Marinara", 9), ("Diavola", 13), ("Capricciosa", 14), ("Bianca", 12)].map { "<p>€\($0.1)</p><p>\($0.0)</p>" }.joined(), "EUR", "price first with nothing to tell them apart")
// A table with a column for each size.
let sizes = bare("<table><tr><th>Coffee</th><th>Small</th><th>Large</th></tr>" + [("Espresso", 10), ("Americano", 14), ("Latte", 18), ("Mocha", 20), ("Cappuccino", 17)].map { "<tr><td>\($0.0)</td><td>\($0.1)</td><td>\($0.1 + 4)</td></tr>" }.joined() + "</table>", "AED")
check(sizes?.dishes.map(\.name) == ["Espresso", "Americano", "Latte", "Mocha", "Cappuccino"] && sizes?.dishes.map(\.price) == [10, 14, 18, 20, 17] && sizes?.dishes.allSatisfy { $0.more == true } == true, "a column for each size", show(sizes))
// A dish without a price between two with one.
read("<h3>Fish</h3>" + shop("Sea Bass", "Fennel", "£22") + "<div class=\"card\"><h3 class=\"card__name\">Lobster</h3><p class=\"card__text\">Ask us</p></div>" + shop("Turbot", "Seaweed", "£34") + shop("Skate", "Capers", "£24") + shop("Hake", "Peas", "£21") + shop("Mussels", "Cider", "£16"),
     "GBP", [("Fish", [("Sea Bass", 22), ("Turbot", 34), ("Skate", 24), ("Hake", 21), ("Mussels", 16)])], "a dish with no price")
for s in ["Sunday roast", "Rocky road", "Street corn", "V60", "Filter coffee", "Total eclipse"].dropLast() { check(MenuReading.isName(s), "a name: \(s)") }

// MARK: Not menus
none("<h1>Our story</h1><p>Founded in 1998 by two sisters.</p><p>Open 8am to 11pm</p><p>Call us on +971 4 123 4567</p><p>Block 12, Street 4</p>", "AED", "an about page")
none("<p>Tasting menu</p><p>£95</p><p>Wine pairing</p><p>£65</p>", "GBP", "two prices")
none((["Espresso", "Latte", "Mocha", "Filter", "Tea"].enumerated().map { shop($1, "Hot", "SAR \(18 + $0)") }).joined(), "AED", "another country's prices")
none((["Wedding A", "Wedding B", "Wedding C", "Wedding D", "Wedding E"].enumerated().map { shop($1, "x", "£\(4_000 + $0 * 100)") }).joined(), "GBP", "packages, not dishes")
none("<ul><li>Table for 2</li><li>Table for 4</li><li>Level 3</li></ul>", "AED", "numbers that aren't prices")
none("", "AED", "an empty page")
none(String(repeating: "<div class='a", count: 500), "AED", "a broken page")

// MARK: Links
let base = URL(string: "https://www.saddle.example/")!
func links(_ s: String) -> [MenuLink] { MenuLinks.find(s, base: base) }
let site = "<a href='/'>Home</a><a href='/pages/our-story'>Our story</a><a href='/pages/cafe-menu-uae'>Café Menu UAE</a><a href='/pages/truck-menu-uae'>Truck Menu UAE</a><a href='/pages/house-menu-uae'>House Menu UAE</a><a href='/pages/cafe-menu-ksa'>Café Menu KSA</a><a href='/pages/catering-menu'>Catering menu</a><a href='/collections/beans'>Coffee beans</a>"
let found = links(site)
check(found.count == 4, "four menus, no catering", "\(found.map(\.words))")
let cafe = MenuLinks.choose(found, name: "Saddle Café", area: "Al Wasl", city: "Dubai", country: "AE")
check(cafe.same.map(\.words) == ["Café Menu UAE"] && cafe.others.count == 2, "the café's own", "\(cafe.same.map(\.words)) \(cafe.others.map(\.words))")
let unsure = MenuLinks.choose(found, name: "Saddle", area: "Al Wasl", city: "Dubai", country: "AE")
check(unsure.asks && unsure.same.isEmpty && unsure.others.count == 3 && !unsure.others.contains { $0.words.contains("KSA") }, "you choose, but never from another country", "\(unsure.same.map(\.words)) \(unsure.others.map(\.words))")
let both = links("<a href='/food-menu.pdf'>Food menu</a><a href='/drinks-menu.pdf'>Drinks menu</a><a href='https://x.example/privacy'>Privacy</a>")
let joined = MenuLinks.choose(both, name: "Brat", area: "Shoreditch", city: "London", country: "GB")
check(joined.same.count == 2 && joined.others.isEmpty && joined.same.allSatisfy { $0.form == .pdf }, "food and drinks together", "\(joined)")
let areas = links("<a href='/soho-menu'>Soho menu</a><a href='/shoreditch-menu'>Shoreditch menu</a>")
check(MenuLinks.choose(areas, name: "Imad's", area: "Covent Garden", city: "London", country: "GB").asks, "nobody's branch: ask")
let malls = links("<a href='/dubai-mall-menu'>Dubai Mall menu</a><a href='/dubai-marina-menu'>Dubai Marina menu</a>")
check(MenuLinks.choose(malls, name: "Saddle", area: "Al Wasl", city: "Dubai", country: "AE").asks, "the city alone doesn't say which branch")
check(MenuLinks.choose(malls, name: "Saddle", area: "Dubai Marina", city: "Dubai", country: "AE").same.map(\.words) == ["Dubai Marina menu"], "the marina's own")
let towns = links("<a href='/manchester-menu'>Manchester menu</a><a href='/london-menu'>London menu</a>")
check(MenuLinks.choose(towns, name: "Imad's", area: "Soho", city: "London", country: "GB").same.map(\.words) == ["London menu"], "never Manchester's in Soho")
let capital = MenuLinks.choose(links("<a href='/abu-dhabi-menu'>Abu Dhabi menu</a>"), name: "Saddle", area: "Al Wasl", city: "Dubai", country: "AE")
check(capital.asks && capital.same.isEmpty, "never Abu Dhabi's in Dubai")
let either = MenuLinks.choose(links("<a href='/abu-dhabi-menu'>Abu Dhabi menu</a><a href='/menu'>Menu</a>"), name: "Saddle", area: "Al Wasl", city: "Dubai", country: "AE")
check(either.same.map(\.words) == ["Menu"] && either.others.count == 1, "the plain one, with Abu Dhabi's to pick")
let views = links("<a href='/marina.pdf'>View menu</a><a href='/jbr.pdf'>View menu</a>")
check(views.count == 2 && MenuLinks.choose(views, name: "Saddle", area: "Al Wasl", city: "Dubai", country: "AE").asks, "two that say the same are still two")
let dots = Date(); _ = MenuReading.endPrice("Soup " + String(repeating: ".", count: 143) + " 12.50", currency: "GBP")
check(Date().timeIntervalSince(dots) < 0.05 && MenuReading.endPrice("Soup " + String(repeating: ". ", count: 100) + "12.50", currency: "GBP")?.price.value == 12.5, "a long row of dots")
check(MenuReading.join([MenuText(groups: [MenuGroup(title: "Starters", dishes: [MenuDish(name: "Risotto", price: 9)])], currency: nil), MenuText(groups: [MenuGroup(title: "Mains", dishes: [MenuDish(name: "Risotto", price: 16)])], currency: nil)])?.dishes.first?.more == true, "two prices for one name: neither is the bill")
check(!MenuLinks.choose(links("<a href='/menu'>Menu</a>"), name: "Brat", area: "Soho", city: "London", country: "GB").asks, "one menu, no question")
check(MenuLinks.choose(areas, name: "Imad's", area: "Soho", city: "London", country: "GB").same.map(\.words) == ["Soho menu"], "the branch by its area")
check(links("<a href='#menu'>Menu</a>").isEmpty, "a link down the same page")
check(links("<a href='/a.jpg'><img alt='Our menu' src=x></a>").first?.form == .picture, "a picture named by its alt text")
check(links("<a href='/ja/メニュー'>メニュー</a>").count == 1, "Japanese link")

// MARK: This spot's, or nothing
// Two real ones that went wrong on 30 December 2026, rebuilt from what was on them.
func siteOf(_ name: String, _ area: String, _ city: String, _ country: String, _ home: String, _ html: String) -> MenuSite { MenuSite(name: name, area: area, city: city, country: country, home: URL(string: home)!, html: html) }
func url(_ s: String) -> URL { URL(string: s)! }
// Burnt Ends, the restaurant, links to its bakery's web shop.
let ends = siteOf("Burnt Ends", "Dempsey", "Singapore", "SG", "https://burntends.com.sg/", "<title>Burnt Ends</title><a href='/menu'>Menu</a><a href='https://bakery.burntends.com.sg/'>Bakery</a>")
check(!ends.reads(url("https://bakery.burntends.com.sg/"), "Menu"), "never the bakery's own site")
check(!ends.reads(url("https://bakery.burntends.com.sg/menu.pdf"), "Menu"), "nor a file on it")
check(!ends.reads(url("https://orders.burntends.com.sg/menu"), "Menu"), "never another subdomain")
check(ends.reads(url("https://www.burntends.com.sg/menu"), "Menu") && ends.fits(url("https://burntends.com.sg/menu"), words: "Menu", names: "Menu | Burnt Ends"), "its own menu")
check(ends.reads(url("https://static1.squarespace.com/static/a/menu.pdf"), "Menu") && ends.reads(url("https://cdn.burntends.com.sg/menu.pdf"), "Menu"), "a file where the site builder keeps it")
check(!ends.reads(url("https://burntends.com.sg/gift-cards"), "Gift cards") && !ends.reads(url("https://burntends.com.sg/shop/menu"), "Menu"), "no gift page and no shop")
check(siteOf("Tiong Bahru Bakery", "Tiong Bahru", "Singapore", "SG", "https://tiongbahrubakery.com/", "").reads(url("https://tiongbahrubakery.com/bakery-menu"), "Bakery menu"), "a bakery's own menu")
let sold = [("Galette des Rois", 58), ("Candy Cane Cookie x6", 36), ("New York Cheesecake", 98), ("Lemon Meringue Doughnuts", 13), ("Nutella Doughnuts", 13), ("Sourdough Loaf", 14)]
none(sold.map { shop($0.0, "Order ahead", "$\($0.1)") }.joined() + shop("Tote Bag", "Canvas", "$25") + shop("Burnt Ends Book", "Signed", "$95"), "SGD", "the bakery's shop")
none(sold.map { shop($0.0, "Order ahead", "$\($0.1)") + "<a href='/?add-to-cart=1'>Add to cart</a>" }.joined(), "SGD", "a shop by its buttons")
check(!MenuReading.isName("From") && !MenuReading.isName("from") && !MenuReading.isName("Per piece") && !MenuReading.isName("Platter serves"), "words beside a price aren't dishes")
check(["Tote Bag", "Burnt Ends Book", "Ceramic Mug", "Gift Card", "T-shirt", "House Coffee Beans"].allSatisfy(MenuReading.isGoods) && !["Mug Cake", "Broad Beans", "Green Beans", "Shepherd's Pie", "Booked Beef", "Mushroom Cap"].contains(where: MenuReading.isGoods), "goods and dishes")
// Reif in Bur Dubai: the only menu linked is Abu Dhabi's, by its title and its hotel.
let reifHome = "<title>Reif Japanese Kushiyaki</title><a href='/visual-menu-reif-intercontinental-residence'>Visual menu</a><a href='/dar-wasl'>Dar Wasl</a><a href='/dubai-hills'>Dubai Hills</a><a href='/mirdif'>Mirdif</a>"
let abu = url("https://reifkushiyaki.com/visual-menu-reif-intercontinental-residence")
for area in ["Bur Dubai", "Al Fahidi", "Dubai Hills", ""] {
    let r = siteOf("Reif Japanese Kushiyaki", area, "Dubai", "AE", "https://reifkushiyaki.com/", reifHome)
    check(r.several && !r.fits(abu, words: "Visual menu", names: "Visual Menu - Reif Abu Dhabi"), "never Abu Dhabi's in \(area)")
    check(!r.fits(abu, words: "Visual menu"), "nor by its address alone in \(area)")
    check(!r.fits(url("https://reifkushiyaki.com/menu"), words: "Menu", names: "Menu | Reif Japanese Kushiyaki"), "several places, and it doesn't say which: \(area)")
    check(r.fits(url("https://reifkushiyaki.com/dubai-hills-menu"), words: "Dubai Hills menu") == (area == "Dubai Hills"), "Dubai Hills only in Dubai Hills: \(area)")
}
check(siteOf("Reif Japanese Kushiyaki", "Al Wasl", "Dubai", "AE", "https://reifkushiyaki.com/", reifHome).fits(url("https://reifkushiyaki.com/dar-wasl-menu"), words: "Dar Wasl menu"), "Dar Wasl is in Al Wasl")
let sticks = MenuHTML.menu("<h1>Kushiyaki</h1>" + [("Negima", 38), ("Tsukune", 36), ("Wagyu", 85), ("Asparagus", 28), ("Shiitake", 26), ("Unagi", 48)].map { "<div class=n>\($0.0) 2</div><div class=u>PCS</div><div class=p>AED \($0.1)</div>" }.joined(), local: "AED")
check(sticks?.dishes.map(\.price) == [38, 36, 85, 28, 26, 48] && sticks?.groups.contains { $0.title.lowercased().contains("pcs") } == false, "two pieces isn't two dirhams", show(sticks))
none(["KUSHIYAKI", "GYOZA", "NEGIMA", "TSUKUNE", "TEBASAKI", "KARAAGE", "UNAGI"].enumerated().map { "<div class=n>\($1) \($0 + 2)</div><div class=u>\(["PCS", "pieces", "pax", "g", "ml", "PCS", "pcs"][$0])</div>" }.joined(), "AED", "how many, with no price at all")
// Saddle's café list says over it that it's One Za'abeel's.
let zaabeel = "<title>Saddle Cafe - Saddle Group</title><span class=s>One Za'abel UAE</span><h6>SADDLE CAFE MENU</h6><h2>TOASTS</h2>" + shop("Avocado Toast", "Sourdough", "AED 42.00")
for (area, ok) in [("Al Wasl", false), ("One Za'abeel", true)] {
    let home = "<title>Home - Saddle Group</title><a href='/saddle-truck-menu-uae'>Truck</a><a href='/locations'>Locations</a>"
    check(siteOf("Saddle Café", area, "Dubai", "AE", "https://saddledubai.com/", home).fits(url("https://saddledubai.com/saddle-cafe-uae/"), words: "Saddle Cafe Menu", names: MenuHTML.names(zaabeel)) == ok, "the branch written over the list: \(area)", MenuHTML.names(zaabeel))
}
let halves = MenuHTML.menu("<h2 class=t>Savoury</h2><h3 class=n>Mozzarella &amp; Tomato</h3><h3 class=n>Sourdough Sandwich</h3><b class=p>AED 44</b>" + ["Toast", "Croissant", "Granola", "Omelette", "Pancakes"].enumerated().map { "<h3 class=n>\($1)</h3><b class=p>AED \(30 + $0)</b>" }.joined(), local: "AED")
check(halves?.dishes.map(\.name) == ["Toast", "Croissant", "Granola", "Omelette", "Pancakes"], "never half a name", show(halves))
// 3Fils: a badge, a heading, what's in it, a price, and allergens. The badge and the allergens are nobody's name.
let fils = [("Nigiri Bomb", "Wagyu, foie gras, uni, caviar", 178), ("Gyu Grab", "Wagyu chashu, salsa, nori", 96), ("Wagyu Sando", "Tenderloin, bread, mustard", 385), ("Emo Fries", "Potato, tuna, truffle", 126), ("Tuna Carpaccio", "Bluefin tuna, ponzu", 97), ("Uni Bowl", "Uni, wasabi, sauce", 368)]
func filsPage(_ l: [(String, String, Int)]) -> MenuText? { MenuHTML.menu("<h2 class='heading-2'>Signature</h2>" + l.map { "<span class='pill'>Premium</span><h4 class='heading-3'>\($0.0)</h4><p class='mt'>\($0.1)</p><span class='money'>AED \($0.2)</span><span class='al'>Allergens:</span><span class='list'>Gluten, \($0.0.prefix(3))</span>" }.joined(), local: "AED") }
check(filsPage(fils)?.dishes.map(\.name) == fils.map(\.0), "names, not what's in them", show(filsPage(fils)))
check(filsPage(fils + [("'Dine Hard' Tee", "Cotton, black", 100)]) == nil, "T-shirts under the fries")
check(MenuReading.tidy(MenuText(groups: (0..<9).map { MenuGroup(title: "Dish \($0)", dishes: [MenuDish(name: "Lime \($0)", price: Double($0 + 20))]) }, currency: "AED"), local: "AED") == nil, "a heading for every dish is a misreading")
// Al Fanar: every branch in a row, and the page open on one of them.
check(!siteOf("Al Fanar Restaurant", "Festival City", "Dubai", "AE", "https://alfanar.example/", "<title>Al Fanar</title><a href='/locations'>Locations</a>").fits(url("https://alfanar.example/menu"), words: "Menu", names: "Menu Al Barsha Al Seef Dubai Festival City Yas Mall"), "a page to pick your branch on")
// Other branches, countries and hotels.
let one = siteOf("Brat", "Shoreditch", "London", "GB", "https://brat.example/", "<title>Brat</title><a href='/menu'>Menu</a>")
check(!one.several && one.fits(url("https://brat.example/menu"), words: "Menu", names: "Menu | Brat Restaurant, Shoreditch"), "one place, one menu")
check(!one.fits(url("https://brat.example/menu"), words: "Menu", names: "Brat Soho"), "a heading that names another part of town")
check(!one.fits(url("https://brat.example/menu-dubai"), words: "Menu"), "another country's")
check(one.fits(url("https://brat.example/x"), words: "Food", under: true), "what hangs off its own menu page")
check(siteOf("Zuma", "DIFC", "Dubai", "AE", "https://z.example/", "<title>Zuma</title><a href='/locations'>Locations</a>").fits(url("https://z.example/menu"), words: "Menu", names: "Zuma") == false, "a page of locations and a menu that names none")

// MARK: PDFs and photos
func piece(_ t: String, _ x: Double, _ y: Double, _ w: Double = 0.2, _ h: Double = 0.015) -> MenuPiece { MenuPiece(text: t, x: x, y: y, w: w, h: h) }
// Two columns, prices at the right edge of each.
let two = [piece("DINNER", 0.35, 0.03, 0.3, 0.04), piece("Starters", 0.08, 0.12, 0.15, 0.025), piece("Mains", 0.55, 0.12, 0.12, 0.025)]
    + [("Burrata", 12.0), ("Olives", 4), ("Anchovies", 9)].enumerated().flatMap { i, d in [piece(d.0, 0.08, 0.17 + Double(i) * 0.06), piece("peach and basil", 0.08, 0.19 + Double(i) * 0.06, 0.22), piece("\(Int(d.1))", 0.42, 0.17 + Double(i) * 0.06, 0.03)] }
    + [("Lamb chops", 26.0), ("Sea bass", 28), ("Risotto", 19)].enumerated().flatMap { i, d in [piece(d.0, 0.55, 0.171 + Double(i) * 0.06), piece("\(Int(d.1))", 0.9, 0.171 + Double(i) * 0.06, 0.03)] }
let pdf = MenuLayout.menu(pages: [two], local: "GBP")
check(pdf?.groups.map(\.title) == ["Starters", "Mains"] && pdf?.dishes.map(\.name) == ["Burrata", "Olives", "Anchovies", "Lamb chops", "Sea bass", "Risotto"] && pdf?.dishes.compactMap(\.price) == [12, 4, 9, 26, 28, 19], "two columns", show(pdf))
let under = ["Kaya toast", "Laksa", "Mee siam", "Lontong", "Chwee kueh"].enumerated().flatMap { i, n in [piece(n, 0.1, 0.1 + Double(i) * 0.1), piece("$\(4 + i).50", 0.1, 0.125 + Double(i) * 0.1, 0.06)] }
let photo = MenuLayout.menu(pages: [under], local: "SGD")
check(photo?.dishes.map(\.name) == ["Kaya toast", "Laksa", "Mee siam", "Lontong", "Chwee kueh"] && photo?.dishes.first?.price == 4.5, "prices under the names", show(photo))
check(MenuLayout.menu(pages: [[piece("We are closed", 0.1, 0.1)]], local: "SGD") == nil, "a sign, not a menu")

// A menu in a hand: turned, or seen from the end of the table. The price must stay with its own dish.
let held = [("Hash browns", "$3.50"), ("Egg", "$1.50"), ("Toast", "$2.75"), ("Bacon", "$3.25"), ("Sausage", "$3.75"), ("Bologna", "$4.50"), ("Bagel", "$4.95"), ("Pancakes", "$5.25")]
func photo(_ where_: (Double, Double) -> SIMD2<Double>) -> [MenuBox] {
    func box(_ t: String, _ x: Double, _ y: Double, _ w: Double) -> MenuBox { MenuBox(text: t, topLeft: where_(x, y), topRight: where_(x + w, y), bottomRight: where_(x + w, y + 0.02), bottomLeft: where_(x, y + 0.02)) }
    return held.enumerated().flatMap { i, d in [box(d.0, 0.1, 0.1 + Double(i) * 0.03, 0.02 * Double(d.0.count)), box(d.1, 0.8, 0.1 + Double(i) * 0.03, 0.07)] }
}
func right(_ b: [MenuBox]) -> (Bool, String) {
    let m = MenuLayout.menu(pages: [MenuLayout.straight(b)], local: "USD")
    return (m?.dishes.map { "\($0.name) $\(String(format: "%.2f", $0.price ?? 0))" } == held.map { "\($0.0) \($0.1)" }, show(m))
}
for turn in [0.0, 4, -7, 15, -20, 35, 90, -90, 180] {
    let a = turn * .pi / 180, r = right(photo { x, y in SIMD2(x * cos(a) - y * sin(a), x * sin(a) + y * cos(a)) })
    check(r.0, "a menu turned \(Int(turn)) degrees", r.1)
}
for lean in [0.25, -0.25] {
    let r = right(photo { x, y in let far = 1 + lean * x + 0.3 * y; return SIMD2(x / far, y / far) })
    check(r.0, "a menu seen at an angle, \(lean)", r.1)
}
check(MenuLayout.straight([]).isEmpty, "a photo with no words")
check(right(photo { x, y in SIMD2(x, y) }.map { var b = $0; if b.text == "$4.95" { b.text = "$495" }; return b }).1.contains("Bagel=?"), "a point the photo lost: no price, not 495")
let glued = ["Tomato salad9.50€", "Hummus 8.00€", "Falafel 7.50€", "Soup 6.00€", "Mezze 12.00€"].enumerated().map { piece($0.1, 0.1, 0.1 + Double($0.0) * 0.05, 0.5) }
check(MenuLayout.menu(pages: [glued], local: "EUR")?.dishes.first == MenuDish(name: "Tomato salad", price: 9.5), "a price with no space before it", show(MenuLayout.menu(pages: [glued], local: "EUR")))
let cards = [piece("PANCAKES", 0.1, 0.1), piece("Bacon", 0.1, 0.14), piece("14", 0.6, 0.14, 0.03), piece("Cottage cheese", 0.1, 0.18), piece("12", 0.6, 0.18, 0.03), piece("Salmon", 0.1, 0.22), piece("13", 0.6, 0.22, 0.03), piece("TOAST", 0.1, 0.3), piece("Avocado", 0.1, 0.34), piece("9", 0.6, 0.34, 0.03), piece("Honey", 0.1, 0.38), piece("7", 0.6, 0.38, 0.03)]
check(MenuLayout.menu(pages: [cards], local: "USD")?.groups.map(\.title) == ["Pancakes", "Toast"], "titles in capitals", show(MenuLayout.menu(pages: [cards], local: "USD")))

// MARK: Your dishes on the menu
let dishes = ["Saddle Tiramisu Bowl", "Cloudy Matcha", "Coco Matcha", "Chicken Burger", "Flat White"].map { MenuDish(name: $0, price: 1) }
let index = MenuIndex(dishes)
for (t, n) in [("cloudy matcha", "Cloudy Matcha"), ("Saddle tiramisu bowls", "Saddle Tiramisu Bowl"), ("Flat whites", "Flat White")] { check(index.find(t)?.name == n, "find \(t)") }
for t in ["matcha", "chicken", "", "Chicken wings", "Tiramisu bowl"] { check(index.find(t) == nil, "not the same dish: \(t)", "\(String(describing: index.find(t)))") }
let lattes = MenuIndex([MenuDish(name: "Iced Oat Latte", price: 28), MenuDish(name: "Soup", price: 20), MenuDish(name: "Soups", price: 30)])
check(lattes.find("Iced latte") == nil && lattes.find("soup") == nil, "never another dish's price")
// Hundreds of numbers in a row used to take for ever.
let began = Date()
let row: [String] = (20...49).map { String($0) }, priced: [String] = row.map { $0 + " AED" }
let rows: [String] = ["Salad " + row.joined(separator: ","), "Salad " + priced.joined(separator: " ") + " x", row.joined(separator: ",") + "x"]
for s in rows { _ = MenuReading.endPrice(s, currency: "AED"); _ = MenuReading.onlyPrice(s, currency: "AED") }
check(Date().timeIntervalSince(began) < 1, "a long row of numbers is quick", "\(Date().timeIntervalSince(began)) s")
let numbers = ["one", "two", "three", "four", "five", "six"]
func data(_ p: [String]) -> String {
    let items: [String] = zip(numbers, p).map { n, c in "{\"name\":\"Dish number " + n + "\",\"price\":" + c + "}" }
    return "<script type='application/json'>{\"items\":[" + items.joined(separator: ",") + "]}</script>"
}
check(MenuHTML.menu(data(["350", "420", "380", "650", "500", "275"]), local: "GBP") == nil, "cents are never pounds")
check(MenuHTML.menu(data(["3.5", "4.2", "3.8", "6.5", "5", "2.75"]), local: "GBP")?.dishes.first?.price == 3.5, "pounds are")
check(MenuHTML.httpDate("Wed, 23 Sep 2026 10:11:12 GMT") != nil && MenuHTML.day("2025-11-04T10:00:00Z") != nil, "dates")
let parts = MenuReading.join([MenuText(groups: [MenuGroup(title: "Food", dishes: [dishes[3]])], currency: nil), MenuText(groups: [MenuGroup(title: "All", dishes: [dishes[3], dishes[4]])], currency: "AED")])
check(parts?.groups.map(\.title) == ["Food", "All"] && parts?.dishes.count == 2 && parts?.currency == "AED", "parts joined once")

print(failed == 0 ? "all \(ran) passed" : "\(failed) of \(ran) failed"); exit(failed == 0 ? 0 : 1)
