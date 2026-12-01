/// Every profession on Ustanomi, grouped like the server does: the cluster
/// codes are the `live_work_streams.cluster_code` ENUM and what
/// `talent_posts.cluster_code` / `search_marketplace.php?cluster=` use.
class ProfessionCluster {
  const ProfessionCluster(this.code, this.label, this.professions);
  final String code;
  final String label;
  final List<String> professions;
}

const List<ProfessionCluster> kProfessionClusters = <ProfessionCluster>[
  ProfessionCluster('HOME_TECH', 'Ev', <String>[
    'Elektrik',
    'Tesisat',
    'Klima & Kombi',
    'Boya & Badana',
    'Mobilya Montaj',
    'Genel Tadilat',
    'Temizlik',
    'Bahçe & Peyzaj',
  ]),
  ProfessionCluster('AUTO_LOGISTICS', 'Oto & Lojistik', <String>[
    'Oto Servis',
    'Oto Elektrik',
    'Lastik & Jant',
    'Nakliyat',
    'Kurye',
  ]),
  ProfessionCluster('DIGITAL_AI', 'Dijital', <String>[
    'Yazılım & Web',
    'Grafik Tasarım',
    'Sosyal Medya',
    'Bilgisayar & Telefon Servisi',
  ]),
  ProfessionCluster('EVENTS_MEDIA', 'Etkinlik', <String>[
    'Fotoğraf & Video',
    'Organizasyon',
    'Müzik & DJ',
    'İkram & Catering',
  ]),
  ProfessionCluster('PERSONAL_WELLNESS', 'Kişisel', <String>[
    'Kuaför & Berber',
    'Güzellik & Bakım',
    'Spor Eğitmeni',
    'Diyetisyen',
    'Evcil Hayvan Bakımı',
  ]),
  ProfessionCluster('EDUCATION_CONSULT', 'Eğitim & Danışmanlık', <String>[
    'Özel Ders',
    'Dil Eğitimi',
    'Muhasebe',
    'Hukuki Danışmanlık',
  ]),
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

/// Cluster code of a profession; unknown ones fall back to `HOME_TECH`, the
/// server's default.
String clusterOfProfession(String profession) {
  for (final ProfessionCluster c in kProfessionClusters) {
    if (c.professions.contains(profession)) return c.code;
  }
  return 'HOME_TECH';
}

/// Label for a cluster code ('' when unknown).
String professionClusterLabel(String code) {
  final String normalized = _legacyClusterCodes[code] ?? code;
  for (final ProfessionCluster c in kProfessionClusters) {
    if (c.code == normalized) return c.label;
  }
  return '';
}
