import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/settings/notification_prefs.dart';

class _Repo implements SmsFallbackRepository {
  bool value = true;
  bool fail = false;
  bool failLoad = false;

  @override
  Future<bool> load() async {
    if (failLoad) throw Exception('offline');
    return value;
  }

  @override
  Future<bool> save(bool enabled) async {
    if (fail) throw Exception('offline');
    return value = enabled;
  }
}

class _Server implements HttpClientAdapter {
  final List<Object?> posts = <Object?>[];
  Map<String, Object?> prefs = <String, Object?>{
    'status': 'ok',
    'muted': <String>[]
  };

  @override
  Future<ResponseBody> fetch(
      RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    if (o.method == 'POST') posts.add(o.data);
    final Map<String, Object?> body = o.method == 'POST'
        ? <String, Object?>{'status': 'ok', 'smsFallback': false}
        : <String, Object?>{...prefs, 'csrf_token': 't'};
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _pump(WidgetTester tester, _Repo repo) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [smsFallbackRepositoryProvider.overrideWithValue(repo)],
    child: const MaterialApp(home: NotificationPrefsScreen()),
  ));
  await tester.pumpAndSettle();
}

SwitchListTile _tile(WidgetTester tester) => tester
    .widget<SwitchListTile>(find.byKey(const Key('notif-pref-sms-fallback')));

void main() {
  test('api: on by default, also when the server does not report it', () async {
    final _Server s = _Server();
    final ApiSmsFallbackRepository repo = ApiSmsFallbackRepository(ApiClient(
        Dio(BaseOptions(baseUrl: 'https://example.invalid'))
          ..httpClientAdapter = s));
    expect(await repo.load(), isTrue);
    s.prefs = <String, Object?>{'status': 'ok', 'smsFallback': false};
    expect(await repo.load(), isFalse);
    s.prefs = <String, Object?>{'status': 'ok', 'smsFallback': true};
    expect(await repo.load(), isTrue);
  });

  test('api: save posts set_sms_fallback and returns the server value',
      () async {
    final _Server s = _Server();
    final ApiSmsFallbackRepository repo = ApiSmsFallbackRepository(ApiClient(
        Dio(BaseOptions(baseUrl: 'https://example.invalid'))
          ..httpClientAdapter = s));
    expect(await repo.save(false), isFalse);
    expect(s.posts, <Object?>[
      <String, Object?>{'action': 'set_sms_fallback', 'enabled': false},
    ]);
  });

  testWidgets('switch shows the saved value and explains the limits',
      (WidgetTester tester) async {
    await _pump(tester, _Repo());
    expect(_tile(tester).value, isTrue);
    expect(find.text(kSmsFallbackTitle), findsOneWidget);
    expect(find.textContaining('günde en fazla 3'), findsOneWidget);
  });

  testWidgets('turning it off saves', (WidgetTester tester) async {
    final _Repo repo = _Repo();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('notif-pref-sms-fallback')));
    await tester.pumpAndSettle();
    expect(repo.value, isFalse);
    expect(_tile(tester).value, isFalse);
  });

  testWidgets('a failed save rolls the switch back',
      (WidgetTester tester) async {
    final _Repo repo = _Repo()..fail = true;
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('notif-pref-sms-fallback')));
    await tester.pumpAndSettle();
    expect(_tile(tester).value, isTrue);
    expect(find.text(kPrefsSaveFailed), findsOneWidget);
  });

  testWidgets('when it cannot be loaded the switch is hidden, the rest works',
      (WidgetTester tester) async {
    await _pump(tester, _Repo()..failLoad = true);
    expect(find.byKey(const Key('notif-pref-sms-fallback')), findsNothing);
    expect(find.byKey(const Key('notif-pref-NEW_MESSAGE')), findsOneWidget);
  });
}
