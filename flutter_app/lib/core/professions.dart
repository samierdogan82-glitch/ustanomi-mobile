import 'package:material_ui/material_ui.dart';

/// Every profession on Ustanomi, grouped like the server does: the cluster
/// codes are the `live_work_streams.cluster_code` ENUM and what
/// `talent_posts.cluster_code` / `search_marketplace.php?cluster=` use.
///
/// Three levels: cluster (Ev) → profession (Elektrik) → service (Sigorta
/// panosu). The server filters on cluster and profession
/// (`pro_social_profiles.profession_title`); a service is a text match on the
/// post title/description (`service=`), so the labels below are what pros
/// type and customers search for.
class ProfessionCluster {
  const ProfessionCluster(this.code, this.label, this.professions,
      {this.icon = Icons.handyman_rounded, this.hue = 210, this.tagline = ''});
  final String code;
  final String label;
  final List<String> professions;

  /// Explore card icon and accent hue (0..360, HSL) so each cluster has a
  /// recognisable colour everywhere it appears.
  final IconData icon;
  final int hue;

  /// One line under the card title ("Özel mobilya, tadilat, klima").
  final String tagline;

  Color color({double saturation = 0.55, double lightness = 0.52}) =>
      HSLColor.fromAHSL(1, hue.toDouble(), saturation, lightness).toColor();
}

const List<String> kPilotProfessions = <String>[
  'Özel Mobilya & İç Mimari',
  'Tadilat & Dekorasyon',
  'Klima & İklimlendirme',
  'Oto Detailing & Kaplama',
];

const List<ProfessionCluster> kProfessionClusters = <ProfessionCluster>[
  ProfessionCluster(
    'HOME_TECH',
    'Ev',
    <String>[
      'Özel Mobilya & İç Mimari',
      'Tadilat & Dekorasyon',
      'Klima & İklimlendirme',
      'Elektrik',
      'Tesisat',
      'Boya & Badana',
      'Mobilya Montaj',
      'Genel Tadilat',
      'Temizlik',
      'Bahçe & Peyzaj',
    ],
    icon: Icons.home_repair_service_rounded,
    hue: 28,
    tagline: 'Özel mobilya, tadilat, klima',
  ),
  ProfessionCluster(
    'AUTO_LOGISTICS',
    'Oto & Lojistik',
    <String>[
      'Oto Detailing & Kaplama',
      'Oto Servis',
      'Oto Elektrik',
      'Lastik & Jant',
      'Nakliyat',
      'Kurye',
    ],
    icon: Icons.local_shipping_rounded,
    hue: 205,
    tagline: 'Detailing, kaplama, araç bakımı',
  ),
  ProfessionCluster(
    'DIGITAL_AI',
    'Dijital',
    <String>[
      'Yazılım & Web',
      'Grafik Tasarım',
      'Sosyal Medya',
      'Video Kurgu & Animasyon',
      'Bilgisayar & Telefon Servisi',
    ],
    icon: Icons.devices_rounded,
    hue: 262,
    tagline: 'Yazılım, tasarım, teknik servis',
  ),
  ProfessionCluster(
    'EVENTS_MEDIA',
    'Etkinlik',
    <String>[
      'Fotoğraf & Video',
      'Organizasyon',
      'Müzik & DJ',
      'İkram & Catering',
    ],
    icon: Icons.celebration_rounded,
    hue: 340,
    tagline: 'Düğün, çekim, organizasyon',
  ),
  ProfessionCluster(
    'ARTS_CREATIVE',
    'Sanat & Yaratıcılık',
    <String>[
      'Resim & İllüstrasyon',
      'Müzik & Enstrüman Dersi',
      'El Sanatları',
      'Dans & Tiyatro',
      'Yazarlık & Çeviri',
      'Seslendirme & Dublaj',
    ],
    icon: Icons.palette_rounded,
    hue: 300,
    tagline: 'Resim, müzik, sahne, kalem',
  ),
  ProfessionCluster(
    'PERSONAL_WELLNESS',
    'Kişisel',
    <String>[
      'Kuaför & Berber',
      'Güzellik & Bakım',
      'Spor Eğitmeni',
      'Diyetisyen',
      'Masaj & Terapi',
      'Evcil Hayvan Bakımı',
    ],
    icon: Icons.spa_rounded,
    hue: 150,
    tagline: 'Bakım, spor, beslenme',
  ),
  ProfessionCluster(
    'EDUCATION_CONSULT',
    'Eğitim & Danışmanlık',
    <String>[
      'Özel Ders',
      'Dil Eğitimi',
      'Psikolojik Danışmanlık',
      'Kariyer & Koçluk',
      'Muhasebe',
      'Hukuki Danışmanlık',
    ],
    icon: Icons.school_rounded,
    hue: 190,
    tagline: 'Ders, dil, danışmanlık',
  ),
];

/// Services (alt hizmetler) under each profession: the chips Explore shows
/// once a profession is picked, and what the request form suggests.
const Map<String, List<String>> kProfessionServices = <String, List<String>>{
  'Özel Mobilya & İç Mimari': <String>[
    'Özel ölçü mutfak',
    'İç mimari proje',
    '3B tasarım',
    'Gömme gardırop',
    'TV ünitesi',
  ],
  'Tadilat & Dekorasyon': <String>[
    'Salon boyası',
    'Banyo yenileme',
    'Alçı tamiri',
    'Dekoratif sıva',
    'Anahtar teslim tadilat',
  ],
  'Klima & İklimlendirme': <String>[
    'Klima montajı',
    'Kombi bakımı',
    'Isı pompası',
    'VRF sistemleri',
    'Havalandırma',
  ],
  'Oto Detailing & Kaplama': <String>[
    'Seramik kaplama',
    'PPF kaplama',
    'Cam filmi',
    'Detaylı temizlik',
    'Pasta cila',
  ],
  'Elektrik': <String>[
    'Priz & anahtar',
    'Sigorta panosu',
    'Avize & aydınlatma',
    'Kablo çekimi',
    'Arıza tespiti',
    'Topraklama',
  ],
  'Tesisat': <String>[
    'Su kaçağı tespiti',
    'Tıkanıklık açma',
    'Batarya & musluk',
    'Petek & kalorifer',
    'Gider & lavabo',
    'Tesisat yenileme',
  ],
  'Boya & Badana': <String>[
    'İç cephe boya',
    'Dış cephe boya',
    'Alçı & sıva',
    'Duvar kağıdı',
    'Dekoratif boya',
    'Tavan boyası',
  ],
  'Mobilya Montaj': <String>[
    'Mutfak dolabı montajı',
    'Gardırop montajı',
    'TV ünitesi & raf',
    'Mobilya tamiri',
    'Kapı & kilit',
    'Perde & korniş',
  ],
  'Genel Tadilat': <String>[
    'Banyo tadilatı',
    'Mutfak tadilatı',
    'Fayans & seramik',
    'Parke & laminat',
    'Alçıpan & asma tavan',
    'Komple tadilat',
  ],
  'Temizlik': <String>[
    'Ev temizliği',
    'Ofis temizliği',
    'İnşaat sonrası temizlik',
    'Koltuk & halı yıkama',
    'Cam temizliği',
    'Dezenfeksiyon',
  ],
  'Bahçe & Peyzaj': <String>[
    'Çim biçme',
    'Ağaç budama',
    'Peyzaj tasarımı',
    'Sulama sistemi',
    'Çit & pergola',
    'Balkon bahçesi',
  ],
  'Oto Servis': <String>[
    'Periyodik bakım',
    'Fren & balata',
    'Motor arızası',
    'Egzoz & şanzıman',
    'Klima gazı',
    'Oto ekspertiz',
  ],
  'Oto Elektrik': <String>[
    'Akü & şarj',
    'Marş dinamosu',
    'Far & aydınlatma',
    'Alarm & merkezi kilit',
    'Arıza tespiti (OBD)',
    'Kablo tesisatı',
  ],
  'Lastik & Jant': <String>[
    'Lastik değişimi',
    'Rot balans',
    'Jant düzeltme',
    'Lastik tamiri',
    'Mobil lastik servisi',
    'Lastik oteli',
  ],
  'Nakliyat': <String>[
    'Evden eve nakliyat',
    'Ofis taşıma',
    'Parça eşya taşıma',
    'Asansörlü taşıma',
    'Eşya depolama',
    'Piyano & kasa taşıma',
  ],
  'Kurye': <String>[
    'Moto kurye',
    'Aynı gün teslimat',
    'Evrak kuryesi',
    'Market & yemek teslimat',
    'Şehirler arası kargo',
    'Toplu dağıtım',
  ],
  'Yazılım & Web': <String>[
    'Web sitesi',
    'Mobil uygulama',
    'E-ticaret kurulumu',
    'WordPress',
    'Hata düzeltme',
    'API & entegrasyon',
  ],
  'Grafik Tasarım': <String>[
    'Logo tasarımı',
    'Kurumsal kimlik',
    'Sosyal medya görselleri',
    'Ambalaj tasarımı',
    'Afiş & broşür',
    'Arayüz tasarımı',
  ],
  'Sosyal Medya': <String>[
    'Hesap yönetimi',
    'İçerik üretimi',
    'Reklam yönetimi',
    'Video düzenleme',
    'Influencer kampanyası',
    'Topluluk yönetimi',
  ],
  'Video Kurgu & Animasyon': <String>[
    'Video kurgu',
    'Motion graphics',
    'Tanıtım videosu',
    'Altyazı & renk düzenleme',
    '2D animasyon',
    'Kısa video (reels) kurgusu',
  ],
  'Bilgisayar & Telefon Servisi': <String>[
    'Ekran değişimi',
    'Batarya değişimi',
    'Format & kurulum',
    'Veri kurtarma',
    'Donanım yükseltme',
    'Virüs temizliği',
  ],
  'Fotoğraf & Video': <String>[
    'Düğün çekimi',
    'Ürün fotoğrafı',
    'Drone çekimi',
    'Kurumsal video',
    'Doğum günü çekimi',
    'Fotoğraf düzenleme',
  ],
  'Organizasyon': <String>[
    'Düğün organizasyonu',
    'Doğum günü',
    'Kurumsal etkinlik',
    'Kına & nişan',
    'Sahne & ses sistemi',
    'Dekorasyon',
  ],
  'Müzik & DJ': <String>[
    'Düğün DJ',
    'Canlı müzik',
    'Ses sistemi kiralama',
    'Parti DJ',
    'Orkestra',
    'Karaoke',
  ],
  'İkram & Catering': <String>[
    'Düğün ikramı',
    'Kurumsal catering',
    'Kokteyl & kanepe',
    'Pasta & tatlı',
    'Kahvaltı organizasyonu',
    'Yemek servisi',
  ],
  'Resim & İllüstrasyon': <String>[
    'Portre siparişi',
    'Duvar resmi & mural',
    'Kitap illüstrasyonu',
    'Dijital çizim',
    'Resim dersi',
    'Karikatür',
  ],
  'Müzik & Enstrüman Dersi': <String>[
    'Gitar dersi',
    'Piyano dersi',
    'Şan & vokal',
    'Bağlama dersi',
    'Keman dersi',
    'Müzik prodüksiyonu',
  ],
  'El Sanatları': <String>[
    'Seramik & çömlek',
    'Ahşap oyma',
    'Takı tasarımı',
    'Örgü & dikiş',
    'Makrome & dokuma',
    'Mum & sabun',
  ],
  'Dans & Tiyatro': <String>[
    'Düğün dansı',
    'Bale & modern dans',
    'Halk oyunları',
    'Oyunculuk dersi',
    'Çocuk tiyatrosu',
    'Diksiyon',
  ],
  'Yazarlık & Çeviri': <String>[
    'Metin yazarlığı',
    'Çeviri',
    'Redaksiyon & editörlük',
    'Senaryo',
    'Akademik yazım desteği',
    'Blog & içerik',
  ],
  'Seslendirme & Dublaj': <String>[
    'Reklam seslendirme',
    'Sesli kitap',
    'Dublaj',
    'Santral & IVR sesi',
    'Podcast kurgusu',
    'Jingle',
  ],
  'Kuaför & Berber': <String>[
    'Saç kesimi',
    'Saç boyama',
    'Gelin saçı',
    'Sakal & tıraş',
    'Keratin & bakım',
    'Evde kuaför',
  ],
  'Güzellik & Bakım': <String>[
    'Cilt bakımı',
    'Manikür & pedikür',
    'Kalıcı makyaj',
    'Lazer epilasyon',
    'Kaş & kirpik',
    'Gelin makyajı',
  ],
  'Spor Eğitmeni': <String>[
    'Kişisel antrenman',
    'Pilates',
    'Yoga',
    'Fitness programı',
    'Yüzme dersi',
    'Boks & kickboks',
  ],
  'Diyetisyen': <String>[
    'Kilo verme programı',
    'Sporcu beslenmesi',
    'Hamilelik beslenmesi',
    'Çocuk beslenmesi',
    'Online diyet takibi',
    'Hastalık diyeti',
  ],
  'Masaj & Terapi': <String>[
    'Klasik masaj',
    'Medikal masaj',
    'Spor masajı',
    'Refleksoloji',
    'Fizyoterapi desteği',
    'Evde masaj',
  ],
  'Evcil Hayvan Bakımı': <String>[
    'Köpek gezdirme',
    'Pet kuaför',
    'Evde pet bakımı',
    'Pet pansiyon',
    'Köpek eğitimi',
    'Kedi bakımı',
  ],
  'Özel Ders': <String>[
    'Matematik',
    'LGS hazırlık',
    'YKS hazırlık',
    'Fen bilimleri',
    'İlkokul desteği',
    'Kodlama dersi',
  ],
  'Dil Eğitimi': <String>[
    'İngilizce',
    'Almanca',
    'IELTS & TOEFL',
    'Konuşma pratiği',
    'İş İngilizcesi',
    'Yabancılar için Türkçe',
  ],
  'Psikolojik Danışmanlık': <String>[
    'Bireysel danışmanlık',
    'Çift & aile',
    'Çocuk & ergen',
    'Online görüşme',
    'Sınav kaygısı',
    'Kurumsal eğitim',
  ],
  'Kariyer & Koçluk': <String>[
    'CV & mülakat',
    'Kariyer planı',
    'Yaşam koçluğu',
    'Girişimcilik mentorluğu',
    'Yurt dışı eğitim danışmanlığı',
    'Sunum & konuşma',
  ],
  'Muhasebe': <String>[
    'Şirket kuruluşu',
    'Beyanname',
    'Ön muhasebe',
    'Bordro',
    'e-Fatura geçişi',
    'Vergi danışmanlığı',
  ],
  'Hukuki Danışmanlık': <String>[
    'Sözleşme inceleme',
    'İş hukuku',
    'Kira uyuşmazlığı',
    'Tüketici hakları',
    'Şirketler hukuku',
    'Marka & patent',
  ],
};

/// (profession, service) pairs the Explore "Popüler hizmetler" strip shows.
const List<(String, String)> kPopularServices = <(String, String)>[
  ('Özel Mobilya & İç Mimari', 'Özel ölçü mutfak'),
  ('Tadilat & Dekorasyon', 'Salon boyası'),
  ('Klima & İklimlendirme', 'Klima montajı'),
  ('Oto Detailing & Kaplama', 'Seramik kaplama'),
  ('Özel Mobilya & İç Mimari', 'İç mimari proje'),
  ('Tadilat & Dekorasyon', 'Banyo yenileme'),
  ('Klima & İklimlendirme', 'Kombi bakımı'),
  ('Oto Detailing & Kaplama', 'PPF kaplama'),
  ('Özel Mobilya & İç Mimari', '3B tasarım'),
  ('Tadilat & Dekorasyon', 'Alçı tamiri'),
  ('Klima & İklimlendirme', 'Isı pompası'),
  ('Oto Detailing & Kaplama', 'Cam filmi'),
];

/// Codes the app used before the clusters matched the server; old posts may
/// still carry them.
const Map<String, String> _legacyClusterCodes = <String, String>{
  'RENOVATION': 'HOME_TECH',
  'HOME_SERVICES': 'HOME_TECH',
};

/// Every profession, in cluster order (request form, upload, profile title).
final List<String> kAllProfessions = <String>[
  for (final ProfessionCluster c in kProfessionClusters) ...c.professions,
];

/// Legacy or alias profession titles mapped to their canonical catalog name.
/// Mirrors includes/service-areas.php SERVICE_ALIASES (Mobilya Montaj stays distinct).
const Map<String, String> kLegacyProfessionAliases = <String, String>{
  'Klima & Kombi': 'Klima & İklimlendirme',
  'Mobilya': 'Özel Mobilya & İç Mimari',
  'Mobilya ustası': 'Özel Mobilya & İç Mimari',
  'İç mimar': 'Özel Mobilya & İç Mimari',
  'Genel Tadilat': 'Tadilat & Dekorasyon',
  'Boya & Badana': 'Tadilat & Dekorasyon',
  'Boyacı': 'Tadilat & Dekorasyon',
  'Klima teknisyeni': 'Klima & İklimlendirme',
  'Klimacı': 'Klima & İklimlendirme',
  'Oto Detailing': 'Oto Detailing & Kaplama',
  'PPF Kaplama': 'Oto Detailing & Kaplama',
  'Elektrikçi': 'Elektrik',
  'Tesisatçı': 'Tesisat',
};

/// Canonical profession title (resolving HTML entity escapes and aliases).
String canonicalProfession(String title) {
  final String clean = title.trim().replaceAll('&amp;', '&');
  return kLegacyProfessionAliases[clean] ?? clean;
}

/// True when [title] matches a canonical catalog profession (directly or via alias).
bool isKnownProfession(String title) =>
    kAllProfessions.contains(canonicalProfession(title));

/// Cluster code of a profession; unknown ones fall back to `HOME_TECH`, the
/// server's default.
String clusterOfProfession(String profession) {
  final String canonical = canonicalProfession(profession);
  for (final ProfessionCluster c in kProfessionClusters) {
    if (c.professions.contains(profession) ||
        c.professions.contains(canonical)) {
      return c.code;
    }
  }
  return 'HOME_TECH';
}

/// Label for a cluster code ('' when unknown).
String professionClusterLabel(String code) {
  final ProfessionCluster? c = clusterByCode(code);
  return c?.label ?? '';
}

/// The cluster behind a code (legacy codes resolved); null when unknown.
ProfessionCluster? clusterByCode(String code) {
  final String normalized = _legacyClusterCodes[code] ?? code;
  for (final ProfessionCluster c in kProfessionClusters) {
    if (c.code == normalized) return c;
  }
  return null;
}

/// Professions of a cluster code; empty when unknown.
List<String> professionsOfCluster(String? code) => code == null
    ? const <String>[]
    : clusterByCode(code)?.professions ?? const <String>[];

/// Services under a profession; empty when the profession is unknown.
List<String> servicesOf(String? profession) {
  if (profession == null) return const <String>[];
  return kProfessionServices[profession] ??
      kProfessionServices[canonicalProfession(profession)] ??
      const <String>[];
}
