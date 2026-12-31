import CoreLocation
import XCTest

/// Which neighbourhood a spot is said to be in. nil leaves it to Apple Maps.
final class AreaTests: XCTestCase {
    private func area(_ lat: Double, _ lng: Double) -> String? {
        Precinct.name(at: CLLocationCoordinate2D(latitude: lat, longitude: lng), street: nil)
    }

    func testTheNamePeopleUse() {
        // The first is the one that started it (30 Dec 2026): on the Jumeirah side of Al Wasl Road, "Bur Dubai" in Chili.
        XCTAssertEqual(area(25.203042, 55.250688), "Al Wasl", "Lune Lounge")
        XCTAssertEqual(area(25.2028826, 55.2505697), "Al Wasl", "Lune Lounge, where Apple has it")
        XCTAssertEqual(area(25.20146, 55.25016), "Al Wasl", "Boxpark")
        XCTAssertEqual(area(25.19950, 55.25299), "Al Wasl", "Dar Wasl Mall")
        XCTAssertEqual(area(25.2070, 55.2625), "City Walk", "City Walk")
        XCTAssertEqual(area(25.2339, 55.2654), "Jumeirah", "Jumeirah Mosque")
        XCTAssertEqual(area(25.2166, 55.2527), "Jumeirah", "Mercato")
        XCTAssertEqual(area(25.1640, 55.2050), "Umm Suqeim", "Kite Beach")
        XCTAssertEqual(area(25.1425, 55.2254), "Al Quoz", "Alserkal Avenue")
        XCTAssertEqual(area(25.1972, 55.2794), "Downtown Dubai", "Dubai Mall")
        XCTAssertEqual(area(25.1870, 55.2640), "Business Bay", "Bay Avenue")
        XCTAssertEqual(area(25.2115, 55.2785), "DIFC", "Gate Village")
        XCTAssertEqual(area(25.2635, 55.2972), "Bur Dubai", "Al Fahidi Fort")
        XCTAssertEqual(area(25.2475, 55.3055), "Al Karama", "Karama Market")
        XCTAssertEqual(area(25.2700, 55.2975), "Deira", "Gold Souk")
        XCTAssertEqual(area(25.2215, 55.2745), "Al Satwa", "Satwa roundabout")
        XCTAssertEqual(area(25.0764, 55.1398), "Dubai Marina", "Dubai Marina Mall")
        XCTAssertEqual(area(25.0777, 55.1345), "JBR", "The Walk")
        XCTAssertEqual(area(25.0700, 55.1430), "JLT", "JLT park")
        XCTAssertEqual(area(25.1304, 55.1171), "Palm Jumeirah", "Atlantis")
        XCTAssertEqual(area(25.1181, 55.2006), "Al Barsha", "Mall of the Emirates")
        XCTAssertEqual(area(25.1024, 55.2487), "Dubai Hills", "Dubai Hills Mall")
        XCTAssertEqual(area(25.2163, 55.4077), "Mirdif", "Mirdif City Centre")
        XCTAssertNil(area(25.2500, 55.1000), "Out at sea")
        XCTAssertEqual(area(1.3045, 103.8122), "Dempsey", "Dempsey Hill")
        XCTAssertEqual(area(1.3008, 103.8590), "Kampong Glam", "Haji Lane")
        XCTAssertNil(area(1.3040, 103.8318), "Orchard")
        XCTAssertNil(area(28.6003, 77.2270), "Khan Market, Delhi")
        XCTAssertNil(area(19.0600, 72.8300), "Bandra, Mumbai")
        XCTAssertNil(area(24.4539, 54.3773), "Abu Dhabi")
    }

    func testHalfADubaiIsNoName() {
        func wide(_ a: String, _ lat: Double, _ lng: Double) -> Bool { Precinct.tooWide(a, at: CLLocationCoordinate2D(latitude: lat, longitude: lng)) }
        XCTAssertTrue(wide("Bur Dubai", 25.203042, 55.250688))
        XCTAssertFalse(wide("Bur Dubai", 25.2635, 55.2972))
        XCTAssertFalse(wide("Deira", 25.2700, 55.2975))
        XCTAssertFalse(wide("Al Barsha", 25.1080, 55.2010))
        XCTAssertTrue(wide("Long Island", 40.6818, -74.0004))
        XCTAssertFalse(wide("Bandra West", 19.06, 72.83))
    }

    func testIndiasTrailsAreOneName() {
        // As Apple Maps gave them on 30 Dec 2026.
        XCTAssertEqual(Precinct.plain("Trade World, Kamla Mills Compound, Lower Parel", country: "IN"), "Lower Parel")
        XCTAssertEqual(Precinct.plain("Pali Hill, Bandra West", country: "IN"), "Bandra West")
        XCTAssertEqual(Precinct.plain("Janki Kutir, Juhu Tara, Juhu", country: "IN"), "Juhu")
        XCTAssertEqual(Precinct.plain("Seth Sarai, Mehrauli", country: "IN"), "Mehrauli")
        XCTAssertEqual(Precinct.plain("DLF Cyber City, Sector 24", country: "IN"), "DLF Cyber City")
        XCTAssertEqual(Precinct.plain("Sector 29", country: "IN"), "Sector 29")
        XCTAssertEqual(Precinct.plain("Soho, London", country: "GB"), "Soho, London")
        XCTAssertEqual(Precinct.plain("Nicholls Ward", country: "AU"), "", "Melbourne's council wards")
        XCTAssertEqual(Precinct.plain("Surry Hills", country: "AU"), "Surry Hills")
        XCTAssertTrue(Precinct.isSuburb("Fitzroy", country: "AU"))
        XCTAssertFalse(Precinct.isSuburb("Melbourne", country: "AU"))
        XCTAssertFalse(Precinct.isSuburb("Shoreditch", country: "GB"))
    }

    func testNewYork() {
        // Where Apple Maps has them.
        XCTAssertEqual(area(40.7223509, -73.9873196), "Lower East Side", "Katz's")
        XCTAssertEqual(area(40.742206, -74.0059762), "Chelsea", "Los Tacos No. 1, Chelsea Market")
        XCTAssertEqual(area(40.7098083, -73.9625144), "Williamsburg", "Peter Luger")
        XCTAssertEqual(area(40.6818474, -74.0003963), "Carroll Gardens", "Lucali")
        XCTAssertEqual(area(40.7332, -74.0036), "West Village", "Via Carota")
        XCTAssertEqual(area(40.7305, -74.0021), "West Village", "Joe's Pizza")
        XCTAssertEqual(area(40.7262, -74.0025), "SoHo", "Raoul's")
        XCTAssertEqual(area(40.8128, -73.9446), "Harlem", "Sylvia's")
        XCTAssertEqual(area(40.7143, -73.9982), "Chinatown", "Nom Wah")
        XCTAssertEqual(area(40.7033, -73.9893), "DUMBO", "Time Out Market")
        XCTAssertEqual(area(40.7560, -73.9720), "Midtown East", "Midtown East")
        XCTAssertNil(area(40.6415, -73.9594), "Flatbush stays Brooklyn")
        XCTAssertNil(area(40.7440, -74.0324), "Hoboken")
    }

    func testLondon() {
        // The first five where Apple Maps has them; it said Hackney, Whitechapel, Southwark, Camden and Lambeth.
        XCTAssertEqual(area(51.5245995, -0.0770893), "Shoreditch", "Dishoom")
        XCTAssertEqual(area(51.5242358, -0.0767741), "Shoreditch", "Brat")
        XCTAssertEqual(area(51.5051694, -0.0899042), "Borough", "Padella")
        XCTAssertEqual(area(51.5143754, -0.1268385), "Covent Garden", "Monmouth Coffee")
        XCTAssertEqual(area(51.4628416, -0.1137191), "Brixton", "Franco Manca")
        XCTAssertEqual(area(51.5140, -0.1328), "Soho", "Dean Street")
        XCTAssertEqual(area(51.5187, -0.1550), "Marylebone", "Chiltern Street")
        XCTAssertNil(area(51.4400, 0.0200), "Outside them")
    }
}
