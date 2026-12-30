import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/app/account_scope.dart';
import 'package:ustanomi_flutter/app/app.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/feed/feed_feedback.dart';
import 'package:ustanomi_flutter/features/jobs/job_models.dart';
import 'package:ustanomi_flutter/features/jobs/jobs_repository.dart';
import 'package:ustanomi_flutter/features/messages/messages_repository.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/reviews/reviews_repository.dart';

void main() {
  test('resetAccountScopedState drops loaded account data', () async {
    final ProviderContainer c = ProviderContainer();
    addTearDown(c.dispose);
    // Keep them alive the way screens do.
    c.listen(jobsProvider, (_, __) {});
    c.listen(leadsProvider, (_, __) {});
    c.listen(inboxProvider, (_, __) {});
    await c.read(jobsProvider.future);
    await c.read(leadsProvider.future);
    await c.read(inboxProvider.future);
    expect(c.read(jobsProvider).hasValue, isTrue);

    resetAccountScopedState(c.invalidate);

    expect(c.read(jobsProvider).isLoading, isTrue);
    expect(c.read(leadsProvider).isLoading, isTrue);
    expect(c.read(inboxProvider).isLoading, isTrue);
  });

  test('every account-bound provider is listed once', () {
    expect(
        kAccountScopedProviders.toSet().length, kAccountScopedProviders.length);
    expect(kAccountScopedProviders, contains(jobsProvider));
    expect(kAccountScopedProviders, contains(inboxProvider));
    expect(kAccountScopedProviders, contains(leadsProvider));
    expect(kAccountScopedProviders, contains(myReviewsProvider));
    expect(kAccountScopedProviders, contains(notInterestedPostsProvider));
  });

  testWidgets('the app forgets the previous account on sign-out',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = ProviderContainer(overrides: [
      sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const UstanomiApp()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Demo sign-in (fake clock: pump past the demo delays).
    final AuthController auth = c.read(authControllerProvider.notifier);
    unawaited(auth.requestCode(rawPhone: '5321234567'));
    await tester.pump(const Duration(seconds: 1));
    unawaited(auth.verify(kDemoOtp, ageConfirmed: true));
    await tester.pump(const Duration(seconds: 1));
    expect(c.read(authControllerProvider).isLoggedIn, isTrue);

    c.listen(jobsProvider, (_, __) {});
    await tester.pump(const Duration(seconds: 2));
    final List<EscrowJob> jobs = c.read(jobsProvider).value ?? <EscrowJob>[];
    expect(jobs, isNotEmpty, reason: 'the signed-in customer has jobs');

    unawaited(auth.logout());
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.read(authControllerProvider).isLoggedIn, isFalse);
    // Riverpod keeps the old value while reloading; what matters is that the
    // reload was triggered by the account change and finishes as a guest.
    expect(c.read(jobsProvider).isLoading, isTrue,
        reason: 'account change reloads account-scoped providers');
    await tester.pump(const Duration(seconds: 2));
    expect(c.read(jobsProvider).isLoading, isFalse);
  });
}
