/**
 * Where the guides' cities are: "city|country|lat|lng", for every city with at least two places on a list. Used to turn
 * "a week in Italy" into cities. Positions from GeoNames (geonames.org, CC BY 4.0).
 */
export const GUIDE_CITY_PLACES = `
Abu Dhabi|AE|24.451|54.397
Dubai|AE|25.077|55.309
Buenos Aires|AR|-34.613|-58.377
Graz|AT|47.067|15.442
Salzburg|AT|47.799|13.044
Vienna|AT|48.208|16.372
Melbourne|AU|-37.814|144.963
Sydney|AU|-33.868|151.207
Brussels|BE|50.850|4.349
Rio de Janeiro|BR|-22.906|-43.182
São Paulo|BR|-23.547|-46.636
Calgary|CA|51.050|-114.085
Montreal|CA|45.509|-73.588
Toronto|CA|43.700|-79.416
Vancouver|CA|49.250|-123.119
Victoria|CA|48.436|-123.352
Zurich|CH|47.367|8.550
Santiago|CL|-33.457|-70.648
Beijing|CN|39.907|116.397
Chengdu|CN|30.667|104.067
Hangzhou|CN|30.294|120.161
Shanghai|CN|31.222|121.458
Shenzhen|CN|22.546|114.068
Bogotá|CO|4.610|-74.082
Medellín|CO|6.252|-75.564
Brno|CZ|49.195|16.608
Prague|CZ|50.088|14.421
Baden-Baden|DE|48.761|8.240
Baiersbronn|DE|48.503|8.377
Berlin|DE|52.524|13.411
Cologne|DE|50.933|6.950
Dresden|DE|51.051|13.738
Düsseldorf|DE|51.222|6.776
Frankfurt|DE|50.116|8.684
Hamburg|DE|53.551|9.993
Hanover|DE|52.371|9.733
Leipzig|DE|51.340|12.371
Munich|DE|48.137|11.575
Nuremberg|DE|49.454|11.078
Saarbrücken|DE|49.233|7.010
Stuttgart|DE|48.782|9.177
Copenhagen|DK|55.676|12.566
Quito|EC|-0.230|-78.525
Cairo|EG|30.063|31.250
Adeje|ES|28.123|-16.726
Alicante|ES|38.345|-0.481
Barcelona|ES|41.389|2.159
Bilbao|ES|43.263|-2.925
Burgos|ES|42.341|-3.702
Cádiz|ES|36.527|-6.289
Calp|ES|38.645|0.044
Cambrils|ES|41.070|1.059
Cartagena|ES|37.605|-0.986
Córdoba|ES|37.892|-4.773
Dénia|ES|38.841|0.106
Gijón|ES|43.536|-5.662
Girona|ES|41.983|2.825
Huesca|ES|42.136|-0.409
Ibiza|ES|38.909|1.433
Jaén|ES|37.769|-3.790
Jerez de la Frontera|ES|36.686|-6.136
Las Palmas de Gran Canaria|ES|28.100|-15.413
León|ES|42.600|-5.570
Logroño|ES|42.467|-2.450
Madrid|ES|40.416|-3.703
Málaga|ES|36.720|-4.420
Marbella|ES|36.515|-4.886
Miranda de Ebro|ES|42.687|-2.947
Murcia|ES|37.987|-1.130
Ourense|ES|42.337|-7.864
Palma|ES|39.569|2.650
Pamplona|ES|42.817|-1.643
Salamanca|ES|40.969|-5.664
San Sebastián|ES|43.313|-1.975
Santander|ES|43.465|-3.804
Santiago de Compostela|ES|42.881|-8.546
Seville|ES|37.383|-5.973
Sigüenza|ES|41.069|-2.643
Ulldecona|ES|40.597|0.447
València|ES|39.470|-0.377
Valladolid|ES|41.655|-4.724
Vigo|ES|42.233|-8.723
Xàbia|ES|38.783|0.167
Zaragoza|ES|41.656|-0.877
Helsinki|FI|60.170|24.935
Annecy|FR|45.909|6.126
Biarritz|FR|43.481|-1.557
Bordeaux|FR|44.840|-0.581
Courchevel|FR|45.415|6.636
Lille|FR|50.633|3.059
Lyon|FR|45.748|4.847
Marseille|FR|43.297|5.381
Megève|FR|45.857|6.618
Montpellier|FR|43.611|3.877
Nantes|FR|47.217|-1.553
Nice|FR|43.703|7.266
Paris|FR|48.853|2.349
Reims|FR|49.265|4.029
Saint-Tropez|FR|43.268|6.640
Strasbourg|FR|48.584|7.746
Toulouse|FR|43.604|1.444
Ambleside|GB|54.433|-2.962
Belfast|GB|54.597|-5.925
Birmingham|GB|52.481|-1.900
Bristol|GB|51.455|-2.597
Cambridge|GB|52.200|0.117
Cardiff|GB|51.480|-3.180
Cheltenham|GB|51.900|-2.080
Edinburgh|GB|55.952|-3.196
Glasgow|GB|55.865|-4.258
Lichfield|GB|52.682|-1.825
London|GB|51.509|-0.126
Manchester|GB|53.481|-2.237
Marlow|GB|51.569|-0.774
Newquay|GB|50.416|-5.073
Nottingham|GB|52.954|-1.150
Accra|GH|5.556|-0.197
Athens|GR|37.984|23.728
Santorini|GR|36.416|25.432
Thessaloniki|GR|40.640|22.944
Antigua Guatemala|GT|14.561|-90.734
Guatemala City|GT|14.641|-90.513
Hong Kong|HK|22.278|114.175
Tegucigalpa|HN|14.082|-87.207
Budapest|HU|47.498|19.040
Canggu|ID|-8.648|115.138
Jakarta|ID|-6.215|106.845
Jimbaran|ID|-8.791|115.160
Seminyak|ID|-8.691|115.168
Ubud|ID|-8.510|115.265
Bray|IE|53.203|-6.098
Dublin|IE|53.333|-6.249
Galway|IE|53.2707|-9.0568
Bengaluru|IN|12.972|77.594
Chennai|IN|13.088|80.278
Goa|IN|15.4909|73.8278
Hyderabad|IN|17.384|78.456
Kolkata|IN|22.563|88.363
Mumbai|IN|19.073|72.883
New Delhi|IN|28.636|77.224
Pune|IN|18.520|73.855
Alba|IT|44.700|8.035
Amalfi|IT|40.635|14.602
Bergamo|IT|45.696|9.667
Bologna|IT|44.494|11.343
Cagliari|IT|39.231|9.119
Caserta|IT|41.073|14.332
Catania|IT|37.492|15.070
Cortina d'Ampezzo|IT|46.537|12.139
Ferrara|IT|44.838|11.621
Florence|IT|43.779|11.246
Genoa|IT|44.405|8.944
Lecce|IT|40.355|18.172
Milan|IT|45.464|9.190
Modena|IT|44.648|10.925
Naples|IT|40.852|14.268
Palermo|IT|38.116|13.361
Parma|IT|44.799|10.326
Perugia|IT|43.112|12.389
Positano|IT|40.628|14.484
Rome|IT|41.892|12.511
Senigallia|IT|43.716|13.209
Sorrento|IT|40.627|14.378
Taormina|IT|37.854|15.289
Trieste|IT|45.650|13.777
Turin|IT|45.070|7.687
Venice|IT|45.437|12.333
Verona|IT|45.430|10.984
Vico Equense|IT|40.660|14.434
Amman|JO|31.955|35.945
Kanazawa|JP|36.600|136.617
Kyoto|JP|35.021|135.754
Osaka|JP|34.694|135.502
Tokyo|JP|35.690|139.692
Nairobi|KE|-1.283|36.817
Busan|KR|35.102|129.030
Seoul|KR|37.566|126.978
Kuwait City|KW|29.370|47.978
Beirut|LB|33.893|35.502
Marrakech|MA|31.6295|-7.9811
Casablanca|MA|33.588|-7.611
Monaco|MC|43.733|7.417
Macau|MO|22.201|113.546
Guadalajara|MX|20.667|-103.392
Mexico City|MX|19.428|-99.128
Monterrey|MX|25.675|-100.318
Tijuana|MX|32.503|-117.004
Kuala Lumpur|MY|3.141|101.687
Penang|MY|5.4141|100.3288
Lagos|NG|6.445|3.430
Amsterdam|NL|52.374|4.890
Rotterdam|NL|51.923|4.478
The Hague|NL|52.077|4.299
Utrecht|NL|52.091|5.122
Oslo|NO|59.913|10.746
Auckland|NZ|-36.849|174.764
Panama City|PA|8.994|-79.520
Cusco|PE|-13.523|-71.967
Lima|PE|-12.043|-77.028
Makati|PH|14.550|121.033
Manila|PH|14.604|120.982
Białystok|PL|53.133|23.164
Gdańsk|PL|54.352|18.649
Kraków|PL|50.061|19.937
Poznań|PL|52.407|16.930
Sopot|PL|54.442|18.560
Warsaw|PL|52.230|21.012
Wrocław|PL|51.100|17.033
San Juan|PR|18.4663|-66.1057
Cascais|PT|38.697|-9.421
Funchal|PT|32.666|-16.925
Lisbon|PT|38.717|-9.133
Porto|PT|41.150|-8.611
Sintra|PT|38.801|-9.378
Vila Nova de Gaia|PT|41.124|-8.612
Doha|QA|25.285|51.531
Riyadh|SA|24.688|46.722
Stockholm|SE|59.329|18.069
Singapore|SG|1.290|103.850
Bangkok|TH|13.754|100.501
Chiang Mai|TH|18.790|98.985
Phuket|TH|7.891|98.398
Ankara|TR|39.920|32.854
Antalya|TR|36.908|30.696
Bodrum|TR|37.035|27.430
Istanbul|TR|41.014|28.950
Izmir|TR|38.413|27.138
Nevşehir|TR|38.625|34.712
Ürgüp|TR|38.630|34.912
Kaohsiung|TW|22.616|120.313
Taichung|TW|24.147|120.684
Tainan|TW|22.991|120.213
Taipei|TW|25.048|121.532
Atlanta|US|33.749|-84.388
Austin|US|30.267|-97.743
Beverly Hills|US|34.074|-118.400
Boston|US|42.358|-71.060
Carlsbad|US|33.158|-117.351
Carmel-by-the-Sea|US|39.978|-86.118
Charleston|US|32.777|-79.931
Chicago|US|41.850|-87.650
Encino|US|34.159|-118.501
Healdsburg|US|38.610|-122.869
Houston|US|29.763|-95.363
Los Angeles|US|34.052|-118.244
Miami|US|25.774|-80.194
New Orleans|US|29.955|-90.075
New York|US|40.714|-74.006
Oakland|US|37.804|-122.271
Paso Robles|US|35.627|-120.691
Philadelphia|US|39.952|-75.164
Portland|US|45.523|-122.676
Sacramento|US|38.582|-121.494
San Diego|US|32.716|-117.165
San Francisco|US|37.775|-122.419
Santa Monica|US|34.019|-118.491
Washington DC|US|38.895|-77.036
Caracas|VE|10.488|-66.879
Da Nang|VN|16.068|108.221
Hanoi|VN|21.024|105.841
Ho Chi Minh City|VN|10.823|106.630
Cape Town|ZA|-33.926|18.423
Johannesburg|ZA|-26.170|28.045
`;
