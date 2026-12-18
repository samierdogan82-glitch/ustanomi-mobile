/// Where a service happens: Türkiye's 81 provinces grouped by region, the
/// districts of the ten biggest cities, and the "area" a search or profile
/// points at (all of Türkiye / a city / a city + district).
///
/// Pure Dart on purpose (no Flutter import): used by the request form, the
/// profile editor and Explore, and unit-tested without widgets.
library;

List<String> prioritizedDistricts(String? city) {
  final districts = districtsOf(city);
  if (city != 'Konya') return districts;
  return <String>{'Selçuklu', 'Meram', 'Karatay', ...districts}.toList();
}

class TurkeyRegion {
  const TurkeyRegion(this.code, this.label, this.cities);
  final String code;
  final String label;
  final List<String> cities;
}

/// The seven geographic regions; together they hold every province once.
const List<TurkeyRegion> kTurkeyRegions = <TurkeyRegion>[
  TurkeyRegion('MARMARA', 'Marmara', <String>[
    'İstanbul',
    'Kocaeli',
    'Bursa',
    'Balıkesir',
    'Bilecik',
    'Çanakkale',
    'Edirne',
    'Kırklareli',
    'Sakarya',
    'Tekirdağ',
    'Yalova',
  ]),
  TurkeyRegion('EGE', 'Ege', <String>[
    'İzmir',
    'Afyonkarahisar',
    'Aydın',
    'Denizli',
    'Kütahya',
    'Manisa',
    'Muğla',
    'Uşak',
  ]),
  TurkeyRegion('AKDENIZ', 'Akdeniz', <String>[
    'Antalya',
    'Adana',
    'Burdur',
    'Hatay',
    'Isparta',
    'Kahramanmaraş',
    'Mersin',
    'Osmaniye',
  ]),
  TurkeyRegion('IC_ANADOLU', 'İç Anadolu', <String>[
    'Ankara',
    'Konya',
    'Kayseri',
    'Aksaray',
    'Çankırı',
    'Eskişehir',
    'Karaman',
    'Kırıkkale',
    'Kırşehir',
    'Nevşehir',
    'Niğde',
    'Sivas',
    'Yozgat',
  ]),
  TurkeyRegion('KARADENIZ', 'Karadeniz', <String>[
    'Samsun',
    'Trabzon',
    'Amasya',
    'Artvin',
    'Bartın',
    'Bayburt',
    'Bolu',
    'Çorum',
    'Düzce',
    'Giresun',
    'Gümüşhane',
    'Karabük',
    'Kastamonu',
    'Ordu',
    'Rize',
    'Sinop',
    'Tokat',
    'Zonguldak',
  ]),
  TurkeyRegion('DOGU_ANADOLU', 'Doğu Anadolu', <String>[
    'Erzurum',
    'Malatya',
    'Van',
    'Ağrı',
    'Ardahan',
    'Bingöl',
    'Bitlis',
    'Elazığ',
    'Erzincan',
    'Hakkari',
    'Iğdır',
    'Kars',
    'Muş',
    'Tunceli',
  ]),
  TurkeyRegion('GUNEYDOGU', 'Güneydoğu Anadolu', <String>[
    'Gaziantep',
    'Diyarbakır',
    'Şanlıurfa',
    'Adıyaman',
    'Batman',
    'Kilis',
    'Mardin',
    'Siirt',
    'Şırnak',
  ]),
];

/// The ten cities most requests come from; shown first everywhere.
const List<String> kPopularCities = <String>[
  'Konya',
  'İstanbul',
  'Ankara',
  'İzmir',
  'Bursa',
  'Antalya',
  'Kocaeli',
  'Adana',
  'Gaziantep',
  'Kayseri',
];

/// All 81 provinces: the popular ten first, the rest in Turkish
/// alphabetical order.
const List<String> kTurkeyCities = <String>[
  ...kPopularCities,
  'Adıyaman',
  'Afyonkarahisar',
  'Ağrı',
  'Aksaray',
  'Amasya',
  'Ardahan',
  'Artvin',
  'Aydın',
  'Balıkesir',
  'Bartın',
  'Batman',
  'Bayburt',
  'Bilecik',
  'Bingöl',
  'Bitlis',
  'Bolu',
  'Burdur',
  'Çanakkale',
  'Çankırı',
  'Çorum',
  'Denizli',
  'Diyarbakır',
  'Düzce',
  'Edirne',
  'Elazığ',
  'Erzincan',
  'Erzurum',
  'Eskişehir',
  'Giresun',
  'Gümüşhane',
  'Hakkari',
  'Hatay',
  'Iğdır',
  'Isparta',
  'Kahramanmaraş',
  'Karabük',
  'Karaman',
  'Kars',
  'Kastamonu',
  'Kırıkkale',
  'Kırklareli',
  'Kırşehir',
  'Kilis',
  'Kütahya',
  'Malatya',
  'Manisa',
  'Mardin',
  'Mersin',
  'Muğla',
  'Muş',
  'Nevşehir',
  'Niğde',
  'Ordu',
  'Osmaniye',
  'Rize',
  'Sakarya',
  'Samsun',
  'Siirt',
  'Sinop',
  'Sivas',
  'Şanlıurfa',
  'Şırnak',
  'Tekirdağ',
  'Tokat',
  'Trabzon',
  'Tunceli',
  'Uşak',
  'Van',
  'Yalova',
  'Yozgat',
  'Zonguldak',
];

/// Districts of the popular cities (official district lists). Other cities
/// have none yet: the UI then offers the city only.
const Map<String, List<String>> kDistrictsByCity = <String, List<String>>{
  'İstanbul': <String>[
    'Adalar', 'Arnavutköy', 'Ataşehir', 'Avcılar', 'Bağcılar', 'Bahçelievler',
    'Bakırköy', 'Başakşehir', 'Bayrampaşa', 'Beşiktaş', 'Beykoz', 'Beylikdüzü',
    'Beyoğlu', 'Büyükçekmece', 'Çatalca', 'Çekmeköy', 'Esenler', 'Esenyurt',
    'Eyüpsultan', 'Fatih', 'Gaziosmanpaşa', 'Güngören', 'Kadıköy', 'Kağıthane',
    'Kartal', 'Küçükçekmece', 'Maltepe', 'Pendik', 'Sancaktepe', 'Sarıyer',
    'Silivri', 'Sultanbeyli', 'Sultangazi', 'Şile', 'Şişli', 'Tuzla',
    'Ümraniye', 'Üsküdar', 'Zeytinburnu', //
  ],
  'Ankara': <String>[
    'Akyurt', 'Altındağ', 'Ayaş', 'Bala', 'Beypazarı', 'Çamlıdere', 'Çankaya',
    'Çubuk', 'Elmadağ', 'Etimesgut', 'Evren', 'Gölbaşı', 'Güdül', 'Haymana',
    'Kahramankazan', 'Kalecik', 'Keçiören', 'Kızılcahamam', 'Mamak',
    'Nallıhan', 'Polatlı', 'Pursaklar', 'Sincan', 'Şereflikoçhisar',
    'Yenimahalle', //
  ],
  'İzmir': <String>[
    'Aliağa', 'Balçova', 'Bayındır', 'Bayraklı', 'Bergama', 'Beydağ',
    'Bornova', 'Buca', 'Çeşme', 'Çiğli', 'Dikili', 'Foça', 'Gaziemir',
    'Güzelbahçe', 'Karabağlar', 'Karaburun', 'Karşıyaka', 'Kemalpaşa', 'Kınık',
    'Kiraz', 'Konak', 'Menderes', 'Menemen', 'Narlıdere', 'Ödemiş',
    'Seferihisar', 'Selçuk', 'Tire', 'Torbalı', 'Urla', //
  ],
  'Bursa': <String>[
    'Büyükorhan', 'Gemlik', 'Gürsu', 'Harmancık', 'İnegöl', 'İznik',
    'Karacabey', 'Keles', 'Kestel', 'Mudanya', 'Mustafakemalpaşa', 'Nilüfer',
    'Orhaneli', 'Orhangazi', 'Osmangazi', 'Yenişehir', 'Yıldırım', //
  ],
  'Antalya': <String>[
    'Akseki', 'Aksu', 'Alanya', 'Demre', 'Döşemealtı', 'Elmalı', 'Finike',
    'Gazipaşa', 'Gündoğmuş', 'İbradı', 'Kaş', 'Kemer', 'Kepez', 'Konyaaltı',
    'Korkuteli', 'Kumluca', 'Manavgat', 'Muratpaşa', 'Serik', //
  ],
  'Kocaeli': <String>[
    'Başiskele', 'Çayırova', 'Darıca', 'Derince', 'Dilovası', 'Gebze',
    'Gölcük', 'İzmit', 'Kandıra', 'Karamürsel', 'Kartepe', 'Körfez', //
  ],
  'Konya': <String>[
    'Ahırlı', 'Akören', 'Akşehir', 'Altınekin', 'Beyşehir', 'Bozkır',
    'Cihanbeyli', 'Çeltik', 'Çumra', 'Derbent', 'Derebucak', 'Doğanhisar',
    'Emirgazi', 'Ereğli', 'Güneysınır', 'Hadim', 'Halkapınar', 'Hüyük', 'Ilgın',
    'Kadınhanı', 'Karapınar', 'Karatay', 'Kulu', 'Meram', 'Sarayönü',
    'Selçuklu', 'Seydişehir', 'Taşkent', 'Tuzlukçu', 'Yalıhüyük', 'Yunak', //
  ],
  'Adana': <String>[
    'Aladağ', 'Ceyhan', 'Çukurova', 'Feke', 'İmamoğlu', 'Karaisalı',
    'Karataş', 'Kozan', 'Pozantı', 'Saimbeyli', 'Sarıçam', 'Seyhan',
    'Tufanbeyli', 'Yumurtalık', 'Yüreğir', //
  ],
  'Gaziantep': <String>[
    'Araban', 'İslahiye', 'Karkamış', 'Nizip', 'Nurdağı', 'Oğuzeli',
    'Şahinbey', 'Şehitkamil', 'Yavuzeli', //
  ],
  'Kayseri': <String>[
    'Akkışla', 'Bünyan', 'Develi', 'Felahiye', 'Hacılar', 'İncesu',
    'Kocasinan', 'Melikgazi', 'Özvatan', 'Pınarbaşı', 'Sarıoğlan', 'Sarız',
    'Talas', 'Tomarza', 'Yahyalı', 'Yeşilhisar', //
  ],
};

/// Label of the whole-country choice.
const String kAllTurkeyLabel = 'Tüm Türkiye';

/// Districts of a city ([] when unknown or null).
List<String> districtsOf(String? city) =>
    kDistrictsByCity[city] ?? const <String>[];

/// The region a city belongs to; null for an unknown city.
TurkeyRegion? regionOfCity(String? city) {
  if (city == null) return null;
  for (final TurkeyRegion r in kTurkeyRegions) {
    if (r.cities.contains(city)) return r;
  }
  return null;
}

bool isKnownCity(String? city) => city != null && kTurkeyCities.contains(city);

/// Lower-cases with Turkish dotted/dotless i so "İzmir" matches "izmir" and
/// "ISPARTA" matches "ısparta" (`toLowerCase` alone turns I into i).
String trLower(String s) =>
    s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

/// Cities whose name starts with, then contains, the typed text.
/// Empty input returns every city in [kTurkeyCities] order.
List<String> searchCities(String query) {
  final String q = trLower(query.trim());
  if (q.isEmpty) return kTurkeyCities;
  final List<String> starts = <String>[];
  final List<String> contains = <String>[];
  for (final String c in kTurkeyCities) {
    final String l = trLower(c);
    if (l.startsWith(q)) {
      starts.add(c);
    } else if (l.contains(q)) {
      contains.add(c);
    }
  }
  return <String>[...starts, ...contains];
}

/// The area a search or a profile points at. `city == null` means all of
/// Türkiye; a district without a known city is dropped.
class Area {
  const Area({this.city, this.district})
      : assert(district == null || city != null, 'a district needs its city');
  const Area.all() : this();

  final String? city;
  final String? district;

  bool get isAll => city == null || city!.isEmpty;

  /// "Tüm Türkiye" · "İzmir" · "İstanbul · Kadıköy".
  String get label => isAll
      ? kAllTurkeyLabel
      : (district ?? '').isEmpty
          ? city!
          : '$city · $district';

  /// Shorter form for pills: the district when known, else the city.
  String get shortLabel =>
      isAll ? kAllTurkeyLabel : ((district ?? '').isEmpty ? city! : district!);

  @override
  bool operator ==(Object other) =>
      other is Area && other.city == city && other.district == district;

  @override
  int get hashCode => Object.hash(city, district);
}
