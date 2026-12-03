import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/social/pro_details.dart';
import 'package:ustanomi_flutter/features/social/pro_details_edit_screen.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';

class _Repo implements ProDetailsRepository {
  _Repo(this.saved);
  ProDetails saved;
  bool failLoad = false;
  String? saveError;
  int saves = 0;

  @override
  Future<ProDetails> load(String handle) async {
    if (failLoad) throw ApiException('Bilgiler yüklenemedi.');
    return saved;
  }

  @override
  Future<ProDetails> save(ProDetails details) async {
    if (saveError != null) throw ApiException(saveError!);
    saves++;
    return saved = details;
  }
}

class _Server implements HttpClientAdapter {
  final List<Object?> posts = <Object?>[];
  Map<String, Object?> answer = <String, Object?>{'status': 'ok'};

  @override
  Future<ResponseBody> fetch(
      RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    if (o.method == 'POST') posts.add(o.data);
    return ResponseBody.fromString(
        jsonEncode(<String, Object?>{...answer, 'csrf_token': 't'}), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType]
        });
  }

  @override
  void close({bool force = false}) {}
}

const Map<String, Object?> _profileJson = <String, Object?>{
  'userId': 7,
  'handle': 'ali.usta',
  'displayName': 'Ali Usta',
  'availabilityMode': 'AUTO',
  'openHour': 9,
  'closeHour': 18,
  'openNow': true,
  'priceMenu': <Object?>[
    <String, Object?>{
      'title': 'Priz montajı',
      'priceTl': 350,
      'pricingType': 'FIXED'
    },
    <String, Object?>{
      'title': 'Pano yenileme',
      'priceTl': 4500.5,
      'pricingType': 'STARTING_FROM',
      'durationLabel': '1 gün'
    },
    <String, Object?>{'title': '', 'priceTl': 5}
  ]
};

Future<ProviderContainer> _proContainer(_Repo repo) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    proDetailsRepositoryProvider.overrideWithValue(repo)
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: '5551234567', serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

Future<void> _pumpEdit(WidgetTester tester, ProviderContainer c) async {
  tester.view.physicalSize = const Size(1080, 3200);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  addTearDown(c.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: c, child: const MaterialApp(home: ProDetailsEditScreen())));
  await tester.pumpAndSettle();
}

void main() {
  test('profile json carries hours and a cleaned price list', () {
    final ProProfile p = ProProfile.fromJson(_profileJson, const []);
    final ProDetails d = p.details!;
    expect(d.availabilityMode, 'AUTO');
    expect(d.hoursLabel, '09:00–18:00');
    expect(d.openNow, isTrue);
    expect(d.priceMenu, hasLength(2)); // the row without a title is skipped
    expect(d.priceMenu[0].priceLabel, '350,00 ₺');
    expect(d.priceMenu[1].priceLabel, 'Başlangıç 4.500,50 ₺');
    expect(d.priceMenu[1].durationLabel, '1 gün');
    expect(p.copyWith(isFollowing: true).details, same(d));
  });

  test('an older server without hours gives no details', () {
    expect(
        ProProfile.fromJson(const <String, Object?>{'userId': 7}, const [])
            .details,
        isNull);
  });

  test('price parsing accepts Turkish and plain forms', () {
    expect(parsePriceTl('350'), 350);
    expect(parsePriceTl('350,50'), 350.5);
    expect(parsePriceTl('1.250,50 ₺'), 1250.5);
    expect(parsePriceTl('1.250'), 1250);
    expect(parsePriceTl('1250.5'), 1250.5);
    expect(parsePriceTl('ucuz'), isNull);
    expect(parsePriceTl('-5'), isNull);
    expect(parsePriceTl(''), isNull);
  });

  test('row and form validation follow the server limits', () {
    expect(validatePriceRow(title: 'Priz', price: '350'), isEmpty);
    expect(validatePriceRow(title: ' ', price: '350'), contains('title'));
    expect(validatePriceRow(title: 'x' * 61, price: '1'), contains('title'));
    expect(validatePriceRow(title: 'Priz', price: '0'), contains('price'));
    expect(
        validatePriceRow(title: 'Priz', price: '1000001'), contains('price'));
    expect(validatePriceRow(title: 'Priz', price: '1', duration: 'x' * 41),
        contains('duration'));
    expect(validateProDetails(const ProDetails(openHour: 9, closeHour: 18)),
        isEmpty);
    expect(validateProDetails(const ProDetails(openHour: 18, closeHour: 9)),
        contains('hours'));
    expect(validateProDetails(const ProDetails(openHour: 9, closeHour: 9)),
        contains('hours'));
  });

  test('api: save posts update_details with the menu', () async {
    final _Server s = _Server()
      ..answer = <String, Object?>{
        'status': 'ok',
        'availabilityMode': 'CLOSED',
        'openHour': 10,
        'closeHour': 19,
        'priceMenu': <Object?>[
          <String, Object?>{'title': 'Priz', 'priceTl': 350.0}
        ]
      };
    final ApiProDetailsRepository repo = ApiProDetailsRepository(ApiClient(
        Dio(BaseOptions(baseUrl: 'https://example.invalid'))
          ..httpClientAdapter = s));
    final ProDetails saved = await repo.save(const ProDetails(
        availabilityMode: 'CLOSED',
        openHour: 10,
        closeHour: 19,
        priceMenu: <PriceItem>[
          PriceItem(title: 'Priz', priceTl: 350, durationLabel: '1 saat')
        ]));
    final Map<String, Object?> sent =
        (s.posts.single as Map<Object?, Object?>).cast<String, Object?>();
    expect(sent['action'], 'update_details');
    expect(sent['availabilityMode'], 'CLOSED');
    expect(sent['openHour'], 10);
    expect(sent['closeHour'], 19);
    expect((sent['priceMenu'] as List<Object?>).single, <String, Object?>{
      'title': 'Priz',
      'priceTl': 350.0,
      'pricingType': 'FIXED',
      'durationLabel': '1 saat'
    });
    expect(saved.availabilityMode, 'CLOSED');
    expect(saved.priceMenu.single.title, 'Priz');
  });

  test('api: load reads the pro\'s own profile', () async {
    final _Server s = _Server()
      ..answer = <String, Object?>{'status': 'ok', 'profile': _profileJson};
    final ApiProDetailsRepository repo = ApiProDetailsRepository(ApiClient(
        Dio(BaseOptions(baseUrl: 'https://example.invalid'))
          ..httpClientAdapter = s));
    expect((await repo.load('ali.usta')).openHour, 9);
    s.answer = <String, Object?>{'status': 'ok'};
    expect(() => repo.load('ali.usta'), throwsA(isA<ApiException>()));
  });

  testWidgets('profile section shows status, hours and prices',
      (WidgetTester tester) async {
    final ProDetails d = ProDetails.fromJson(_profileJson)!;
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ProDetailsSection(details: d))));
    expect(find.text('Şu an açık'), findsOneWidget);
    expect(find.text('09:00–18:00'), findsOneWidget);
    expect(find.text('Priz montajı'), findsOneWidget);
    expect(find.text('Başlangıç 4.500,50 ₺'), findsOneWidget);
    expect(find.text('1 gün'), findsOneWidget);
    expect(find.textContaining('uzmanın beyanıdır'), findsOneWidget);
  });

  testWidgets('profile section: closed, 24/7 and no price list',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: ProDetailsSection(
                details: ProDetails(availabilityMode: 'CLOSED')))));
    expect(find.text('Şu an kapalı'), findsOneWidget);
    expect(find.text('Olağan saatler 08:00–20:00'), findsOneWidget);
    expect(find.text('Fiyat listesi'), findsNothing);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: ProDetailsSection(
                details: ProDetails(availabilityMode: 'ON_DUTY_24_7')))));
    expect(find.text('7/24 hizmet veriyor'), findsOneWidget);
    expect(find.textContaining('08:00'), findsNothing);
  });

  testWidgets('edit: loads saved values, adds a row and saves',
      (WidgetTester tester) async {
    final _Repo repo = _Repo(ProDetails.fromJson(_profileJson)!);
    await _pumpEdit(
        tester, (await tester.runAsync(() => _proContainer(repo)))!);
    expect(find.text('Priz montajı'), findsOneWidget);
    expect(find.text('2/$kPriceMenuMax'), findsOneWidget);

    await tester.tap(find.byKey(const Key('price-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('price-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Hizmet adını yazın.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('price-title')), 'Avize');
    await tester.enterText(find.byKey(const Key('price-amount')), '1.250,50');
    await tester.tap(find.byKey(const Key('price-type-HOURLY')));
    await tester.tap(find.byKey(const Key('price-submit')));
    await tester.pumpAndSettle();
    expect(find.text('3/$kPriceMenuMax'), findsOneWidget);
    expect(repo.saves, 0); // nothing is sent until "Kaydet"

    await tester.tap(find.byKey(const Key('pro-mode-CLOSED')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('pro-details-save')));
    await tester.pumpAndSettle();
    expect(repo.saves, 1);
    expect(repo.saved.availabilityMode, 'CLOSED');
    expect(repo.saved.priceMenu.last.title, 'Avize');
    expect(repo.saved.priceMenu.last.priceTl, 1250.5);
    expect(repo.saved.priceMenu.last.pricingType, 'HOURLY');
    expect(find.text('Kaydedildi.'), findsOneWidget);
  });

  testWidgets('edit: delete a row; a server error is shown and kept editable',
      (WidgetTester tester) async {
    final _Repo repo = _Repo(ProDetails.fromJson(_profileJson)!)
      ..saveError = 'Önce uzman profilinizi oluşturun.';
    await _pumpEdit(
        tester, (await tester.runAsync(() => _proContainer(repo)))!);
    await tester.tap(find.descendant(
        of: find.byKey(const Key('price-row-0')),
        matching: find.byIcon(Icons.delete_outline)));
    await tester.pump();
    expect(find.text('Priz montajı'), findsNothing);
    expect(find.text('1/$kPriceMenuMax'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pro-details-save')));
    await tester.pumpAndSettle();
    expect(find.text('Önce uzman profilinizi oluşturun.'), findsOneWidget);
    expect(find.text('Kaydedildi.'), findsNothing);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('pro-details-save')))
            .onPressed,
        isNotNull);
  });

  testWidgets('edit: a failed load offers a retry',
      (WidgetTester tester) async {
    final _Repo repo = _Repo(const ProDetails())..failLoad = true;
    await _pumpEdit(
        tester, (await tester.runAsync(() => _proContainer(repo)))!);
    expect(find.text('Bilgiler yüklenemedi.'), findsOneWidget);
    expect(find.byKey(const Key('pro-details-save')), findsNothing);
    repo.failLoad = false;
    await tester.tap(find.text('Tekrar dene'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pro-details-save')), findsOneWidget);
  });
}
