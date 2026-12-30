// Generates the 5 store screenshots directly from the real dark-theme Flutter
// screens for Android (1080x1920), iOS 6.7" (1290x2796), and iOS 6.9" (1320x2868).
//
// Run from flutter_app/:
//   flutter test tool/store/gen_store_screenshots.dart
//
// Output (RGBA PNG -> convert to RGB PNG via Pillow if needed):
//   ../store-assets/screenshots/android/01_kesfet.png .. 05_profil.png
//   ../store-assets/screenshots/ios-6.7/01_kesfet.png .. 05_profil.png
//   ../store-assets/screenshots/ios-6.9/01_kesfet.png .. 05_profil.png
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/ustanomi_domain.dart' show MarketplaceItem;
import 'package:ustanomi_flutter/app/app.dart'
    show kAppLocale, kLocalizationsDelegates, kSupportedLocales;
import 'package:ustanomi_flutter/app/floating_nav.dart';
import 'package:ustanomi_flutter/app/theme.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/explore/explore_screen.dart';
import 'package:ustanomi_flutter/features/explore/marketplace_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_models.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_screen.dart';
import 'package:ustanomi_flutter/features/messages/inbox_screen.dart';
import 'package:ustanomi_flutter/features/messages/messages_models.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/requests_screen.dart';
import 'package:ustanomi_flutter/features/reviews/review_models.dart';
import 'package:ustanomi_flutter/features/reviews/reviews_repository.dart';
import 'package:ustanomi_flutter/features/social/pro_details.dart';
import 'package:ustanomi_flutter/features/social/pro_profile_screen.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';
import 'package:ustanomi_flutter/features/stories/stories_models.dart';
import 'package:ustanomi_flutter/features/stories/stories_repository.dart';

const String _fontDir = r'C:\src\flutter\bin\cache\artifacts\material_fonts';
const String _outRoot = '../store-assets/screenshots';

// ---------------------------------------------------------------------------
// Offline procedural artwork so every cover/thumbnail renders cleanly.
// ---------------------------------------------------------------------------
final Map<String, Uint8List> _pngCache = <String, Uint8List>{};

Future<Uint8List> _makeArtPng(String seed) async {
  if (_pngCache.containsKey(seed)) return _pngCache[seed]!;
  final int h = seed.hashCode.abs();
  final List<List<Color>> palettes = <List<Color>>[
    <Color>[const Color(0xFF4A3116), const Color(0xFF1F1810)],
    <Color>[const Color(0xFF2B241B), const Color(0xFF5A3C18)],
    <Color>[const Color(0xFF1F2B30), const Color(0xFF16130F)],
    <Color>[const Color(0xFF3D2A1C), const Color(0xFF191410)],
    <Color>[const Color(0xFF332618), const Color(0xFF6B471A)],
  ];
  final List<Color> p = palettes[h % palettes.length];
  const double w = 360;
  const double ht = 480;
  final ui.PictureRecorder rec = ui.PictureRecorder();
  final Canvas canvas = Canvas(rec, const Rect.fromLTWH(0, 0, w, ht));
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, w, ht),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(w, ht),
        p,
      ),
  );
  // Subtle warm architectural glow & geometric lines matching Ustanomi dark tone.
  final Paint glow = Paint()
    ..color = const Color(0xFFF9B84A).withValues(alpha: 0.16)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 48);
  canvas.drawCircle(
    Offset(80 + (h % 200).toDouble(), 110 + ((h >> 3) % 180).toDouble()),
    110,
    glow,
  );
  final Paint line = Paint()
    ..color = const Color(0xFFF7F2EA).withValues(alpha: 0.08)
    ..strokeWidth = 2;
  for (int i = 0; i < 6; i++) {
    final double y = 60.0 + i * 70 + (h % 18);
    canvas.drawLine(Offset(-20, y), Offset(w + 20, y - 36), line);
  }
  final Paint accent = Paint()
    ..color = const Color(0xFFF9A826).withValues(alpha: 0.28)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;
  final math.Random rng = math.Random(h);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(
        28 + rng.nextInt(40).toDouble(),
        70 + rng.nextInt(60).toDouble(),
        180 + rng.nextInt(60).toDouble(),
        220 + rng.nextInt(60).toDouble(),
      ),
      const Radius.circular(24),
    ),
    accent,
  );
  final ui.Picture pic = rec.endRecording();
  final ui.Image img = await pic.toImage(w.toInt(), ht.toInt());
  final ByteData? bd = await img.toByteData(format: ui.ImageByteFormat.png);
  final Uint8List bytes = bd!.buffer.asUint8List();
  _pngCache[seed] = bytes;
  return bytes;
}

class _OfflineArtOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 5);
  @override
  int? maxConnectionsPerHost;
  @override
  String? userAgent;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeHttpRequest(url);
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpRequest(url);
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpRequest implements HttpClientRequest {
  _FakeHttpRequest(this.uri);
  @override
  final Uri uri;
  @override
  final HttpHeaders headers = _FakeHttpHeaders();
  @override
  Future<HttpClientResponse> close() async {
    final Uint8List bytes = await _makeArtPng(uri.toString());
    return _FakeHttpResponse(bytes);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpResponse extends Stream<List<int>> implements HttpClientResponse {
  _FakeHttpResponse(this._bytes);
  final Uint8List _bytes;
  @override
  int get statusCode => 200;
  @override
  int get contentLength => _bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.value(_bytes).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

// ---------------------------------------------------------------------------
// Deterministic Konya pilot data (4 verticals, zero gifts/tenders/store/cart).
// ---------------------------------------------------------------------------
const AuthUser _demoUser = AuthUser(
  id: 1,
  displayName: 'Sami Y.',
  role: 'CUSTOMER',
  city: 'Konya',
  district: 'Selçuklu',
);

class _StaticAuth extends AuthController {
  @override
  AuthState build() => const AuthState(step: OtpStep.verified, user: _demoUser);
}

class _StaticExploreSearch extends ExploreSearch {
  @override
  MarketplaceSearch build() => const MarketplaceSearch(city: 'Konya');
}

class _StaticLeads extends LeadsController {
  @override
  Future<List<Lead>> build() async => <Lead>[
        Lead(
          leadId: 101,
          serviceTitle: 'Özel ölçü TV ünitesi ve kitaplık',
          category: 'Özel Mobilya & İç Mimari',
          city: 'Konya',
          district: 'Selçuklu',
          serviceLocation: 'CUSTOMER',
          visitKind: 'SURVEY',
          slotStart: DateTime.utc(2026, 12, 22, 7, 0).millisecondsSinceEpoch ~/ 1000,
          slotEnd: DateTime.utc(2026, 12, 22, 10, 0).millisecondsSinceEpoch ~/ 1000,
          budgetKurus: 2850000,
          details: 'Meşe kaplama, gizli kablo kanalı, 320 cm genişlik.',
          urgency: 'Normal',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 1,
          offersCount: 4,
        ),
        Lead(
          leadId: 102,
          serviceTitle: 'Seramik kaplama ve iç detaylı temizlik',
          category: 'Oto Detailing & Kaplama',
          city: 'Konya',
          district: 'Karatay',
          serviceLocation: 'WORKSHOP',
          visitKind: 'START',
          slotStart: DateTime.utc(2026, 12, 23, 6, 30).millisecondsSinceEpoch ~/ 1000,
          slotEnd: DateTime.utc(2026, 12, 24, 15, 0).millisecondsSinceEpoch ~/ 1000,
          budgetKurus: 1450000,
          details: 'Sedan araç için iki kat seramik ve cam filmi uygulaması.',
          urgency: 'Normal',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 1,
          offersCount: 3,
        ),
        const Lead(
          leadId: 103,
          serviceTitle: 'Salon ve koridor boya, alçı tamiri',
          category: 'Tadilat & Dekorasyon',
          city: 'Konya',
          district: 'Meram',
          serviceLocation: 'CUSTOMER',
          visitKind: 'SURVEY',
          budgetKurus: 1900000,
          details: '110 m² daire, tavan dahil ipek mat boya yenileme.',
          urgency: 'Bu hafta',
          state: 'OPEN_FOR_OFFERS',
          ownerCustomerId: 1,
          offersCount: 5,
        ),
      ];
}

class _StaticJobs extends JobsController {
  @override
  Future<List<EscrowJob>> build() async => <EscrowJob>[
        EscrowJob(
          id: 201,
          requestCode: 'JOB-201',
          customerId: 1,
          masterId: 11,
          category: 'Özel Mobilya & İç Mimari',
          city: 'Konya',
          district: 'Selçuklu',
          serviceLocation: 'CUSTOMER',
          visitKind: 'START',
          title: 'Gömme gardırop ve vestiyer imalatı',
          description: 'Lake kapak, frenli ray sistemi, yerinde montaj dahil.',
          amountKurus: 3250000,
          escrowStatus: 'WORK_IN_PROGRESS',
          proName: 'Murat Özkan',
          proHandle: 'murat.mobilya',
          customerName: 'Sami Y.',
          createdAt: DateTime(2026, 12, 16, 10, 0),
          workDoneAt: DateTime(2026, 12, 19, 14, 0),
          visit: PaidVisit(at: DateTime(2026, 12, 18, 9, 30)),
        ),
        EscrowJob(
          id: 202,
          requestCode: 'JOB-202',
          customerId: 1,
          masterId: 12,
          category: 'Klima & İklimlendirme',
          city: 'Konya',
          district: 'Meram',
          serviceLocation: 'CUSTOMER',
          visitKind: 'START',
          title: 'Salon inverter klima montajı',
          description: '18.000 BTU duvar tipi montaj ve vakumlama testi.',
          amountKurus: 650000,
          escrowStatus: 'FUNDS_HELD_IN_POOL',
          proName: 'Emre Arslan',
          proHandle: 'emre.iklimlendirme',
          customerName: 'Sami Y.',
          createdAt: DateTime(2026, 12, 18, 11, 15),
          visit: PaidVisit(at: DateTime(2026, 12, 21, 10, 0)),
        ),
      ];
}

class _StaticMyReviews extends MyReviewsController {
  @override
  Future<Map<int, JobReview>> build() async => const <int, JobReview>{};
}

const List<MarketplaceItem> _konyaItems = <MarketplaceItem>[
  MarketplaceItem(
    id: 'k1',
    coverUrl: 'https://art.ustanomi.local/mobilya',
    title: 'Özel ölçü mutfak ve gardırop',
    proName: 'Murat Özkan',
    handle: 'murat.mobilya',
    category: 'Özel Mobilya & İç Mimari',
    city: 'Konya',
    district: 'Selçuklu',
    distanceKm: 0,
    priceKurus: 2850000,
    rating: 4.9,
    ratingCount: 64,
    urgencyCode: 'P3_NORMAL',
    workMode: 'ONSITE',
    scheduleState: 'OPEN_NOW',
    verifiedKyc: true,
    escrowEligible: true,
    corporateInvoice: true,
    warrantyMonths: 24,
    likesCount: 412,
    hiresCount: 58,
  ),
  MarketplaceItem(
    id: 'k2',
    coverUrl: 'https://art.ustanomi.local/oto',
    title: 'Seramik kaplama ve PPF koruma',
    proName: 'Deniz Yılmaz',
    handle: 'deniz.kaplama',
    category: 'Oto Detailing & Kaplama',
    city: 'Konya',
    district: 'Karatay',
    distanceKm: 0,
    priceKurus: 1450000,
    rating: 4.8,
    ratingCount: 42,
    urgencyCode: 'P3_NORMAL',
    workMode: 'WORKSHOP',
    scheduleState: 'OPEN_NOW',
    verifiedKyc: true,
    escrowEligible: true,
    corporateInvoice: true,
    warrantyMonths: 12,
    likesCount: 380,
    hiresCount: 47,
  ),
  MarketplaceItem(
    id: 'k3',
    coverUrl: 'https://art.ustanomi.local/tadilat',
    title: 'Anahtar teslim banyo ve salon tadilatı',
    proName: 'Ayşe Demir',
    handle: 'ayse.dekorasyon',
    category: 'Tadilat & Dekorasyon',
    city: 'Konya',
    district: 'Meram',
    distanceKm: 0,
    priceKurus: 1900000,
    rating: 4.8,
    ratingCount: 51,
    urgencyCode: 'P3_NORMAL',
    workMode: 'ONSITE',
    scheduleState: 'OPEN_NOW',
    verifiedKyc: true,
    escrowEligible: true,
    corporateInvoice: true,
    warrantyMonths: 12,
    likesCount: 295,
    hiresCount: 39,
  ),
  MarketplaceItem(
    id: 'k4',
    coverUrl: 'https://art.ustanomi.local/klima',
    title: 'İnverter klima montaj ve yıllık bakım',
    proName: 'Emre Arslan',
    handle: 'emre.iklimlendirme',
    category: 'Klima & İklimlendirme',
    city: 'Konya',
    district: 'Selçuklu',
    distanceKm: 0,
    priceKurus: 480000,
    rating: 4.7,
    ratingCount: 33,
    urgencyCode: 'P2_HIGH',
    workMode: 'ONSITE',
    scheduleState: 'OPEN_NOW',
    verifiedKyc: true,
    escrowEligible: true,
    corporateInvoice: false,
    warrantyMonths: 6,
    likesCount: 218,
    hiresCount: 62,
  ),
];

final List<StoryGroup> _konyaStories = <StoryGroup>[
  StoryGroup(
    proUserId: 11,
    handle: 'murat.mobilya',
    displayName: 'Murat Ö.',
    isVerified: true,
    isMe: false,
    stories: <StoryItem>[
      StoryItem(
        id: 1,
        isVideo: false,
        mediaUrl: 'https://art.ustanomi.local/story1',
        caption: 'Selçuklu mutfak montajı',
        duration: const Duration(seconds: 5),
        createdAt: DateTime(2026, 12, 19, 12, 0),
        expiresAt: DateTime(2026, 12, 20, 12, 0),
        seen: false,
      ),
    ],
  ),
  StoryGroup(
    proUserId: 12,
    handle: 'deniz.kaplama',
    displayName: 'Deniz Y.',
    isVerified: true,
    isMe: false,
    stories: <StoryItem>[
      StoryItem(
        id: 2,
        isVideo: false,
        mediaUrl: 'https://art.ustanomi.local/story2',
        caption: 'Karatay PPF uygulaması',
        duration: const Duration(seconds: 5),
        createdAt: DateTime(2026, 12, 19, 11, 0),
        expiresAt: DateTime(2026, 12, 20, 11, 0),
        seen: false,
      ),
    ],
  ),
  StoryGroup(
    proUserId: 13,
    handle: 'ayse.dekorasyon',
    displayName: 'Ayşe D.',
    isVerified: true,
    isMe: false,
    stories: <StoryItem>[
      StoryItem(
        id: 3,
        isVideo: false,
        mediaUrl: 'https://art.ustanomi.local/story3',
        caption: 'Meram salon yenileme',
        duration: const Duration(seconds: 5),
        createdAt: DateTime(2026, 12, 19, 10, 0),
        expiresAt: DateTime(2026, 12, 20, 10, 0),
        seen: true,
      ),
    ],
  ),
  StoryGroup(
    proUserId: 14,
    handle: 'emre.iklimlendirme',
    displayName: 'Emre A.',
    isVerified: true,
    isMe: false,
    stories: <StoryItem>[
      StoryItem(
        id: 4,
        isVideo: false,
        mediaUrl: 'https://art.ustanomi.local/story4',
        caption: 'Klima bakım günü',
        duration: const Duration(seconds: 5),
        createdAt: DateTime(2026, 12, 19, 9, 0),
        expiresAt: DateTime(2026, 12, 20, 9, 0),
        seen: true,
      ),
    ],
  ),
];

final List<ChatThread> _konyaThreads = <ChatThread>[
  ChatThread(
    threadCode: 'DM-1-11',
    other: const ChatPerson(
      userId: 11,
      name: 'Murat Özkan',
      handle: '@murat.mobilya',
      isPro: true,
      isVerified: true,
    ),
    lastMessage: 'Ölçüler için yarın 10:00 Selçuklu keşfi uygun mu?',
    lastAt: DateTime.now().subtract(const Duration(minutes: 12)),
    lastMine: false,
    unread: 2,
  ),
  ChatThread(
    threadCode: 'DM-1-12',
    other: const ChatPerson(
      userId: 12,
      name: 'Deniz Yılmaz',
      handle: '@deniz.kaplama',
      isPro: true,
      isVerified: true,
    ),
    lastMessage: 'İki kat seramik uygulama süresi 1,5 iş günü.',
    lastAt: DateTime.now().subtract(const Duration(hours: 2)),
    lastMine: false,
    unread: 1,
  ),
  ChatThread(
    threadCode: 'DM-1-13',
    other: const ChatPerson(
      userId: 13,
      name: 'Ayşe Demir',
      handle: '@ayse.dekorasyon',
      isPro: true,
      isVerified: true,
    ),
    lastMessage: 'Renk kartelasını keşifte birlikte seçeriz.',
    lastAt: DateTime.now().subtract(const Duration(hours: 6)),
    lastMine: true,
    unread: 0,
  ),
  ChatThread(
    threadCode: 'DM-1-14',
    other: const ChatPerson(
      userId: 14,
      name: 'Emre Arslan',
      handle: '@emre.iklimlendirme',
      isPro: true,
      isVerified: true,
    ),
    lastMessage: 'Montaj sonrası vakum ve kaçak kontrolü yapılıyor.',
    lastAt: DateTime.now().subtract(const Duration(days: 1)),
    lastMine: false,
    unread: 0,
  ),
];

const ProProfile _muratProfile = ProProfile(
  userId: 11,
  handle: 'murat.mobilya',
  displayName: 'Murat Özkan',
  professionTitle: 'Özel Mobilya & İç Mimari',
  city: 'Konya',
  isVerifiedPro: true,
  followersCount: 1280,
  postsCount: 6,
  likesTotal: 4620,
  isFollowing: false,
  isMe: false,
  ratingAvg: 4.9,
  ratingCount: 64,
  details: ProDetails(
    availabilityMode: 'AUTO',
    openHour: 9,
    closeHour: 19,
    openNow: true,
    priceMenu: <PriceItem>[
      PriceItem(
        title: 'Yerinde keşif ve 3B çizim',
        priceTl: 1500,
        pricingType: 'FIXED',
        durationLabel: '2 saat',
      ),
      PriceItem(
        title: 'Özel ölçü TV ünitesi',
        priceTl: 18500,
        pricingType: 'STARTING_FROM',
        durationLabel: '7 iş günü',
      ),
      PriceItem(
        title: 'Gömme gardırop imalatı',
        priceTl: 32000,
        pricingType: 'STARTING_FROM',
        durationLabel: '12 iş günü',
      ),
    ],
  ),
  posts: <FeedVideo>[
    FeedVideo(
      id: 'p1',
      videoUrl: '',
      posterUrl: 'https://art.ustanomi.local/p1',
      proName: 'Murat Özkan',
      handle: 'murat.mobilya',
      category: 'Özel Mobilya & İç Mimari',
      caption: 'Selçuklu — Lake mutfak ve ada tezgâh',
      city: 'Konya',
      rating: 4.9,
      likesCount: 412,
      viewsCount: 3820,
      verifiedKyc: true,
    ),
    FeedVideo(
      id: 'p2',
      videoUrl: '',
      posterUrl: 'https://art.ustanomi.local/p2',
      proName: 'Murat Özkan',
      handle: 'murat.mobilya',
      category: 'Özel Mobilya & İç Mimari',
      caption: 'Meram — Ceviz kaplama TV ünitesi',
      city: 'Konya',
      rating: 4.9,
      likesCount: 348,
      viewsCount: 2940,
      verifiedKyc: true,
    ),
    FeedVideo(
      id: 'p3',
      videoUrl: '',
      posterUrl: 'https://art.ustanomi.local/p3',
      proName: 'Murat Özkan',
      handle: 'murat.mobilya',
      category: 'Özel Mobilya & İç Mimari',
      caption: 'Karatay — Gömme gardırop ve aydınlatma',
      city: 'Konya',
      rating: 4.9,
      likesCount: 289,
      viewsCount: 2410,
      verifiedKyc: true,
    ),
  ],
);

final ProReviews _muratReviews = ProReviews(
  proUserId: 11,
  ratingAvg: 4.9,
  ratingCount: 64,
  reviews: <JobReview>[
    JobReview(
      id: 1,
      jobId: 201,
      reviewerUserId: 3,
      proUserId: 11,
      reviewerName: 'Selin K.',
      stars: 5,
      comment: 'Ölçü ve montaj kusursuzdu, söz verdiği günde teslim etti.',
      createdAt: DateTime.now().subtract(const Duration(days: 4)),
    ),
  ],
);

// ---------------------------------------------------------------------------
// Font loading from local Flutter SDK cache.
// ---------------------------------------------------------------------------
Future<void> _loadFonts() async {
  final FontLoader roboto = FontLoader('Roboto');
  for (final String f in <String>[
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
  ]) {
    final Uint8List bytes = File('$_fontDir\\$f').readAsBytesSync();
    roboto.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  }
  await roboto.load();

  final FontLoader icons = FontLoader('MaterialIcons');
  final Uint8List iconBytes =
      File('$_fontDir\\materialicons-regular.otf').readAsBytesSync();
  icons.addFont(Future<ByteData>.value(ByteData.sublistView(iconBytes)));
  await icons.load();

  // In flutter_test, some theme slots fall back to 'Ahem' or 'FlutterTest'.
  // Map both to real Roboto so buttons, chips, and app bar titles always render
  // crisp Turkish glyphs.
  for (final String alias in <String>['Ahem', 'FlutterTest']) {
    final FontLoader fallback = FontLoader(alias);
    for (final String f in <String>[
      'roboto-regular.ttf',
      'roboto-medium.ttf',
      'roboto-bold.ttf',
    ]) {
      final Uint8List bytes = File('$_fontDir\\$f').readAsBytesSync();
      fallback.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    }
    await fallback.load();
  }
}

// ---------------------------------------------------------------------------
// Screen wrapper with real Ustanomi dark theme & optional bottom nav bar.
// ---------------------------------------------------------------------------
const List<FloatingNavItem> _navTabs = <FloatingNavItem>[
  FloatingNavItem(
      icon: Icons.home_outlined, selectedIcon: Icons.home, label: 'Ana Sayfa'),
  FloatingNavItem(
      icon: Icons.search, selectedIcon: Icons.manage_search, label: 'Keşfet'),
  FloatingNavItem(
      icon: Icons.inbox_outlined,
      selectedIcon: Icons.inbox,
      label: kInboxTabLabel),
  FloatingNavItem(
      icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Profil'),
];

class _StoreSpec {
  const _StoreSpec(this.folder, this.logicalSize, this.dpr);
  final String folder;
  final Size logicalSize;
  final double dpr;
}

const List<_StoreSpec> _targets = <_StoreSpec>[
  _StoreSpec('android', Size(360, 640), 3.0), // 1080x1920
  _StoreSpec('ios-6.7', Size(430, 932), 3.0), // 1290x2796
  _StoreSpec('ios-6.9', Size(440, 956), 3.0), // 1320x2868
];

class _Shot {
  const _Shot(this.filename, this.navIndex, this.child);
  final String filename;
  final int? navIndex;
  final Widget child;
}

final List<_Shot> _shots = <_Shot>[
  const _Shot('01_kesfet.png', 1, ExploreScreen()),
  const _Shot('02_talepler.png', 2, RequestsScreen()),
  const _Shot('03_isler.png', null, JobsScreen()),
  const _Shot('04_mesajlar.png', 2, InboxScreen(inTab: true)),
  const _Shot('05_profil.png', 3, ProProfileScreen(handle: 'murat.mobilya')),
];

Widget _frame(_Shot shot, GlobalKey boundaryKey) {
  final ThemeData base = buildUstanomiTheme();
  final ThemeData dark = base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'Roboto'),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Roboto'),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(fontFamily: 'Roboto'),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle>(
          UstanomiType.labelL.copyWith(fontFamily: 'Roboto'),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: base.outlinedButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle>(
          UstanomiType.labelL.copyWith(fontFamily: 'Roboto'),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle>(
          UstanomiType.labelL.copyWith(fontFamily: 'Roboto'),
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      labelStyle: WidgetStateTextStyle.resolveWith(
        (Set<WidgetState> states) =>
            (base.chipTheme.labelStyle! as WidgetStateTextStyle)
                .resolve(states)
                .copyWith(fontFamily: 'Roboto'),
      ),
    ),
  );
  return RepaintBoundary(
    key: boundaryKey,
    child: ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(_StaticAuth.new),
        exploreSearchProvider.overrideWith(_StaticExploreSearch.new),
        exploreResultsProvider
            .overrideWith((Ref _) async => _konyaItems),
        storiesFeedProvider.overrideWith((Ref _) async => _konyaStories),
        leadsProvider.overrideWith(_StaticLeads.new),
        jobsProvider.overrideWith(_StaticJobs.new),
        myReviewsProvider.overrideWith(_StaticMyReviews.new),
        inboxProvider.overrideWith(
          (Ref _) async => (threads: _konyaThreads, totalUnread: 3),
        ),
        notificationsProvider.overrideWith(
          (Ref _) async => (items: <AppNotification>[], unread: 2),
        ),
        proProfileProvider('murat.mobilya')
            .overrideWith((Ref _) async => _muratProfile),
        proReviewsProvider(11).overrideWith((Ref _) async => _muratReviews),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: kAppLocale,
        supportedLocales: kSupportedLocales,
        localizationsDelegates: kLocalizationsDelegates,
        theme: dark,
        themeMode: ThemeMode.dark,
        home: shot.navIndex == null
            ? shot.child
            : Scaffold(
                backgroundColor: dark.scaffoldBackgroundColor,
                body: shot.child,
                bottomNavigationBar: FloatingNavBar(
                  items: _navTabs,
                  selectedIndex: shot.navIndex!,
                  onSelect: (_) {},
                  onAction: () {},
                ),
              ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    HttpOverrides.global = _OfflineArtOverrides();
    await _loadFonts();
    // Pre-warm procedural PNG thumbnails so the very first frame (android/01_kesfet.png)
    // decodes thumbnails cleanly without falling back to placeholder icons.
    for (final MarketplaceItem item in _konyaItems) {
      if (item.coverUrl != null) await _makeArtPng(item.coverUrl!);
    }
    for (final StoryGroup g in _konyaStories) {
      for (final StoryItem s in g.stories) {
        await _makeArtPng(s.mediaUrl);
      }
    }
    for (final FeedVideo p in _muratProfile.posts) {
      if (p.posterUrl != null) await _makeArtPng(p.posterUrl!);
    }
  });

  testWidgets('generate store screenshots from real Flutter screens',
      (WidgetTester tester) async {
    for (final _StoreSpec target in _targets) {
      tester.view.physicalSize = Size(
        target.logicalSize.width * target.dpr,
        target.logicalSize.height * target.dpr,
      );
      tester.view.devicePixelRatio = target.dpr;
      for (final _Shot shot in _shots) {
        final GlobalKey key = GlobalKey();
        await tester.pumpWidget(_frame(shot, key));
        // Allow async providers & procedural image streams to settle cleanly.
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 350));
          final BuildContext? ctx = key.currentContext;
          if (ctx == null || !ctx.mounted) return;
          if (shot.filename == '01_kesfet.png') {
            for (final MarketplaceItem item in _konyaItems) {
              if (item.coverUrl != null && ctx.mounted) {
                await precacheImage(NetworkImage(item.coverUrl!), ctx);
              }
            }
          }
          if (shot.filename == '05_profil.png') {
            for (final FeedVideo p in _muratProfile.posts) {
              if (p.posterUrl != null && ctx.mounted) {
                await precacheImage(NetworkImage(p.posterUrl!), ctx);
              }
            }
          }
        });
        for (int i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final RenderRepaintBoundary boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final ui.Image img =
              await boundary.toImage(pixelRatio: target.dpr);
          final ByteData? data =
              await img.toByteData(format: ui.ImageByteFormat.png);
          final File out = File('$_outRoot/${target.folder}/${shot.filename}');
          out.parent.createSync(recursive: true);
          out.writeAsBytesSync(data!.buffer.asUint8List());
          expect(img.width, (target.logicalSize.width * target.dpr).round(),
              reason: '${target.folder}/${shot.filename} width');
          expect(img.height, (target.logicalSize.height * target.dpr).round(),
              reason: '${target.folder}/${shot.filename} height');
          img.dispose();
        });
      }
    }
    tester.view.reset();
  });
}
