import 'package:flutter_test/flutter_test.dart';
import 'package:ustanomi_flutter/core/network/api_client.dart';
import 'package:ustanomi_flutter/core/network/html_unescape.dart';

void main() {
  test('decodes what PHP htmlspecialchars(ENT_QUOTES) produces', () {
    expect(htmlUnescape('Ali&#039;nin evi'), "Ali'nin evi");
    expect(htmlUnescape('A &amp; B &lt;3 &quot;x&quot; &#x27;y&#x27;'),
        'A & B <3 "x" \'y\'');
    expect(htmlUnescape('https://p.example/x?a=1&amp;b=2'),
        'https://p.example/x?a=1&b=2');
    // Decoded exactly once: a user who typed "&amp;" gets it back.
    expect(htmlUnescape('&amp;amp;'), '&amp;');
    // Unknown or broken entities and plain text are left alone.
    expect(htmlUnescape('&foo; & bar &#xZZ;'), '&foo; & bar &#xZZ;');
    expect(htmlUnescape('düz metin'), 'düz metin');
  });

  test('walks the whole response, keys and numbers untouched', () {
    final Object? out = htmlUnescapeDeep(<String, Object?>{
      'name&amp;': 'Usta &amp; Oğlu',
      'items': <Object?>[
        <String, Object?>{'text': 'Ne&#039;den?', 'likes': 3, 'ok': true},
        null,
      ],
    });
    expect(out, <String, Object?>{
      'name&amp;': 'Usta & Oğlu',
      'items': <Object?>[
        <String, Object?>{'text': "Ne'den?", 'likes': 3, 'ok': true},
        null,
      ],
    });
  });

  test('ApiClient decodes the envelope and error messages', () {
    expect(
        ApiClient.unwrapEnvelope(<String, Object?>{
          'success': true,
          'data': <String, Object?>{'title': 'Banyo &amp; mutfak'},
        }, 200),
        <String, Object?>{'title': 'Banyo & mutfak'});
    expect(
        () => ApiClient.unwrapEnvelope(<String, Object?>{
              'success': false,
              'message': 'Ali&#039;nin talebi kapalı.',
            }, 409),
        throwsA(isA<ApiException>().having((ApiException e) => e.message,
            'message', "Ali'nin talebi kapalı.")));
  });
}
