import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/network/media_auth.dart';
import 'package:ustanomi_flutter/core/network/session_interceptor.dart';

void main() {
  test('private media gets the session cookie, public files do not', () {
    final SessionInterceptor s = SessionInterceptor()
      ..restore(<String, String>{'PHPSESSID': 'abc'}, 't');
    ApiClient(Dio(BaseOptions(baseUrl: 'https://x.invalid')), session: s);
    expect(MediaAuth.headersFor('https://x/api/media.php?doc=a.jpg'),
        <String, String>{'Cookie': 'PHPSESSID=abc'});
    expect(MediaAuth.headersFor('https://x/api/media.php?dm=a.jpg'),
        <String, String>{'Cookie': 'PHPSESSID=abc'});
    expect(MediaAuth.headersFor('https://x/uploads/posters/a.jpg'), isEmpty);
  });

  test('sign-out clears it', () {
    final SessionInterceptor s = SessionInterceptor()
      ..restore(<String, String>{'PHPSESSID': 'abc'}, 't');
    final ApiClient api =
        ApiClient(Dio(BaseOptions(baseUrl: 'https://x.invalid')), session: s);
    api.resetSession();
    expect(MediaAuth.headersFor('https://x/api/media.php?doc=a.jpg'), isEmpty);
  });
}
