import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/features/messages/chat_screen.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';
import 'package:ustanomi_flutter/features/social/blocked_users_screen.dart';
import 'package:ustanomi_flutter/features/social/pro_profile_screen.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  test('ProProfile and BlockedUser read block fields', () {
    final ProProfile p = ProProfile.fromJson(
        <String, Object?>{'userId': 4, 'handle': '@x', 'isBlocked': true},
        const <Never>[]);
    expect(p.isBlocked, isTrue);
    expect(p.copyWith(isBlocked: false).isBlocked, isFalse);
    final BlockedUser b = BlockedUser.fromJson(<String, Object?>{
      'userId': '9',
      'displayName': 'Ali Çelik',
      'handle': '@ali_tesisat',
    });
    expect(b.userId, 9);
    expect(b.handle, '@ali_tesisat');
  });

  test('demo repository: block drops follow, lists, unblock clears', () async {
    final DemoSocialRepository repo = DemoSocialRepository();
    await repo.setFollow(1, on: true);
    expect((await repo.profile('mehmet.elektrik')).isFollowing, isTrue);

    await repo.block(1);
    final ProProfile p = await repo.profile('mehmet.elektrik');
    expect(p.isBlocked, isTrue);
    expect(p.isFollowing, isFalse);
    final List<BlockedUser> list = await repo.blocked();
    expect(list.map((BlockedUser u) => u.displayName), <String>['Mehmet Kaya']);
    expect(list.single.handle, '@mehmet.elektrik');

    await repo.unblock(1);
    expect(await repo.blocked(), isEmpty);
    expect((await repo.profile('mehmet.elektrik')).isBlocked, isFalse);
  });

  testWidgets('pro profile: block hides actions, list shows and unblocks',
      (WidgetTester tester) async {
    _phone(tester);
    final ProviderContainer c = ProviderContainer(overrides: [
      socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
    ]);
    addTearDown(c.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child:
          const MaterialApp(home: ProProfileScreen(handle: 'mehmet.elektrik')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Takip et'), findsOneWidget);
    expect(find.text('Teklif al'), findsOneWidget);

    await tester.tap(find.byTooltip('Profil işlemleri'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engelle'));
    await tester.pumpAndSettle();
    expect(find.text('Mehmet Kaya engellensin mi?'), findsOneWidget);
    // Confirmation button inside the dialog.
    await tester.tap(find.widgetWithText(FilledButton, 'Engelle'));
    await tester.pumpAndSettle();

    expect(find.text('Bu hesabı engellediniz'), findsOneWidget);
    expect(find.text('Takip et'), findsNothing);
    expect(find.text('Teklif al'), findsNothing);
    expect(find.byTooltip('Mesaj gönder'), findsNothing);
    expect(find.text('Engeli kaldır'), findsOneWidget);

    // Menu now offers to lift the block.
    await tester.tap(find.byTooltip('Profil işlemleri'));
    await tester.pumpAndSettle();
    expect(find.text('Engeli kaldır'), findsNWidgets(2));
    await tester.tap(find.text('Kapat')); // dismiss sheet
    await tester.pumpAndSettle();

    // Blocked list shows the pro; unblocking empties it.
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: BlockedUsersScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Mehmet Kaya'), findsOneWidget);
    expect(find.text('@mehmet.elektrik'), findsOneWidget);
    await tester.tap(find.text('Engeli kaldır'));
    await tester.pumpAndSettle();
    expect(find.text('Mehmet Kaya'), findsNothing);
    expect(find.textContaining('Engellediğin hesap yok'), findsOneWidget);
  });

  testWidgets('chat: menu blocks the other party after confirmation',
      (WidgetTester tester) async {
    _phone(tester);
    final DemoSocialRepository social = DemoSocialRepository();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        messagesRepositoryProvider.overrideWithValue(DemoMessagesRepository()),
        socialRepositoryProvider.overrideWithValue(social),
      ],
      child: const MaterialApp(
          home: ChatScreen(threadCode: 'DM-1-2', pollInterval: null)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Mehmet Kaya'), findsOneWidget);

    await tester.tap(find.byTooltip('Daha fazla'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engelle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(await social.blocked(), isEmpty);

    await tester.tap(find.byTooltip('Daha fazla'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Engelle'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Engelle'));
    await tester.pumpAndSettle();
    expect((await social.blocked()).single.userId, 2);
    expect(find.text('Hesap engellendi.'), findsOneWidget);
  });

  testWidgets(
      'UST-150 039 actions & 040 block cancel returns cleanly unblocked',
      (WidgetTester tester) async {
    _phone(tester);
    final DemoSocialRepository social = DemoSocialRepository();
    final ProviderContainer c = ProviderContainer(overrides: [
      socialRepositoryProvider.overrideWithValue(social),
    ]);
    addTearDown(c.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child:
          const MaterialApp(home: ProProfileScreen(handle: 'mehmet.elektrik')),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Profil işlemleri'));
    await tester.pumpAndSettle();
    expect(find.text('Profil işlemleri'), findsOneWidget);
    expect(find.text('Profili paylaş'), findsOneWidget);
    expect(find.text('Sessize al'), findsOneWidget);
    expect(find.text('Profili bildir'), findsOneWidget);
    await tester.tap(find.text('Engelle'));
    await tester.pumpAndSettle();

    expect(find.text('Bu kişiyi engelle?'), findsOneWidget);
    expect(find.text('Aktif işim var'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pro-block-cancel')));
    await tester.pumpAndSettle();

    expect(find.text('Bu kişiyi engelle?'), findsNothing);
    expect(find.text('Takip et'), findsOneWidget);
    expect(find.text('Teklif al'), findsOneWidget);
    expect(find.text('Bu hesabı engellediniz'), findsNothing);
    expect(await social.blocked(), isEmpty);
  });
}
