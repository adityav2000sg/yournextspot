import Foundation

// MARK: - Cities and airports a calendar might mention, matched on the phone. Nothing here asks a server or Apple.

struct TripCity: Hashable, Codable {
    var name: String
    /// ISO code ("IT").
    var country: String
    /// Known once the server or Apple Maps has placed the city by its name.
    var lat: Double? = nil, lng: Double? = nil
    static func == (a: TripCity, b: TripCity) -> Bool { a.key == b.key }
    func hash(into h: inout Hasher) { h.combine(key) }
    var key: String { TripCities.fold(name) + "|" + country }
    /// As this phone's language says it. The plan, the server and Apple Maps keep the English name.
    var shown: String { locCity(name) }
    var zone: TimeZone? { TripCities.zone(of: self) }
}

enum TripCities {
    /// Lower case, no accents, single spaces: "Málaga," and "malaga" are the same.
    static func fold(_ s: String) -> String {
        let f = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).replacingOccurrences(of: "ł", with: "l")
        return f.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ")
    }

    /// Country: its time zone (where it has one that matters here), then CODE City, with @zone where the country has several.
    private static let table = """
    IT Europe/Rome|MXP Milan|LIN Milan|BGY Milan|FCO Rome|CIA Rome|VCE Venice|TSF Venice|FLR Florence|PSA Pisa|NAP Naples|BLQ Bologna|TRN Turin|BRI Bari|BDS Brindisi|CTA Catania|PMO Palermo|OLB Olbia|CAG Cagliari|VRN Verona|GOA Genoa
    ES Europe/Madrid|MAD Madrid|BCN Barcelona|AGP Malaga|SVQ Seville|VLC Valencia|BIO Bilbao|PMI Palma|IBZ Ibiza|MAH Menorca|ALC Alicante|GRX Granada|EAS San Sebastian|SCQ Santiago de Compostela|TFS Tenerife@Atlantic/Canary|TFN Tenerife@Atlantic/Canary|LPA Las Palmas@Atlantic/Canary|ACE Lanzarote@Atlantic/Canary
    PT Europe/Lisbon|LIS Lisbon|OPO Porto|FAO Faro|FNC Funchal@Atlantic/Madeira|PDL Ponta Delgada@Atlantic/Azores
    FR Europe/Paris|CDG Paris|ORY Paris|NCE Nice|LYS Lyon|MRS Marseille|BOD Bordeaux|TLS Toulouse|NTE Nantes|SXB Strasbourg|BIQ Biarritz|LIL Lille
    GB Europe/London|LHR London|LGW London|LCY London|STN London|LTN London|MAN Manchester|EDI Edinburgh|GLA Glasgow|BHX Birmingham|BRS Bristol|LPL Liverpool|BFS Belfast|NCL Newcastle
    IE Europe/Dublin|DUB Dublin|ORK Cork|SNN Shannon
    DE Europe/Berlin|BER Berlin|MUC Munich|FRA Frankfurt|HAM Hamburg|DUS Dusseldorf|CGN Cologne|STR Stuttgart
    AT Europe/Vienna|VIE Vienna|SZG Salzburg|INN Innsbruck
    CH Europe/Zurich|ZRH Zurich|GVA Geneva|BSL Basel
    NL Europe/Amsterdam|AMS Amsterdam|RTM Rotterdam|EIN Eindhoven
    BE Europe/Brussels|BRU Brussels|CRL Brussels
    DK Europe/Copenhagen|CPH Copenhagen|AAR Aarhus
    SE Europe/Stockholm|ARN Stockholm|GOT Gothenburg
    NO Europe/Oslo|OSL Oslo|BGO Bergen
    FI Europe/Helsinki|HEL Helsinki|RVN Rovaniemi
    IS Atlantic/Reykjavik|KEF Reykjavik
    PL Europe/Warsaw|WAW Warsaw|WMI Warsaw|KRK Krakow|GDN Gdansk|WRO Wroclaw|POZ Poznan
    CZ Europe/Prague|PRG Prague
    HU Europe/Budapest|BUD Budapest
    RO Europe/Bucharest|OTP Bucharest
    BG Europe/Sofia|SOF Sofia
    HR Europe/Zagreb|ZAG Zagreb|SPU Split|DBV Dubrovnik
    SI Europe/Ljubljana|LJU Ljubljana
    RS Europe/Belgrade|BEG Belgrade
    ME Europe/Podgorica|TIV Tivat
    AL Europe/Tirane|TIA Tirana
    MT Europe/Malta|MLA Malta
    CY Asia/Nicosia|LCA Larnaca|PFO Paphos
    GR Europe/Athens|ATH Athens|SKG Thessaloniki|HER Heraklion|CHQ Chania|JTR Santorini|JMK Mykonos|RHO Rhodes|CFU Corfu
    TR Europe/Istanbul|IST Istanbul|SAW Istanbul|AYT Antalya|ADB Izmir|BJV Bodrum|ESB Ankara
    GE Asia/Tbilisi|TBS Tbilisi
    AM Asia/Yerevan|EVN Yerevan
    AZ Asia/Baku|GYD Baku
    AE Asia/Dubai|DXB Dubai|DWC Dubai|AUH Abu Dhabi|SHJ Sharjah|RKT Ras Al Khaimah
    QA Asia/Qatar|DOH Doha
    SA Asia/Riyadh|RUH Riyadh|JED Jeddah|DMM Dammam
    BH Asia/Bahrain|BAH Manama
    KW Asia/Kuwait|KWI Kuwait City
    OM Asia/Muscat|MCT Muscat
    JO Asia/Amman|AMM Amman
    LB Asia/Beirut|BEY Beirut
    IL Asia/Jerusalem|TLV Tel Aviv
    EG Africa/Cairo|CAI Cairo|HRG Hurghada|SSH Sharm El Sheikh
    MA Africa/Casablanca|CMN Casablanca|RAK Marrakesh|FEZ Fes|TNG Tangier
    TN Africa/Tunis|TUN Tunis
    ZA Africa/Johannesburg|JNB Johannesburg|CPT Cape Town|DUR Durban
    KE Africa/Nairobi|NBO Nairobi|MBA Mombasa
    TZ Africa/Dar_es_Salaam|ZNZ Zanzibar|DAR Dar es Salaam
    NG Africa/Lagos|LOS Lagos
    GH Africa/Accra|ACC Accra
    ET Africa/Addis_Ababa|ADD Addis Ababa
    MU Indian/Mauritius|MRU Mauritius
    IN Asia/Kolkata|BOM Mumbai|DEL Delhi|BLR Bengaluru|MAA Chennai|HYD Hyderabad|CCU Kolkata|GOI Goa|GOX Goa|COK Kochi|PNQ Pune|AMD Ahmedabad|JAI Jaipur
    LK Asia/Colombo|CMB Colombo
    MV Indian/Maldives|MLE Male
    NP Asia/Kathmandu|KTM Kathmandu
    BD Asia/Dhaka|DAC Dhaka
    PK Asia/Karachi|KHI Karachi|LHE Lahore|ISB Islamabad
    SG Asia/Singapore|SIN Singapore
    MY Asia/Kuala_Lumpur|KUL Kuala Lumpur|PEN Penang|LGK Langkawi|BKI Kota Kinabalu
    TH Asia/Bangkok|BKK Bangkok|DMK Bangkok|HKT Phuket|CNX Chiang Mai|USM Koh Samui|KBV Krabi
    VN Asia/Ho_Chi_Minh|SGN Ho Chi Minh City|HAN Hanoi|DAD Da Nang
    KH Asia/Phnom_Penh|PNH Phnom Penh|SAI Siem Reap
    LA Asia/Vientiane|LPQ Luang Prabang
    ID Asia/Jakarta|CGK Jakarta|DPS Bali@Asia/Makassar|JOG Yogyakarta|YIA Yogyakarta
    PH Asia/Manila|MNL Manila|CEB Cebu
    HK Asia/Hong_Kong|HKG Hong Kong
    MO Asia/Macau|MFM Macau
    TW Asia/Taipei|TPE Taipei|TSA Taipei|KHH Kaohsiung
    CN Asia/Shanghai|PEK Beijing|PKX Beijing|PVG Shanghai|SHA Shanghai|CAN Guangzhou|SZX Shenzhen|CTU Chengdu|TFU Chengdu
    KR Asia/Seoul|ICN Seoul|GMP Seoul|PUS Busan|CJU Jeju
    JP Asia/Tokyo|HND Tokyo|NRT Tokyo|KIX Osaka|ITM Osaka|CTS Sapporo|FUK Fukuoka|OKA Okinawa|NGO Nagoya|HIJ Hiroshima
    AU Australia/Sydney|SYD Sydney|MEL Melbourne@Australia/Melbourne|BNE Brisbane@Australia/Brisbane|PER Perth@Australia/Perth|ADL Adelaide@Australia/Adelaide|OOL Gold Coast@Australia/Brisbane|CNS Cairns@Australia/Brisbane|HBA Hobart@Australia/Hobart
    NZ Pacific/Auckland|AKL Auckland|WLG Wellington|CHC Christchurch|ZQN Queenstown
    US America/New_York|JFK New York|EWR New York|LGA New York|BOS Boston|IAD Washington|DCA Washington|PHL Philadelphia|MIA Miami|MCO Orlando|ATL Atlanta|CLT Charlotte|DTW Detroit|ORD Chicago@America/Chicago|MDW Chicago@America/Chicago|DFW Dallas@America/Chicago|IAH Houston@America/Chicago|AUS Austin@America/Chicago|MSY New Orleans@America/Chicago|BNA Nashville@America/Chicago|MSP Minneapolis@America/Chicago|DEN Denver@America/Denver|SLC Salt Lake City@America/Denver|PHX Phoenix@America/Phoenix|LAX Los Angeles@America/Los_Angeles|SFO San Francisco@America/Los_Angeles|SAN San Diego@America/Los_Angeles|SEA Seattle@America/Los_Angeles|PDX Portland@America/Los_Angeles|LAS Las Vegas@America/Los_Angeles|HNL Honolulu@Pacific/Honolulu
    CA America/Toronto|YYZ Toronto|YUL Montreal|YOW Ottawa|YVR Vancouver@America/Vancouver|YYC Calgary@America/Edmonton
    MX America/Mexico_City|MEX Mexico City|GDL Guadalajara|OAX Oaxaca|MTY Monterrey@America/Monterrey|CUN Cancun@America/Cancun|SJD Los Cabos@America/Mazatlan
    BR America/Sao_Paulo|GRU Sao Paulo|CGH Sao Paulo|GIG Rio de Janeiro|SDU Rio de Janeiro|BSB Brasilia|SSA Salvador@America/Bahia|REC Recife@America/Recife|FOR Fortaleza@America/Fortaleza|FLN Florianopolis|CNF Belo Horizonte|POA Porto Alegre|CWB Curitiba
    AR America/Argentina/Buenos_Aires|EZE Buenos Aires|AEP Buenos Aires|MDZ Mendoza
    CL America/Santiago|SCL Santiago
    PE America/Lima|LIM Lima|CUZ Cusco
    CO America/Bogota|BOG Bogota|MDE Medellin|CTG Cartagena
    UY America/Montevideo|MVD Montevideo
    EC America/Guayaquil|UIO Quito
    CR America/Costa_Rica|SJO San Jose
    PA America/Panama|PTY Panama City
    CU America/Havana|HAV Havana
    DO America/Santo_Domingo|SDQ Santo Domingo|PUJ Punta Cana
    """

    /// The same city in its own language and in Spanish, Portuguese and Polish, plus the station towns trains name.
    private static let alsoCalled: [String: String] = [
        "milano": "Milan", "mediolan": "Milan", "milao": "Milan", "roma": "Rome", "rzym": "Rome", "venezia": "Venice", "venecia": "Venice", "veneza": "Venice", "wenecja": "Venice",
        "mestre": "Venice", "firenze": "Florence", "florencia": "Florence", "florenca": "Florence", "florencja": "Florence", "napoli": "Naples", "napoles": "Naples", "neapol": "Naples",
        "torino": "Turin", "turyn": "Turin", "genova": "Genoa", "bolonia": "Bologna", "bolonha": "Bologna",
        "sevilla": "Seville", "sevilha": "Seville", "sewilla": "Seville", "barcelone": "Barcelona", "donostia": "San Sebastian", "palma de mallorca": "Palma", "madryt": "Madrid",
        "lisboa": "Lisbon", "lizbona": "Lisbon", "oporto": "Porto", "paryz": "Paris", "niza": "Nice", "nicea": "Nice", "marsella": "Marseille",
        "londres": "London", "londyn": "London", "edimburgo": "Edinburgh", "munchen": "Munich", "muenchen": "Munich", "munique": "Munich", "monachium": "Munich", "berlim": "Berlin",
        "koln": "Cologne", "colonia": "Cologne", "wien": "Vienna", "viena": "Vienna", "wieden": "Vienna", "geneve": "Geneva", "ginebra": "Geneva", "genebra": "Geneva", "genewa": "Geneva",
        "bruxelles": "Brussels", "bruselas": "Brussels", "bruxelas": "Brussels", "bruksela": "Brussels", "kobenhavn": "Copenhagen", "copenhague": "Copenhagen", "kopenhaga": "Copenhagen",
        "goteborg": "Gothenburg", "estocolmo": "Stockholm", "sztokholm": "Stockholm", "warszawa": "Warsaw", "varsovia": "Warsaw", "cracovia": "Krakow", "praha": "Prague", "praga": "Prague",
        "budapeste": "Budapest", "budapeszt": "Budapest", "atenas": "Athens", "ateny": "Athens", "athina": "Athens", "estambul": "Istanbul", "istambul": "Istanbul", "stambul": "Istanbul",
        "tokio": "Tokyo", "toquio": "Tokyo", "seul": "Seoul", "pekin": "Beijing", "pequim": "Beijing", "singapur": "Singapore", "singapura": "Singapore", "dubaj": "Dubai",
        "nueva york": "New York", "nova york": "New York", "nova iorque": "New York", "nowy jork": "New York", "ciudad de mexico": "Mexico City", "cidade do mexico": "Mexico City", "cdmx": "Mexico City",
        "marrakech": "Marrakesh", "marraquexe": "Marrakesh", "el cairo": "Cairo", "saigon": "Ho Chi Minh City", "bangalore": "Bengaluru", "bombay": "Mumbai", "denpasar": "Bali",
        // Polish says cities differently after "w": "gdzie zjeść w Rzymie".
        "rzymie": "Rome", "mediolanie": "Milan", "wenecji": "Venice", "florencji": "Florence", "neapolu": "Naples", "madrycie": "Madrid", "barcelonie": "Barcelona", "lizbonie": "Lisbon", "paryzu": "Paris", "londynie": "London",
        "berlinie": "Berlin", "wiedniu": "Vienna", "pradze": "Prague", "budapeszcie": "Budapest", "atenach": "Athens", "stambule": "Istanbul", "warszawie": "Warsaw", "krakowie": "Krakow", "gdansku": "Gdansk", "wroclawiu": "Wroclaw",
        "poznaniu": "Poznan", "dubaju": "Dubai", "singapurze": "Singapore", "bangkoku": "Bangkok", "nowym jorku": "New York",
        // And after "do": "jadę do Rzymu".
        "rzymu": "Rome", "mediolanu": "Milan", "turynu": "Turin", "bolonii": "Bologna", "madrytu": "Madrid", "barcelony": "Barcelona", "sewilli": "Seville", "lizbony": "Lisbon", "paryza": "Paris", "nicei": "Nice", "londynu": "London", "edynburga": "Edinburgh",
        "berlina": "Berlin", "wiednia": "Vienna", "pragi": "Prague", "budapesztu": "Budapest", "aten": "Athens", "stambulu": "Istanbul", "warszawy": "Warsaw", "krakowa": "Krakow", "gdanska": "Gdansk", "wroclawia": "Wroclaw", "poznania": "Poznan",
        "amsterdamu": "Amsterdam", "brukseli": "Brussels", "kopenhagi": "Copenhagen", "sztokholmu": "Stockholm", "genewy": "Geneva", "singapuru": "Singapore", "seulu": "Seoul", "nowego jorku": "New York",
        "gurugram": "Gurgaon", "puducherry": "Pondicherry", "mysuru": "Mysore", "calcutta": "Kolkata", "madras": "Chennai", "cochin": "Kochi",
        "nyc": "New York", "new york city": "New York", "brooklyn": "New York", "manhattan": "New York", "harlem": "New York", "san fran": "San Francisco", "washington dc": "Washington", "kl": "Kuala Lumpur",
        "nova deli": "Delhi", "new delhi": "Delhi", "nueva delhi": "Delhi", "banguecoque": "Bangkok",
    ]

    /// Cities a train or a hotel puts you in that have no airport above.
    private static let noAirport: [(String, String)] = [
        ("Siena", "IT"), ("Lucca", "IT"), ("Como", "IT"), ("Positano", "IT"), ("Sorrento", "IT"), ("Matera", "IT"), ("Lecce", "IT"), ("Modena", "IT"), ("Parma", "IT"), ("Bergamo", "IT"), ("Padua", "IT"), ("Perugia", "IT"),
        ("Kyoto", "JP"), ("Kanazawa", "JP"), ("Nara", "JP"), ("Hakone", "JP"), ("Kobe", "JP"), ("Toledo", "ES"), ("Cordoba", "ES"), ("Girona", "ES"), ("Cadiz", "ES"), ("Sintra", "PT"), ("Coimbra", "PT"), ("Evora", "PT"),
        ("Avignon", "FR"), ("Reims", "FR"), ("Annecy", "FR"), ("Cannes", "FR"), ("Bath", "GB"), ("Oxford", "GB"), ("Cambridge", "GB"), ("York", "GB"), ("Brighton", "GB"), ("Antwerp", "BE"), ("Ghent", "BE"), ("Bruges", "BE"),
        ("The Hague", "NL"), ("Utrecht", "NL"), ("Lucerne", "CH"), ("Bern", "CH"), ("Hoi An", "VN"), ("Ubud", "ID"), ("Al Ula", "SA"), ("Galway", "IE"), ("Leipzig", "DE"), ("Dresden", "DE"),
        ("Gurgaon", "IN"), ("Noida", "IN"), ("Pondicherry", "IN"), ("Udaipur", "IN"), ("Jodhpur", "IN"), ("Agra", "IN"), ("Varanasi", "IN"), ("Amritsar", "IN"), ("Chandigarh", "IN"), ("Lucknow", "IN"), ("Mysore", "IN"), ("Al Ain", "AE"), ("Fujairah", "AE"),
    ]

    private struct Built { var codes: [String: TripCity] = [:], names: [String: TripCity] = [:], zones: [String: String] = [:], countryZone: [String: String] = [:] }
    private static let built: Built = {
        var b = Built()
        for line in table.split(separator: "\n") {
            let cells = line.trimmingCharacters(in: .whitespaces).components(separatedBy: "|")
            let head = cells[0].split(separator: " ").map(String.init)
            b.countryZone[head[0]] = head[1]
            for c in cells.dropFirst() {
                let bits = String(c.dropFirst(4)).split(separator: "@").map(String.init)
                let city = TripCity(name: bits[0], country: head[0])
                b.codes[String(c.prefix(3))] = city
                b.names[fold(bits[0])] = city
                if bits.count > 1 { b.zones[city.key] = bits[1] }
            }
        }
        for (n, c) in noAirport { b.names[fold(n)] = TripCity(name: n, country: c) }
        for (other, name) in alsoCalled { if let c = b.names[fold(name)] { b.names[other] = c } }
        return b
    }()

    static func airport(_ code: String) -> TripCity? { built.codes[code] }
    static func named(_ s: String, also: [TripCity] = []) -> TripCity? {
        let f = fold(s)
        return also.first { fold($0.name) == f } ?? built.names[f]
    }
    /// Every way a city here is written, for a word that's nearly one of them.
    static var words: [String] { Array(built.names.keys) }
    static func zone(of c: TripCity) -> TimeZone? { (built.zones[c.key] ?? built.countryZone[c.country]).flatMap(TimeZone.init(identifier:)) }
    /// Every city here in one country, for "Where are you on Thursday?".
    static func all(in country: String) -> [TripCity] { Array(Set(built.names.values.filter { $0.country == country })).sorted { $0.name < $1.name } }

    /// Too many people, streets and dishes share these names: they only count as a city beside a flight, a train or a country.
    private static let alsoWords: Set<String> = ["nice", "bath", "split", "male", "goa", "como", "york", "nara", "parma", "bari", "faro", "cork", "san jose", "santiago", "georgia", "florence", "valencia", "sofia", "verona", "siena", "lima", "portland", "phoenix", "charlotte", "austin", "salvador"]

    struct Hit { let city: TripCity; let range: Range<Int>; let sure: Bool }
    /// Cities named in some text, in order. Works on whole words, and the longest name wins ("New York", not "York").
    static func find(in text: String, also: [TripCity] = []) -> [Hit] {
        let words = fold(text).split(separator: " ").map(String.init)
        var out: [Hit] = [], i = 0
        while i < words.count {
            var step = 1
            for n in stride(from: min(4, words.count - i), through: 1, by: -1) {
                let s = words[i..<(i + n)].joined(separator: " ")
                if let c = named(s, also: also) { out.append(Hit(city: c, range: i..<(i + n), sure: !alsoWords.contains(s))); step = n; break }
            }
            i += step
        }
        return out
    }

    /// Airport codes written as codes: capitals, three letters, and ones we know. "MXP", never "Lin" or "cia".
    static func codes(in text: String) -> [TripCity] {
        text.split { !($0.isLetter || $0.isNumber) }.compactMap { w in w.count == 3 && w.allSatisfy { $0.isUppercase && $0.isASCII } ? airport(String(w)) : nil }
    }
}
