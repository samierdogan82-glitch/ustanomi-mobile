import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/app/router.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/network/retry_policy.dart';
import 'package:ustanomi_flutter/features/auth/auth_controller.dart';
import 'package:ustanomi_flutter/features/auth/auth_repository.dart';

void main() {
  const AuthState guest = AuthState();
  const AuthState restoring = AuthState(restoring: true);
  const AuthState signedIn = AuthState(
      step: OtpStep.verified,
      user: AuthUser(id: 3, displayName: 'Siz', role: 'CUSTOMER'));

  test('guest on an account screen goes to login and comes back after', () {
    expect(appRedirect(guest, Uri.parse('/jobs')), '/login?from=%2Fjobs');
    expect(appRedirect(guest, Uri.parse('/messages/abc?x=1')),
        '/login?from=%2Fmessages%2Fabc%3Fx%3D1');
    expect(appRedirect(guest, Uri.parse('/requests/12/offers')), isNotNull);
    expect(appRedirect(guest, Uri.parse('/profile/payout')), isNotNull);
    expect(appRedirect(guest, Uri.parse('/notifications')), isNotNull);
  });

  test('public screens and tabs are never bounced', () {
    for (final String p in <String>[
      '/feed',
      '/explore',
      '/requests',
      '/inbox',
      '/profile',
      '/pro/ahmet',
      '/legal/kvkk',
      '/login',
      '/jobsx', // prefix match must be on a path segment
    ]) {
      expect(appRedirect(guest, Uri.parse(p)), isNull, reason: p);
    }
  });

  test('signed in: no gate; restoring: wait, do not bounce yet', () {
    expect(appRedirect(signedIn, Uri.parse('/jobs')), isNull);
    expect(appRedirect(restoring, Uri.parse('/jobs')), isNull);
  });

  test('suspension still wins over everything', () {
    const AuthState suspended = AuthState(suspendedReason: 'x');
    expect(appRedirect(suspended, Uri.parse('/jobs')), kSuspendedPath);
    expect(appRedirect(suspended, Uri.parse(kSuspendedPath)), isNull);
    expect(appRedirect(guest, Uri.parse(kSuspendedPath)), '/feed');
  });

  test('userMessage never leaks exception dumps', () {
    expect(userMessage(ApiException('Talep bulunamadı.', statusCode: 404)),
        'Talep bulunamadı.');
    expect(userMessage(StateError('boom')),
        'Bir sorun oluştu. Lütfen tekrar deneyin.');
    expect(userMessage(null), 'Bir sorun oluştu. Lütfen tekrar deneyin.');
  });

  test('retry policy: no retries for 4xx, two for the rest', () {
    expect(apiRetry(0, ApiException('x', statusCode: 403)), isNull);
    expect(apiRetry(0, ApiException('x', statusCode: 401)), isNull);
    expect(apiRetry(0, ApiException('x', statusCode: 503)),
        const Duration(seconds: 2));
    expect(apiRetry(1, ApiException('x')), const Duration(seconds: 4));
    expect(apiRetry(2, ApiException('x')), isNull);
    expect(apiRetry(0, StateError('bug')), const Duration(seconds: 2));
  });
}
