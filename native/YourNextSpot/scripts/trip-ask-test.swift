// "New Delhi and Mumbai, 10 to 15 January": what a trip's sentence is understood as. From native/YourNextSpot:
//   mkdir -p /tmp/ta && cp scripts/trip-ask-test.swift /tmp/ta/main.swift && swiftc -swift-version 5 -o /tmp/ta/t Sources/TripCities.swift Sources/TripAsk.swift Sources/TripCalendar.swift Sources/TripDays.swift /tmp/ta/main.swift && /tmp/ta/t
import Foundation

func locCity(_ s: String) -> String { s }
TripAsk.monthFirst = false
/// A Wednesday.
let today = TripDay(2026, 12, 30)
var failed = 0
func check(_ said: String, _ want: String) {
    let a = TripAsk.read(said, today: today)
    let got = "\(a.country ?? "-") \(a.cities.isEmpty ? (a.city?.name ?? "-") : a.cities.map(\.name).joined(separator: "+")) \(a.first.map(String.init(describing:)) ?? "-")..\(a.last.map(String.init(describing:)) ?? "-")\(a.length.map { " len\($0)" } ?? "")\(a.around.map { " ~\($0)" } ?? "")\(a.nights.isEmpty ? "" : " n" + a.nights.map(String.init).joined(separator: "+"))"
    if got != want { failed += 1; print("FAILED", said, "=>", got, "wanted", want) }
}
check("New Delhi and Mumbai, 10 to 15 January", "IN Delhi+Mumbai 2027-01-10..2027-01-15")
check("Milan, Florence and Rome, 10 to 16 March", "IT Milan+Florence+Rome 2027-03-10..2027-03-16")
check("from Dubai to Milan, 10 to 13 March", "IT Milan 2027-03-10..2027-03-13")
check("Rome instead of Milan", "IT Rome -..-")
check("Gurgaon this weekend", "IN Gurgaon 2027-01-02..2027-01-03")
check("Brooklyn this weekend", "US New York 2027-01-02..2027-01-03")
check("Pondicherry for 3 nights", "IN Pondicherry -..- len4")
check("Rajasthan food trip for a week", "IN - -..- len7")
check("Mumbai Friday to Sunday", "IN Mumbai 2027-01-01..2027-01-03")
check("Mumbai Fri-Sun", "IN Mumbai 2027-01-01..2027-01-03")
check("Goa from the 5th to the 9th", "IN Goa 2027-01-05..2027-01-09")
check("Goa 5th-9th", "IN Goa 2027-01-05..2027-01-09")
check("Bangalore 12/1 to 15/1", "IN Bengaluru 2027-01-12..2027-01-15")
check("Bangalore 12/01/2027 - 15/01/2027", "IN Bengaluru 2027-01-12..2027-01-15")
check("Rome 2027-01-12 to 2027-01-15", "IT Rome 2027-01-12..2027-01-15")
check("I am in Mumbai until Sunday", "IN Mumbai 2026-12-30..2027-01-03")
check("I'm in Rome until 5 January", "IT Rome 2026-12-30..2027-01-05")
check("Rome from 3 January until 5 January", "IT Rome 2027-01-03..2027-01-05")
check("Goa and Mumbai next week", "IN Goa+Mumbai 2027-01-04..2027-01-10")
check("A nice Paris trip in February", "FR Paris -..- ~2027-02-01")
check("Nice restaurants in Paris on Friday", "FR Paris 2027-01-01..-")
check("I'm going to Italy next week. Make me a food trip.", "IT - 2027-01-04..2027-01-10")
check("Milan 3 to 10 January", "IT Milan 2027-01-03..2027-01-10")
check("Jan 3-10 in Tokyo", "JP Tokyo 2027-01-03..2027-01-10")
check("Madrid del 3 al 10 de enero", "ES Madrid 2027-01-03..2027-01-10")
check("Madrid del 5 al 9", "ES Madrid 2027-01-05..2027-01-09")
check("Lisboa de sexta a domingo", "PT Lisbon 2027-01-01..2027-01-03")
check("Rzym od piatku do niedzieli", "IT Rome 2027-01-01..2027-01-03")
check("Tokyo tomorrow for 4 days", "JP Tokyo 2026-12-31..2027-01-03 len4")
check("Dinner for 2 to 4 people in Rome tomorrow", "IT Rome 2026-12-31..-")
check("Table for 4 in Rome at 8 pm on the 5th", "IT Rome 2027-01-05..-")
check("Tokyo on the 31st", "JP Tokyo 2026-12-31..-")
check("Rome open 24/7", "IT Rome -..-")
check("Make it five days, or start a day later.", "- - -..- len5")
check("Rome in February", "IT Rome -..- ~2027-02-01")
check("two weeks in Japan from 1 April", "JP - 2027-04-01..2027-04-14 len14")
check("Mumbai on Sunday", "IN Mumbai 2027-01-03..-")
check("NYC next weekend", "US New York 2027-01-09..2027-01-10")
check("We ate 3 tacos in Mexico City", "MX Mexico City -..-")
check("Milan and Rome, Friday for 4 nights", "IT Milan+Rome 2027-01-01..2027-01-05 len5")
check("Milan between 5 and 7", "IT Milan -..-")
check("Milan between the 5th and the 7th", "IT Milan 2027-01-05..2027-01-07")
check("Rome from 5 to 7 pm", "IT Rome -..-")
check("Tokyo 8 to 10 pm", "JP Tokyo -..-")
check("Rome 28 December to 4 January", "IT Rome 2026-12-28..2027-01-04")
// Boss's sentence on 31 December, and the ways it can be typed. "2nd" and a bare "14" are days of the same stay.
for s in ["I'm going to Delhi from 2nd to 14 and then going to Bombay till the 18th", "going to Dheli from 2nd to 14, then Bombay till the 18th", "Im going to dehli from 2nd to 14 and then going to bomaby till the 18th", "Going to Deli from the 2nd to the 14th and then Mumbia until 18",
          "delhi 2-14 jan then bombay till 18", "Delhi 2nd-14th, Mumbai 14th-18th", "from the 2nd to the 14th in Delhi, till the 18th in Mumbai", "2 to 14 January in Delhi then 14 to 18 January in Mumbai", "Delhi 2nd to 14, Bombay 4 nights"] {
    check(s, "IN Delhi+Mumbai 2027-01-02..2027-01-18 n12+4")
}
check("3 nights in Rome then 2 nights in Florence from the 5th of March", "IT Rome+Florence 2027-03-05..2027-03-10 n3+2")
check("Rome for 3 nights and Milan for 2 nights", "IT Rome+Milan -..- len6 n3+2")
check("Barcelona del 5 al 9 y luego Madrid hasta el 12", "ES Barcelona+Madrid 2027-01-05..2027-01-12 n4+3")
check("Delhi till Friday then Mumbai till Sunday", "IN Delhi+Mumbai 2026-12-30..2027-01-03 n2+2")
check("Rome 28 January to 2, then Milan till 5", "IT Rome+Milan 2027-01-28..2027-02-05 n5+3")
check("Barselona this weekend", "ES Barcelona 2027-01-02..2027-01-03")
check("Food trip to Itlay next week", "IT - 2027-01-04..2027-01-10")
check("a trip to Lisbn, 3 to 6 March", "PT Lisbon 2027-03-03..2027-03-06")
check("I want to make a plan with Marian", "- - -..-")
TripAsk.monthFirst = true
check("Chicago 1/12 to 1/15", "US Chicago 2027-01-12..2027-01-15")
check("Chicago 13/1", "US Chicago 2027-01-13..-")
print(failed == 0 ? "All read right" : "\(failed) read wrong")
exit(failed == 0 ? 0 : 1)
