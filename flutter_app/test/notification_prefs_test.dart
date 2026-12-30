import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/settings/notification_prefs.dart';

class _FakePrefsRepo implements NotificationPrefsRepository {
  List<String> saved = <String>['NEW_FOLLOWER'];
  bool fail = false;

  @override
  Future<List<String>> load() async => List<String>.of(saved);

  @override
  Future<List<String>> save(List<String> muted) async {
    if (fail) throw Exception('offline');
    saved = List<String>.of(muted);
    return saved;
  }
}

Future<void> _pump(WidgetTester tester, _FakePrefsRepo repo) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [notificationPrefsRepositoryProvider.overrideWithValue(repo)],
    child: const MaterialApp(home: NotificationPrefsScreen()),
  ));
  await tester.pumpAndSettle();
}

SwitchListTile _tile(WidgetTester tester, String type) =>
    tester.widget<SwitchListTile>(find.byKey(Key('notif-pref-$type')));

void main() {
  testWidgets('lists every mutable type; muted ones are off',
      (WidgetTester tester) async {
    await _pump(tester, _FakePrefsRepo());
    for (final String t in kMutableNotifTypes.keys) {
      expect(find.byKey(Key('notif-pref-$t')), findsOneWidget);
    }
    expect(_tile(tester, 'NEW_FOLLOWER').value, isFalse);
    expect(_tile(tester, 'NEW_MESSAGE').value, isTrue);
    expect(find.text(kAlwaysOnNote), findsOneWidget);
  });

  testWidgets('turning a type off saves it; on again unmutes',
      (WidgetTester tester) async {
    final _FakePrefsRepo repo = _FakePrefsRepo();
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('notif-pref-NEW_COMMENT')));
    await tester.pumpAndSettle();
    expect(repo.saved, <String>['NEW_COMMENT', 'NEW_FOLLOWER']);
    expect(_tile(tester, 'NEW_COMMENT').value, isFalse);

    await tester.tap(find.byKey(const Key('notif-pref-NEW_FOLLOWER')));
    await tester.pumpAndSettle();
    expect(repo.saved, <String>['NEW_COMMENT']);
  });

  testWidgets('a failed save puts the switch back and says so',
      (WidgetTester tester) async {
    final _FakePrefsRepo repo = _FakePrefsRepo()..fail = true;
    await _pump(tester, repo);
    await tester.tap(find.byKey(const Key('notif-pref-NEW_MESSAGE')));
    await tester.pumpAndSettle();
    expect(_tile(tester, 'NEW_MESSAGE').value, isTrue);
    expect(find.text(kPrefsSaveFailed), findsOneWidget);
  });
}
