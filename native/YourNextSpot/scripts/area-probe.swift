import CoreLocation
import Foundation
setvbuf(stdout, nil, _IOLBF, 0)
let points = """
Paris-4 shot middle|48.8528|2.3600
Paris-4 St-Gervais|48.8556|2.3560
Paris-4 river|48.8520|2.3575
Paris-4 Arsenal|48.8515|2.3635
Paris-12 cell corner|48.8475|2.3655
Paris-5 cell corner|48.8465|2.3570
Paris-12 Quai Rapee|48.8450|2.3670
Paris-11 Bastille|48.8545|2.3705
Paris-3|48.8630|2.3600
Paris-18 Montmartre|48.8867|2.3400
Paris-7|48.8560|2.3120
Lyon-2|45.7580|4.8320
Lyon-Croix-Rousse|45.7745|4.8310
Marseille-7|43.2850|5.3600
Marseille-1|43.2965|5.3760
Vienna-1|48.2085|16.3720
Vienna-7 Neubau|48.2020|16.3490
Vienna-2|48.2170|16.3900
Budapest-5|47.5000|19.0510
Budapest-7|47.4980|19.0650
Budapest-1 Castle|47.4970|19.0390
Prague-1|50.0870|14.4210
Prague-2 Vinohrady|50.0750|14.4400
Prague-3 Zizkov|50.0840|14.4550
Zurich-4|47.3770|8.5270
Zurich-1|47.3700|8.5430
Saigon-1|10.7760|106.7010
Saigon-3|10.7830|106.6870
Hanoi Old Quarter|21.0340|105.8510
Taipei Daan|25.0330|121.5430
Taipei Ximending|25.0420|121.5070
Seoul Itaewon|37.5345|126.9945
Seoul Hongdae|37.5560|126.9240
Tokyo Shibuya|35.6595|139.7005
Tokyo Shimokita|35.6615|139.6670
Osaka Namba|34.6660|135.5010
Kyoto Gion|35.0037|135.7750
Barcelona Gothic|41.3830|2.1770
Barcelona Gracia|41.4030|2.1570
Madrid Malasana|40.4265|-3.7040
Rome Trastevere|41.8890|12.4700
Rome Monti|41.8950|12.4930
Milan Brera|45.4720|9.1880
Milan Navigli|45.4510|9.1760
Naples Centro|40.8490|14.2560
Berlin Kreuzberg|52.4990|13.4180
Berlin Mitte|52.5260|13.4020
Amsterdam Pijp|52.3550|4.8930
Lisbon Alfama|38.7110|-9.1300
Lisbon Bairro Alto|38.7130|-9.1450
Istanbul Karakoy|41.0240|28.9770
Mexico Roma|19.4180|-99.1620
Mexico Condesa|19.4120|-99.1740
Buenos Aires Palermo|-34.5880|-58.4300
Sao Paulo Pinheiros|-23.5630|-46.6900
Chicago Loop|41.8820|-87.6290
San Francisco Mission|37.7600|-122.4190
Los Angeles DTLA|34.0430|-118.2520
Toronto|43.6540|-79.4000
Sydney Surry Hills|-33.8850|151.2110
Melbourne Fitzroy|-37.7985|144.9780
Melbourne CBD|-37.8150|144.9660
Cairo Zamalek|30.0610|31.2200
Bangkok Thonglor|13.7300|100.5820
KL Bukit Bintang|3.1470|101.7100
Bali Seminyak|-8.6900|115.1650
Jakarta Menteng|-6.1960|106.8330
""".split(separator: "\n").map { $0.split(separator: "|").map(String.init) }
let shard = Int(CommandLine.arguments.dropFirst().first ?? "0")!
let g = CLGeocoder()
for (n, q) in points.enumerated() where n % 2 == shard {
  for _ in 0..<3 {
    do {
      let p = try await g.reverseGeocodeLocation(CLLocation(latitude: Double(q[1])!, longitude: Double(q[2])!), preferredLocale: Locale(identifier: "en_US")).first
      print("AT \(q[0]): sub=\(p?.subLocality ?? "-") | loc=\(p?.locality ?? "-") | subAdm=\(p?.subAdministrativeArea ?? "-") | adm=\(p?.administrativeArea ?? "-") | st=\(p?.thoroughfare ?? "-") | aoi=\(p?.areasOfInterest ?? [])")
      break
    } catch { print("error \((error as NSError).code)"); try? await Task.sleep(for: .seconds(15)) }
  }
  try? await Task.sleep(for: .seconds(1.3))
}
