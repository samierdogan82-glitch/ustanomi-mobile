import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ustanomi_flutter/core/session/session_store.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';
import 'package:ustanomi_flutter/features/auth/otp_login_screen.dart';

void main() {
  testWidgets('demo OTP flow verifies and reports lead id',
      (WidgetTester tester) async {
    int? verifiedLead;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ],
      child: MaterialApp(
        home: OtpLoginScreen(
          initialServiceTitle: 'Banyo tesisatı',
          onVerified: (int id) => verifiedLead = id,
        ),
      ),
    ));

    expect(find.text('Banyo tesisatı'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '532 123 45 67');
    await tester.tap(find.text('Kod gönder'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('Kodu girin'), findsOneWidget);
    expect(find.textContaining('+90 532 *** ** 67'), findsOneWidget);

    // 18+ / legal texts consent is required before the code is accepted.
    await tester.tap(find.byKey(const Key('consent-checkbox')));
    await tester.pump();
    await tester.enterText(find.byType(TextField), kDemoOtp);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(); // verification result
    await tester.pump(); // account persisted, state published

    expect(verifiedLead, 1);
  });

  testWidgets('shows validation error for bad phone',
      (WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(DemoAuthRepository()),
        sessionStoreProvider.overrideWithValue(MemorySessionStore()),
      ],
      child:
          const MaterialApp(home: OtpLoginScreen(initialServiceTitle: 'Boya')),
    ));
    await tester.enterText(find.byType(TextField).at(1), '123');
    await tester.tap(find.text('Kod gönder'));
    await tester.pump();
    expect(find.textContaining('Geçerli bir cep telefonu'), findsOneWidget);
  });
}
