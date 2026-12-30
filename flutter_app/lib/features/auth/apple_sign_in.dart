import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../core/network/api_client.dart';
import '../legal/legal_texts.dart';
import 'auth_repository.dart';

/// Sign in with Apple. Hidden unless the build sets
/// `--dart-define=USTANOMI_APPLE_SIGNIN=true` (the server also refuses with
/// 503 until APPLE_CLIENT_ID is set), on iOS, against a real server.
const bool kAppleSignInFlag = bool.fromEnvironment('USTANOMI_APPLE_SIGNIN');
const String kAppleLoginPath = String.fromEnvironment(
    'USTANOMI_APPLE_LOGIN_PATH',
    defaultValue: '/api/apple_login.php');

const String kAppleButtonLabel = 'Apple ile devam et';
const String kAppleSignInFailedMessage =
    'Apple ile giriş tamamlanamadı. Lütfen tekrar deneyin.';

/// What Apple hands the app; the server verifies [identityToken]. Apple sends
/// the name only on the very first authorisation.
class AppleCredential {
  const AppleCredential(
      {required this.identityToken, this.givenName, this.familyName});
  final String identityToken;
  final String? givenName;
  final String? familyName;
}

/// Apple puts this value in the token's `nonce` claim; api/apple_login.php
/// compares it with the SHA-256 of the nonce it stored in the session.
String appleHashedNonce(String rawNonce) =>
    sha256.convert(utf8.encode(rawNonce)).toString();

/// The platform sheet, behind an interface so tests need no device.
abstract interface class AppleSignInGateway {
  Future<bool> isAvailable();

  /// null when the user closed the Apple sheet.
  Future<AppleCredential?> signIn({required String hashedNonce});
}

class SignInWithAppleGateway implements AppleSignInGateway {
  const SignInWithAppleGateway();

  @override
  Future<bool> isAvailable() => SignInWithApple.isAvailable();

  @override
  Future<AppleCredential?> signIn({required String hashedNonce}) async {
    try {
      final AuthorizationCredentialAppleID c =
          await SignInWithApple.getAppleIDCredential(
        scopes: const <AppleIDAuthorizationScopes>[
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: hashedNonce,
      );
      final String? token = c.identityToken;
      if (token == null || token.isEmpty) {
        throw ApiException(kAppleSignInFailedMessage);
      }
      return AppleCredential(
          identityToken: token,
          givenName: c.givenName,
          familyName: c.familyName);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) return null;
      rethrow;
    }
  }
}

/// api/apple_login.php; kept apart from [AuthRepository] so existing fakes of
/// that interface stay untouched.
abstract interface class AppleAuthRepository {
  /// A single-use nonce the server keeps in the session.
  Future<String> requestNonce();

  /// Verifies the Apple token and signs in (creating the account the first
  /// time). [ageConfirmed]/[termsVersion] are the same sign-up consent as OTP.
  Future<AuthUser> signIn(
      {required AppleCredential credential,
      required bool ageConfirmed,
      String termsVersion = kLegalVersion});
}

class ApiAppleAuthRepository implements AppleAuthRepository {
  ApiAppleAuthRepository(this._api);
  final ApiClient _api;

  @override
  Future<String> requestNonce() async {
    final Object? r =
        await _api.post(kAppleLoginPath, <String, Object?>{'action': 'nonce'});
    final Object? nonce = r is Map ? r['nonce'] : null;
    if (nonce is! String || nonce.isEmpty) {
      throw ApiException(kAppleSignInFailedMessage);
    }
    return nonce;
  }

  @override
  Future<AuthUser> signIn(
      {required AppleCredential credential,
      required bool ageConfirmed,
      String termsVersion = kLegalVersion}) async {
    final Object? r = await _api.post(kAppleLoginPath, <String, Object?>{
      'action': 'login',
      'identityToken': credential.identityToken,
      if (credential.givenName != null) 'givenName': credential.givenName,
      if (credential.familyName != null) 'familyName': credential.familyName,
      'ageConfirmed': ageConfirmed,
      'termsVersion': termsVersion,
    });
    if (r is! Map || r['verified'] != true || r['userId'] == null) {
      throw ApiException(r is Map && r['message'] is String
          ? r['message'] as String
          : kAppleSignInFailedMessage);
    }
    return AuthUser.fromJson(r.cast<String, Object?>());
  }
}

/// Demo mode has no server to verify an Apple token.
class DemoAppleAuthRepository implements AppleAuthRepository {
  @override
  Future<String> requestNonce() => Future<String>.error(
      ApiException('Apple ile giriş için sunucu gerekli.'));

  @override
  Future<AuthUser> signIn(
          {required AppleCredential credential,
          required bool ageConfirmed,
          String termsVersion = kLegalVersion}) =>
      Future<AuthUser>.error(
          ApiException('Apple ile giriş için sunucu gerekli.'));
}

final Provider<AppleAuthRepository> appleAuthRepositoryProvider =
    Provider<AppleAuthRepository>((Ref ref) {
  final ApiClient api = ref.watch(apiClientProvider);
  return api.isConfigured
      ? ApiAppleAuthRepository(api)
      : DemoAppleAuthRepository();
});

final Provider<AppleSignInGateway> appleSignInGatewayProvider =
    Provider<AppleSignInGateway>((Ref ref) => const SignInWithAppleGateway());

final FutureProvider<bool> appleSignInVisibleProvider =
    FutureProvider<bool>((Ref ref) async {
  if (!kAppleSignInFlag || defaultTargetPlatform != TargetPlatform.iOS) {
    return false;
  }
  if (!ref.watch(apiClientProvider).isConfigured) return false;
  return ref.read(appleSignInGatewayProvider).isAvailable();
});
