package com.adityavaidya.chili.app.trips

import com.adityavaidya.chili.kit.L10n
import kotlinx.serialization.Serializable
import java.text.Normalizer
import java.time.ZoneId

/* TripCities.swift: cities and airports a calendar might mention, matched on the phone. Nothing here asks a server or Apple. */

@Serializable
data class TripCity(
    val name: String,
    /** ISO code ("IT"). */
    val country: String,
    /** Known once the server or Apple Maps has placed the city by its name. */
    val lat: Double? = null, val lng: Double? = null,
) {
    val key: String get() = TripCities.fold(name) + "|" + country
    override fun equals(other: Any?) = other is TripCity && other.key == key
    override fun hashCode() = key.hashCode()
    /** As this phone's language says it. The plan, the server and Apple Maps keep the English name. */
    val shown: String get() = L10n.city(name)
    val zone: ZoneId? get() = TripCities.zone(this)
    val point: TripPoint? get() = lat?.let { a -> lng?.let { TripPoint(a, it) } }
}

object TripCities {
    private val marks = Regex("\\p{Mn}+")
    /** Lower case, no accents, single spaces: "Málaga," and "malaga" are the same. */
    fun fold(s: String): String {
        val f = marks.replace(Normalizer.normalize(s, Normalizer.Form.NFD), "").lowercase(java.util.Locale.ENGLISH).replace("ł", "l")
        val b = StringBuilder(f.length); var gap = false
        var i = 0
        while (i < f.length) {
            val c = f.codePointAt(i); i += Character.charCount(c)
            if (Character.isLetterOrDigit(c)) { if (gap && b.isNotEmpty()) b.append(' '); gap = false; b.appendCodePoint(c) } else gap = true
        }
        return b.toString()
    }
    fun words(s: String): List<String> = fold(s).split(" ").filter { it.isNotEmpty() }

    /** Country: its time zone (where it has one that matters here), then CODE City, with @zone where the country has several. */
    private const val table = """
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

    /** The same city in its own language and in Spanish, Portuguese and Polish, plus the station towns trains name. */
    private val alsoCalled: Map<String, String> by lazy { mapOf(
        "milano" to "Milan", "mediolan" to "Milan", "milao" to "Milan", "roma" to "Rome", "rzym" to "Rome", "venezia" to "Venice", "venecia" to "Venice", "veneza" to "Venice", "wenecja" to "Venice",
        "mestre" to "Venice", "firenze" to "Florence", "florencia" to "Florence", "florenca" to "Florence", "florencja" to "Florence", "napoli" to "Naples", "napoles" to "Naples", "neapol" to "Naples",
        "torino" to "Turin", "turyn" to "Turin", "genova" to "Genoa", "bolonia" to "Bologna", "bolonha" to "Bologna",
        "sevilla" to "Seville", "sevilha" to "Seville", "sewilla" to "Seville", "barcelone" to "Barcelona", "donostia" to "San Sebastian", "palma de mallorca" to "Palma", "madryt" to "Madrid",
        "lisboa" to "Lisbon", "lizbona" to "Lisbon", "oporto" to "Porto", "paryz" to "Paris", "niza" to "Nice", "nicea" to "Nice", "marsella" to "Marseille",
        "londres" to "London", "londyn" to "London", "edimburgo" to "Edinburgh", "munchen" to "Munich", "muenchen" to "Munich", "munique" to "Munich", "monachium" to "Munich", "berlim" to "Berlin",
        "koln" to "Cologne", "colonia" to "Cologne", "wien" to "Vienna", "viena" to "Vienna", "wieden" to "Vienna", "geneve" to "Geneva", "ginebra" to "Geneva", "genebra" to "Geneva", "genewa" to "Geneva",
        "bruxelles" to "Brussels", "bruselas" to "Brussels", "bruxelas" to "Brussels", "bruksela" to "Brussels", "kobenhavn" to "Copenhagen", "copenhague" to "Copenhagen", "kopenhaga" to "Copenhagen",
        "goteborg" to "Gothenburg", "estocolmo" to "Stockholm", "sztokholm" to "Stockholm", "warszawa" to "Warsaw", "varsovia" to "Warsaw", "cracovia" to "Krakow", "praha" to "Prague", "praga" to "Prague",
        "budapeste" to "Budapest", "budapeszt" to "Budapest", "atenas" to "Athens", "ateny" to "Athens", "athina" to "Athens", "estambul" to "Istanbul", "istambul" to "Istanbul", "stambul" to "Istanbul",
        "tokio" to "Tokyo", "toquio" to "Tokyo", "seul" to "Seoul", "pekin" to "Beijing", "pequim" to "Beijing", "singapur" to "Singapore", "singapura" to "Singapore", "dubaj" to "Dubai",
        "nueva york" to "New York", "nova york" to "New York", "nova iorque" to "New York", "nowy jork" to "New York", "ciudad de mexico" to "Mexico City", "cidade do mexico" to "Mexico City", "cdmx" to "Mexico City",
        "marrakech" to "Marrakesh", "marraquexe" to "Marrakesh", "el cairo" to "Cairo", "saigon" to "Ho Chi Minh City", "bangalore" to "Bengaluru", "bombay" to "Mumbai", "denpasar" to "Bali",
        // Polish says cities differently after "w" to "gdzie zjeść w Rzymie".
        "rzymie" to "Rome", "mediolanie" to "Milan", "wenecji" to "Venice", "florencji" to "Florence", "neapolu" to "Naples", "madrycie" to "Madrid", "barcelonie" to "Barcelona", "lizbonie" to "Lisbon", "paryzu" to "Paris", "londynie" to "London",
        "berlinie" to "Berlin", "wiedniu" to "Vienna", "pradze" to "Prague", "budapeszcie" to "Budapest", "atenach" to "Athens", "stambule" to "Istanbul", "warszawie" to "Warsaw", "krakowie" to "Krakow", "gdansku" to "Gdansk", "wroclawiu" to "Wroclaw",
        "poznaniu" to "Poznan", "dubaju" to "Dubai", "singapurze" to "Singapore", "bangkoku" to "Bangkok", "nowym jorku" to "New York",
        // And after "do" to "jadę do Rzymu".
        "rzymu" to "Rome", "mediolanu" to "Milan", "turynu" to "Turin", "bolonii" to "Bologna", "madrytu" to "Madrid", "barcelony" to "Barcelona", "sewilli" to "Seville", "lizbony" to "Lisbon", "paryza" to "Paris", "nicei" to "Nice", "londynu" to "London", "edynburga" to "Edinburgh",
        "berlina" to "Berlin", "wiednia" to "Vienna", "pragi" to "Prague", "budapesztu" to "Budapest", "aten" to "Athens", "stambulu" to "Istanbul", "warszawy" to "Warsaw", "krakowa" to "Krakow", "gdanska" to "Gdansk", "wroclawia" to "Wroclaw", "poznania" to "Poznan",
        "amsterdamu" to "Amsterdam", "brukseli" to "Brussels", "kopenhagi" to "Copenhagen", "sztokholmu" to "Stockholm", "genewy" to "Geneva", "singapuru" to "Singapore", "seulu" to "Seoul", "nowego jorku" to "New York",
        "gurugram" to "Gurgaon", "puducherry" to "Pondicherry", "mysuru" to "Mysore", "calcutta" to "Kolkata", "madras" to "Chennai", "cochin" to "Kochi",
        "nyc" to "New York", "new york city" to "New York", "brooklyn" to "New York", "manhattan" to "New York", "harlem" to "New York", "san fran" to "San Francisco", "washington dc" to "Washington", "kl" to "Kuala Lumpur",
        "nova deli" to "Delhi", "new delhi" to "Delhi", "nueva delhi" to "Delhi", "banguecoque" to "Bangkok",
    ) }

    /** Cities a train or a hotel puts you in that have no airport above. */
    private val noAirport: List<Pair<String, String>> by lazy { listOf(
        "Siena" to "IT", "Lucca" to "IT", "Como" to "IT", "Positano" to "IT", "Sorrento" to "IT", "Matera" to "IT", "Lecce" to "IT", "Modena" to "IT", "Parma" to "IT", "Bergamo" to "IT", "Padua" to "IT", "Perugia" to "IT",
        "Kyoto" to "JP", "Kanazawa" to "JP", "Nara" to "JP", "Hakone" to "JP", "Kobe" to "JP", "Toledo" to "ES", "Cordoba" to "ES", "Girona" to "ES", "Cadiz" to "ES", "Sintra" to "PT", "Coimbra" to "PT", "Evora" to "PT",
        "Avignon" to "FR", "Reims" to "FR", "Annecy" to "FR", "Cannes" to "FR", "Bath" to "GB", "Oxford" to "GB", "Cambridge" to "GB", "York" to "GB", "Brighton" to "GB", "Antwerp" to "BE", "Ghent" to "BE", "Bruges" to "BE",
        "The Hague" to "NL", "Utrecht" to "NL", "Lucerne" to "CH", "Bern" to "CH", "Hoi An" to "VN", "Ubud" to "ID", "Al Ula" to "SA", "Galway" to "IE", "Leipzig" to "DE", "Dresden" to "DE",
        "Gurgaon" to "IN", "Noida" to "IN", "Pondicherry" to "IN", "Udaipur" to "IN", "Jodhpur" to "IN", "Agra" to "IN", "Varanasi" to "IN", "Amritsar" to "IN", "Chandigarh" to "IN", "Lucknow" to "IN", "Mysore" to "IN", "Al Ain" to "AE", "Fujairah" to "AE",
    ) }

    private class Built {
        val codes = HashMap<String, TripCity>(); val names = HashMap<String, TripCity>(); val zones = HashMap<String, String>(); val countryZone = HashMap<String, String>()
        init {
            for (line in table.lines().map { it.trim() }.filter { it.isNotEmpty() }) {
                val cells = line.split("|"); val head = cells[0].split(" ")
                countryZone[head[0]] = head[1]
                for (c in cells.drop(1)) {
                    val bits = c.drop(4).split("@"); val city = TripCity(bits[0], head[0])
                    codes[c.take(3)] = city; names[fold(bits[0])] = city
                    if (bits.size > 1) zones[city.key] = bits[1]
                }
            }
            for ((n, c) in noAirport) names[fold(n)] = TripCity(n, c)
            for ((other, name) in alsoCalled) names[fold(name)]?.let { names[other] = it }
        }
    }
    private val built by lazy { Built() }

    fun airport(code: String): TripCity? = built.codes[code]
    fun named(s: String, also: List<TripCity> = emptyList()): TripCity? { val f = fold(s); return also.firstOrNull { fold(it.name) == f } ?: built.names[f] }
    /** Every way a city here is written, for a word that's nearly one of them. */
    val spellings: Set<String> get() = built.names.keys
    fun zone(c: TripCity): ZoneId? = (built.zones[c.key] ?: built.countryZone[c.country])?.let { runCatching { ZoneId.of(it) }.getOrNull() }
    /** Every city here in one country, for "Where are you on Thursday?". */
    fun all(country: String): List<TripCity> = built.names.values.filter { it.country == country }.toSet().sortedBy { it.name }

    /** Too many people, streets and dishes share these names: they only count as a city beside a flight, a train or a country. */
    private val alsoWords = setOf("nice", "bath", "split", "male", "goa", "como", "york", "nara", "parma", "bari", "faro", "cork", "san jose", "santiago", "georgia", "florence", "valencia", "sofia", "verona", "siena", "lima", "portland", "phoenix", "charlotte", "austin", "salvador")

    /** [range] counts words, its end not included. */
    data class Hit(val city: TripCity, val start: Int, val end: Int, val sure: Boolean)
    /** Cities named in some text, in order. Works on whole words, and the longest name wins ("New York", not "York"). */
    fun find(text: String, also: List<TripCity> = emptyList()): List<Hit> {
        val words = words(text); val out = mutableListOf<Hit>(); var i = 0
        while (i < words.size) {
            var step = 1
            for (n in minOf(4, words.size - i) downTo 1) {
                val s = words.subList(i, i + n).joinToString(" ")
                val c = named(s, also)
                if (c != null) { out += Hit(c, i, i + n, s !in alsoWords); step = n; break }
            }
            i += step
        }
        return out
    }

    /** Airport codes written as codes: capitals, three letters, and ones we know. "MXP", never "Lin" or "cia". */
    fun codes(text: String): List<TripCity> =
        text.split(Regex("[^\\p{L}\\p{N}]+")).mapNotNull { w -> if (w.length == 3 && w.all { it in 'A'..'Z' }) airport(w) else null }

    /** The same city under two names: one name holds the other, and they're in the same place. */
    fun twins(a: TripCity, b: TripCity): Boolean {
        val x = a.point ?: return false; val u = b.point ?: return false
        if (a.country != b.country || TripCalendar.km(x.lat, x.lng, u.lat, u.lng) >= 25) return false
        val p = words(a.name).toSet(); val q = words(b.name).toSet()
        return q.containsAll(p) || p.containsAll(q)
    }
}
