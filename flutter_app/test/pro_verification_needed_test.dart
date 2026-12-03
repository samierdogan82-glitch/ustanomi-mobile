import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/requests/lead_models.dart';
import 'package:ustanomi_flutter/features/requests/leads_repository.dart';
import 'package:ustanomi_flutter/features/requests/requests_screen.dart';

/// api/leads.php for a pro who is not verified yet.
class _Unverified extends ProLeadsController {
  @override
  Future<List<Lead>> build() async => throw ApiException(
      'Açık hizmet taleplerini görüntülemek için doğrulanmış uzman hesabı gereklidir.',
      statusCode: 403,
      errorCode: kErrorProVerificationRequired);
}

void main() {
  testWidgets('an unverified pro is sent to verification, not shown a raw 403',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final ProviderContainer c = (await tester.runAsync(() async {
      final ProviderContainer c = ProviderContainer(
        retry: (_, __) => null,
        overrides: [
          sessionStoreProvider.overrideWithValue(MemorySessionStore()),
          authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
          proLeadsProvider.overrideWith(_Unverified.new),
        ],
      );
      final AuthController a = c.read(authControllerProvider.notifier);
      await a.requestCode(rawPhone: '5551234567', serviceTitle: 'Pano');
      await a.verify(kDemoOtp, ageConfirmed: true);
      return c;
    }))!;
    addTearDown(c.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
        container: c, child: const MaterialApp(home: RequestsScreen())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Uzman doğrulaması'), findsOneWidget);
    expect(find.byKey(const Key('kyc-apply')), findsOneWidget);
    expect(find.text('Tekrar dene'), findsNothing,
        reason: 'retrying cannot fix a missing verification');
  });
}
