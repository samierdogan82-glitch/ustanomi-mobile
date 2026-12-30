import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/profile/avatar_repository.dart';
import 'package:ustanomi_flutter/features/profile/profile_edit_screen.dart';

class _FakeAvatarRepo implements AvatarRepository {
  String? uploaded;
  bool removed = false;

  @override
  Future<String?> upload(String filePath) async {
    uploaded = filePath;
    return 'https://cdn.example/uploads/avatars/${'a' * 32}.jpg';
  }

  @override
  Future<void> remove() async => removed = true;
}

void main() {
  test('AuthUser carries avatarUrl through JSON and can clear it', () {
    final AuthUser u = AuthUser.fromJson(<String, Object?>{
      'id': 1,
      'avatarUrl': 'https://cdn.example/a.jpg',
    });
    expect(u.avatarUrl, 'https://cdn.example/a.jpg');
    expect(AuthUser.fromJson(u.toJson()).avatarUrl, u.avatarUrl);
    expect(u.copyWith(clearAvatar: true).avatarUrl, isNull);
    expect(AuthUser.fromJson(<String, Object?>{'id': 1}).avatarUrl, isNull);
  });

  testWidgets('profile edit: change and remove the photo',
      (WidgetTester tester) async {
    final _FakeAvatarRepo repo = _FakeAvatarRepo();
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      avatarRepositoryProvider.overrideWithValue(repo),
      avatarPickerProvider.overrideWithValue(() async => '/tmp/me.jpg'),
    ]);
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: '5321234567');
      await a.verify(kDemoOtp, ageConfirmed: true);
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: ProfileEditScreen(onSaved: () {})),
    ));

    expect(find.text('Fotoğrafı kaldır'), findsNothing);
    await tester.tap(find.text('Fotoğrafı değiştir'));
    await tester.pumpAndSettle();
    expect(repo.uploaded, '/tmp/me.jpg');
    expect(
        c.read(authControllerProvider).user!.avatarUrl, contains('/avatars/'));

    await tester.tap(find.text('Fotoğrafı kaldır'));
    await tester.pumpAndSettle();
    expect(repo.removed, isTrue);
    expect(c.read(authControllerProvider).user!.avatarUrl, isNull);
  });

  testWidgets('cancelled picker uploads nothing', (WidgetTester tester) async {
    final _FakeAvatarRepo repo = _FakeAvatarRepo();
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
      avatarRepositoryProvider.overrideWithValue(repo),
      avatarPickerProvider.overrideWithValue(() async => null),
    ]);
    addTearDown(c.dispose);
    await tester.runAsync(() async {
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: '5321234567');
      await a.verify(kDemoOtp, ageConfirmed: true);
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: ProfileEditScreen(onSaved: () {})),
    ));
    await tester.tap(find.text('Fotoğrafı değiştir'));
    await tester.pumpAndSettle();
    expect(repo.uploaded, isNull);
  });
}
