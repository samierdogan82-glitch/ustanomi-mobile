import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/features/requests/offers_repository.dart';

/// pro_offers.php GET for a pro with no offer on the lead: empty list, the
/// lead's state only in the envelope.
class _Server implements HttpClientAdapter {
  _Server(this.state);
  final String state;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body,
          Future<void>? cancel) async =>
      ResponseBody.fromString(
          jsonEncode(<String, Object?>{
            'status': 'ok',
            'leadId': 9,
            'leadState': state,
            'offers': <Object?>[],
          }),
          200,
          headers: <String, List<String>>{
            'content-type': <String>['application/json']
          });

  @override
  void close({bool force = false}) {}
}

ApiOffersRepository _repo(String state) => ApiOffersRepository(ApiClient(
    Dio(BaseOptions(baseUrl: 'https://example.invalid'))
      ..httpClientAdapter = _Server(state)));

void main() {
  test('the lead state is read from the envelope even with no offers',
      () async {
    final ApiOffersRepository repo = _repo('EXPIRED');
    expect(await repo.myOffersFor(9), isEmpty);
    expect(await repo.leadStateOf(9), 'EXPIRED');
  });

  test('an open lead reports OPEN_FOR_OFFERS', () async {
    expect(await _repo('OPEN_FOR_OFFERS').leadStateOf(9), 'OPEN_FOR_OFFERS');
  });
}
