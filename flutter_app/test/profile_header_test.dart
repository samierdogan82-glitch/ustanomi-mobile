import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/profile/profile_screen.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

void main() {
  test('AuthUser carries bio and counts through JSON', () {
    final AuthUser u = AuthUser.fromJson(<String, Object?>{
      'id': 3,
      'fullName': 'Elif',
      'role': 'MASTER',
      'bio': 'Düğün fotoğrafçısı',
      'followersCount': 1200,
      'followingCount': 8,
      'likesCount': 54000,
      'postsCount': 12,
    });
    expect(u.bio, 'Düğün fotoğrafçısı');
    expect(u.followersCount, 1200);
    expect(u.followingCount, 8);
    expect(u.likesCount, 54000);
    expect(u.postsCount, 12);
    final AuthUser back = AuthUser.fromJson(u.toJson());
    expect(back.bio, u.bio);
    expect(back.likesCount, 54000);
    expect(AuthUser.fromJson(<String, Object?>{'id': 1}).bio, isNull);
  });

  test('ProfileUpdate sends the bio and limits it to 300', () {
    const ProfileUpdate ok =
        ProfileUpdate(fullName: 'Ali Can', bio: ' Merhaba ');
    expect(ok.toJson()['bio'], 'Merhaba');
    expect(ok.validate(isPro: false), isEmpty);
    final ProfileUpdate long =
        ProfileUpdate(fullName: 'Ali Can', bio: 'a' * 301);
    expect(long.validate(isPro: false)['bio'], isNotNull);
  });

  test('demo: liked() lists what was liked', () async {
    final DemoSocialRepository s = DemoSocialRepository();
    expect(await s.liked(), isEmpty);
    await s.setLike('d1', on: true);
    expect((await s.liked()).map((v) => v.id), <String>['d1']);
    await s.setLike('d1', on: false);
    expect(await s.liked(), isEmpty);
  });

  testWidgets('profile header: counts, bio and three tabs',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      leadsRepositoryProvider.overrideWithValue(DemoLeadsRepository()),
    ]);
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: '5321234567');
      await a.verify(kDemoOtp, ageConfirmed: true);
      await a.updateProfile(
          const ProfileUpdate(fullName: 'Siz', bio: 'Merhaba dünya'));
    });
    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: ProfileScreen())));
    await tester.pumpAndSettle();

    for (final String label in <String>['Takip', 'Takipçi', 'Beğeni']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Merhaba dünya'), findsOneWidget);
    expect(find.text('Profili düzenle'), findsOneWidget);

    expect(find.text(kTabPosts), findsOneWidget);
    expect(find.text(kTabSaved), findsOneWidget);
    expect(find.text(kTabLiked), findsOneWidget);
    expect(find.text('Paylaştığın videolar burada görünür.'), findsOneWidget);
    await tester.tap(find.text(kTabLiked));
    await tester.pumpAndSettle();
    expect(find.text('Beğendiğin videoları yalnızca sen görürsün.'),
        findsOneWidget);
    await tester.tap(find.text(kTabSaved));
    await tester.pumpAndSettle();
    expect(find.text('Kaydettiğin videolar burada görünür.'), findsOneWidget);
  });
}
