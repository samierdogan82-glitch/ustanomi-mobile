import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';
import '../../core/ustanomi_domain.dart';
import 'social_repository.dart' show kSocialPath;

/// A pro's working hours and price list: shown on their profile, edited on
/// "Çalışma saatleri ve fiyatlar". Server rules: includes/pro-details.php.

const String kProShowcasePath = String.fromEnvironment(
    'USTANOMI_PRO_SHOWCASE_PATH',
    defaultValue: '/api/pro_showcase.php');

const int kPriceMenuMax = 12;
const double kPriceMaxTl = 1000000;

const Map<String, String> kAvailabilityLabels = <String, String>{
  'AUTO': 'Saatlere göre',
  'OPEN': 'Şu an açık',
  'CLOSED': 'Şu an kapalı',
  'ON_DUTY_24_7': '7/24 hizmet'
};

const Map<String, String> kPricingTypeLabels = <String, String>{
  'FIXED': 'Sabit fiyat',
  'STARTING_FROM': 'Başlangıç fiyatı',
  'HOURLY': 'Saatlik'
};

class PriceItem {
  const PriceItem(
      {required this.title,
      required this.priceTl,
      this.pricingType = 'FIXED',
      this.durationLabel = ''});

  final String title;
  final double priceTl;
  final String pricingType;
  final String durationLabel;

  /// "350,00 ₺", "Başlangıç 350,00 ₺", "350,00 ₺ / saat".
  String get priceLabel {
    final String money =
        UstanomiDomain.formatMoneyFromKurus((priceTl * 100).round());
    return switch (pricingType) {
      'STARTING_FROM' => 'Başlangıç $money',
      'HOURLY' => '$money / saat',
      _ => money
    };
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'title': title,
        'priceTl': priceTl,
        'pricingType': pricingType,
        if (durationLabel.isNotEmpty) 'durationLabel': durationLabel
      };

  /// Null for a row that cannot be shown (no title or no usable price).
  static PriceItem? fromJson(Map<String, Object?> j) {
    final String title = '${j['title'] ?? ''}'.trim();
    final double price = double.tryParse('${j['priceTl'] ?? ''}') ?? 0;
    if (title.isEmpty || price <= 0) return null;
    final String type = '${j['pricingType'] ?? 'FIXED'}';
    return PriceItem(
        title: title,
        priceTl: price,
        pricingType: kPricingTypeLabels.containsKey(type) ? type : 'FIXED',
        durationLabel: '${j['durationLabel'] ?? ''}'.trim());
  }
}

class ProDetails {
  const ProDetails(
      {this.availabilityMode = 'AUTO',
      this.openHour = 8,
      this.closeHour = 20,
      this.openNow = false,
      this.priceMenu = const <PriceItem>[]});

  final String availabilityMode;
  final int openHour; // 0-23
  final int closeHour; // 1-24
  /// Decided by the server (Türkiye time), not by this phone's clock.
  final bool openNow;
  final List<PriceItem> priceMenu;

  String get hoursLabel => '${_hh(openHour)}–${_hh(closeHour)}';

  ProDetails copyWith(
          {String? availabilityMode,
          int? openHour,
          int? closeHour,
          List<PriceItem>? priceMenu}) =>
      ProDetails(
          availabilityMode: availabilityMode ?? this.availabilityMode,
          openHour: openHour ?? this.openHour,
          closeHour: closeHour ?? this.closeHour,
          openNow: openNow,
          priceMenu: priceMenu ?? this.priceMenu);

  /// Null when the server sent no hours (an older API): nothing is shown
  /// rather than made-up defaults.
  static ProDetails? fromJson(Map<String, Object?> p) {
    final String mode = '${p['availabilityMode'] ?? ''}';
    if (!kAvailabilityLabels.containsKey(mode)) return null;
    final Object? menu = p['priceMenu'];
    return ProDetails(
        availabilityMode: mode,
        openHour: int.tryParse('${p['openHour'] ?? 8}') ?? 8,
        closeHour: int.tryParse('${p['closeHour'] ?? 20}') ?? 20,
        openNow: p['openNow'] == true,
        priceMenu: menu is List
            ? menu
                .whereType<Map<Object?, Object?>>()
                .map((Map<Object?, Object?> m) =>
                    PriceItem.fromJson(m.cast<String, Object?>()))
                .whereType<PriceItem>()
                .take(kPriceMenuMax)
                .toList(growable: false)
            : const <PriceItem>[]);
  }
}

String _hh(int hour) => '${hour.toString().padLeft(2, '0')}:00';

/// "09:00" for the hour pickers.
String hourLabel(int hour) => _hh(hour);

/// "350", "350,50", "1.250,50" or "1250.5" -> lira; null when not a price.
double? parsePriceTl(String raw) {
  String s = raw.replaceAll(RegExp(r'[\s₺]|TL', caseSensitive: false), '');
  if (s.isEmpty) return null;
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceFirst(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
    s = s.replaceAll('.', '');
  }
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  return double.tryParse(s);
}

/// Field -> Turkish message for one price row (same limits as the server).
Map<String, String> validatePriceRow(
    {required String title, required String price, String duration = ''}) {
  final double? tl = parsePriceTl(price);
  return <String, String>{
    if (title.trim().isEmpty) 'title': 'Hizmet adını yazın.',
    if (title.trim().length > 60)
      'title': 'Hizmet adı en fazla 60 karakter olabilir.',
    if (tl == null || tl <= 0)
      'price': 'Geçerli bir fiyat yazın (ör. 350 veya 350,50).'
    else if (tl > kPriceMaxTl)
      'price': 'Fiyat en fazla 1.000.000 TL olabilir.',
    if (duration.trim().length > 40)
      'duration': 'Süre en fazla 40 karakter olabilir.'
  };
}

/// Field -> Turkish message for the whole form.
Map<String, String> validateProDetails(ProDetails d) => <String, String>{
      if (d.openHour < 0 ||
          d.openHour > 23 ||
          d.closeHour < 1 ||
          d.closeHour > 24 ||
          d.closeHour <= d.openHour)
        'hours': 'Kapanış saati açılıştan sonra olmalı.',
      if (d.priceMenu.length > kPriceMenuMax)
        'priceMenu': 'En fazla $kPriceMenuMax fiyat kalemi ekleyebilirsiniz.'
    };

abstract interface class ProDetailsRepository {
  /// The signed-in pro's saved values ([handle] without '@').
  Future<ProDetails> load(String handle);
  Future<ProDetails> save(ProDetails details);
}

class ApiProDetailsRepository implements ProDetailsRepository {
  const ApiProDetailsRepository(this._api);
  final ApiClient _api;

  @override
  Future<ProDetails> load(String handle) async {
    final Object? r = await _api.get(kSocialPath,
        query: <String, Object?>{'action': 'profile', 'handle': handle});
    final Object? p = r is Map ? r['profile'] : null;
    final ProDetails? d = p is Map
        ? ProDetails.fromJson(
            (p as Map<Object?, Object?>).cast<String, Object?>())
        : null;
    if (d == null) throw ApiException('Bilgiler yüklenemedi.');
    return d;
  }

  @override
  Future<ProDetails> save(ProDetails details) async {
    final Object? r = await _api.post(kProShowcasePath, <String, Object?>{
      'action': 'update_details',
      'availabilityMode': details.availabilityMode,
      'openHour': details.openHour,
      'closeHour': details.closeHour,
      'priceMenu': <Map<String, Object?>>[
        for (final PriceItem i in details.priceMenu) i.toJson()
      ]
    });
    final ProDetails? saved = r is Map
        ? ProDetails.fromJson(
            (r as Map<Object?, Object?>).cast<String, Object?>())
        : null;
    return saved ?? details;
  }
}

class DemoProDetailsRepository implements ProDetailsRepository {
  ProDetails _saved = const ProDetails(openNow: true);

  @override
  Future<ProDetails> load(String handle) async => _saved;

  @override
  Future<ProDetails> save(ProDetails details) async => _saved = details;
}

final Provider<ProDetailsRepository> proDetailsRepositoryProvider =
    Provider<ProDetailsRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiProDetailsRepository(api)
      : DemoProDetailsRepository();
});

/// Hours line and price list on a pro's public profile.
class ProDetailsSection extends StatelessWidget {
  const ProDetailsSection({super.key, required this.details});
  final ProDetails details;

  @override
  Widget build(BuildContext context) {
    final ProDetails d = details;
    final bool always = d.availabilityMode == 'ON_DUTY_24_7';
    final bool open = always || d.openNow;
    final String status =
        always ? '7/24 hizmet veriyor' : (open ? 'Şu an açık' : 'Şu an kapalı');
    final String hours = switch (d.availabilityMode) {
      'ON_DUTY_24_7' => '',
      'AUTO' => d.hoursLabel,
      _ => 'Olağan saatler ${d.hoursLabel}'
    };
    return Padding(
        key: const Key('pro-details-section'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Semantics(
                  label: <String>[status, hours]
                      .where((String s) => s.isNotEmpty)
                      .join(', '),
                  child: ExcludeSemantics(
                      child: Row(children: <Widget>[
                    Icon(Icons.schedule,
                        size: 18,
                        color: open
                            ? UstanomiTokens.accentSecondary
                            : UstanomiTokens.textMuted),
                    const SizedBox(width: 6),
                    Text(status,
                        key: const Key('pro-open-status'),
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: open
                                ? UstanomiTokens.accentSecondary
                                : UstanomiTokens.textMuted)),
                    if (hours.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 8),
                      Flexible(
                          child: Text(hours,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: UstanomiTokens.textMuted)))
                    ]
                  ]))),
              if (d.priceMenu.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                const Text('Fiyat listesi',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                for (final PriceItem i in d.priceMenu)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                  Text(i.title),
                                  if (i.durationLabel.isNotEmpty)
                                    Text(i.durationLabel,
                                        style: const TextStyle(
                                            color: UstanomiTokens.textMuted,
                                            fontSize: 12))
                                ])),
                            const SizedBox(width: 12),
                            Text(i.priceLabel,
                                style: UstanomiTokens.tabularMono.copyWith(
                                    fontSize: 14, fontWeight: FontWeight.w700))
                          ])),
                const SizedBox(height: 4),
                const Text(
                    'Fiyatlar ustanın beyanıdır; kesin tutar teklifte belirlenir.',
                    style: TextStyle(
                        color: UstanomiTokens.textMuted, fontSize: 12))
              ]
            ]));
  }
}
