import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_screen.dart';
import 'package:ustanomi_flutter/features/social/follow_list_screen.dart';
import 'package:ustanomi_flutter/features/social/social_controller.dart';
import 'package:ustanomi_flutter/features/social/social_models.dart';
import 'package:ustanomi_flutter/features/social/social_repository.dart';

/// Answers GETs by `action`; records POST bodies.
class _Server implements HttpClientAdapter {
  _Server(this.byAction);
  final Map<String, Object?> byAction;
  final List<Map<String, Object?>> posts = <Map<String, Object?>>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    Object? body;
    if (options.method == 'POST') {
      posts
          .add((options.data as Map<Object?, Object?>).cast<String, Object?>());
      body = <String, Object?>{'status': 'ok'};
    } else {
      body = byAction[options.queryParameters['action']] ??
          <String, Object?>{'status': 'ok', 'csrfToken': 't'};
    }
    return ResponseBody.fromString(jsonEncode(body), 200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        });
  }

  @override
  void close({bool force = false}) {}
}

ApiSocialRepository _api(_Server s) => ApiSocialRepository(ApiClient(
    Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = s));

/// Records follow calls instead of keeping demo state.
class _RecordingSocial extends DemoSocialRepository {
  final List<(int, bool)> follows = <(int, bool)>[];
  @override
  Future<void> setFollow(int proUserId, {required bool on}) async =>
      follows.add((proUserId, on));
}

Future<ProviderContainer> _signedIn(SocialRepository social) async {
  final ProviderContainer c = ProviderContainer(overrides: [
    sessionStoreProvider.overrideWithValue(MemorySessionStore()),
    authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    socialRepositoryProvider.overrideWithValue(social),
  ]);
  final AuthController a = c.read(authControllerProvider.notifier);
  await a.requestCode(rawPhone: '5321234567', serviceTitle: 'Pano');
  await a.verify(kDemoOtp, ageConfirmed: true);
  return c;
}

void main() {
  group('FollowUser.fromJson', () {
    test('pro row', () {
      final FollowUser u = FollowUser.fromJson(<String, Object?>{
        'userId': 12,
        'displayName': 'Ali Usta',
        'handle': '@ali',
        'avatarUrl': 'https://cdn/a.jpg',
        'canFollow': true,
        'isFollowing': true,
      });
      expect(u.userId, 12);
      expect(u.handle, '@ali');
      expect(u.avatarUrl, 'https://cdn/a.jpg');
      expect(u.canFollow, isTrue);
      expect(u.isFollowing, isTrue);
    });
    test('customer row: no handle, cannot be followed', () {
      final FollowUser u = FollowUser.fromJson(<String, Object?>{
        'userId': '5',
        'displayName': 'Ayşe',
        'handle': null
      });
      expect(u.userId, 5);
      expect(u.handle, isNull);
      expect(u.canFollow, isFalse);
    });
  });

  group('ApiSocialRepository', () {
    test('state reads followed authors', () async {
      final _Server s = _Server(<String, Object?>{
        'state': <String, Object?>{
          'status': 'ok',
          'liked': <int>[1],
          'saved': <int>[],
          'following': <int>[7, 9],
        },
      });
      final SocialState st = await _api(s).state(<String>['1', '2']);
      expect(st.liked, <String>{'1'});
      expect(st.following, <int>{7, 9});
    });

    test('state without the field (older server) follows nobody', () async {
      final _Server s = _Server(<String, Object?>{
        'state': <String, Object?>{
          'status': 'ok',
          'liked': <int>[],
          'saved': <int>[]
        },
      });
      expect((await _api(s).state(<String>['1'])).following, isEmpty);
    });

    test('followers / following read the people list', () async {
      final _Server s = _Server(<String, Object?>{
        'followers': <String, Object?>{
          'status': 'ok',
          'people': <Object?>[
            <String, Object?>{'userId': 3, 'displayName': 'Can'},
          ],
        },
        'following': <String, Object?>{'status': 'ok', 'people': <Object?>[]},
      });
      expect((await _api(s).followers()).single.displayName, 'Can');
      expect(await _api(s).following(), isEmpty);
    });
  });

  group('FollowedPros', () {
    test('hydrate seeds, set sends one follow, mark sends none', () async {
      final _RecordingSocial social = _RecordingSocial();
      final ProviderContainer c = ProviderContainer(overrides: [
        socialRepositoryProvider.overrideWithValue(social),
      ]);
      addTearDown(c.dispose);
      final FollowedPros f = c.read(followedProsProvider.notifier);
      f.hydrate(<String>['7', '9'], <String>{'7'});
      expect(c.read(followedProsProvider), <String>{'7'});

      await f.set('9', on: true);
      await f.set('9', on: true); // repeat tap: no second call
      expect(social.follows, <(int, bool)>[(9, true)]);

      f.mark('7', on: false);
      expect(c.read(followedProsProvider), <String>{'9'});
      expect(social.follows.length, 1);
    });
  });

  group('FollowBadge', () {
    testWidgets('signed-in tap follows and the + disappears',
        (WidgetTester tester) async {
      final _RecordingSocial social = _RecordingSocial();
      // Demo sign-in waits on real timers: run it outside the fake clock.
      final ProviderContainer c =
          (await tester.runAsync(() => _signedIn(social)))!;
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
            home: Scaffold(body: Center(child: FollowBadge(proUserId: 7)))),
      ));
      expect(find.bySemanticsLabel('Takip et'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(social.follows, <(int, bool)>[(7, true)]);
      expect(find.byIcon(Icons.add), findsNothing);
    });

    testWidgets('already followed: no +', (WidgetTester tester) async {
      final ProviderContainer c = ProviderContainer(overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ]);
      addTearDown(c.dispose);
      c
          .read(followedProsProvider.notifier)
          .hydrate(<String>['7'], <String>{'7'});
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child:
            const MaterialApp(home: Scaffold(body: FollowBadge(proUserId: 7))),
      ));
      expect(find.byIcon(Icons.add), findsNothing);
    });
  });

  group('FollowListScreen', () {
    testWidgets('tabs, rows and follow-back', (WidgetTester tester) async {
      final _RecordingSocial social = _RecordingSocial();
      final ProviderContainer c = ProviderContainer(overrides: [
        socialRepositoryProvider.overrideWithValue(social),
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(
            home: FollowListScreen(initial: FollowListKind.followers)),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Takipçiler'), findsOneWidget);
      // Demo followers: a customer (no button) and a pro (follow back).
      expect(find.text('Zeynep K.'), findsOneWidget);
      expect(find.text('Ali Çelik'), findsOneWidget);
      expect(find.text('Geri takip et'), findsOneWidget);
      await tester.tap(find.text('Geri takip et'));
      await tester.pumpAndSettle();
      expect(social.follows, <(int, bool)>[(3, true)]);
      expect(find.text('Takiptesin'), findsOneWidget);
    });

    testWidgets('empty following list', (WidgetTester tester) async {
      final ProviderContainer c = ProviderContainer(overrides: [
        socialRepositoryProvider.overrideWithValue(DemoSocialRepository()),
      ]);
      addTearDown(c.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: FollowListScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Henüz kimseyi takip etmiyorsun.'), findsOneWidget);
    });
  });
}
