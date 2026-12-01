/// The PHP side returns every text through `e()` (htmlspecialchars with
/// ENT_QUOTES), so "Ali'nin" arrives as "Ali&#039;nin". The app shows plain
/// text, never HTML, so the escaping is undone exactly once for every string
/// in a response ([htmlUnescapeDeep] in `ApiClient.unwrapEnvelope`).
library;

final RegExp _entity = RegExp(r'&(#x[0-9a-fA-F]{1,6}|#[0-9]{1,7}|[a-zA-Z]+);');

const Map<String, String> _named = <String, String>{
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
};

/// Decodes the entities htmlspecialchars produces (and numeric ones).
/// Unknown names are left as they are; a string without `&` is returned as is.
String htmlUnescape(String s) {
  if (!s.contains('&')) return s;
  return s.replaceAllMapped(_entity, (Match m) {
    final String body = m.group(1)!;
    if (body.startsWith('#x') || body.startsWith('#X')) {
      final int? code = int.tryParse(body.substring(2), radix: 16);
      return _char(code) ?? m.group(0)!;
    }
    if (body.startsWith('#')) {
      final int? code = int.tryParse(body.substring(1));
      return _char(code) ?? m.group(0)!;
    }
    return _named[body] ?? m.group(0)!;
  });
}

String? _char(int? code) {
  if (code == null || code <= 0 || code > 0x10FFFF) return null;
  if (code >= 0xD800 && code <= 0xDFFF) return null;
  return String.fromCharCode(code);
}

/// Applies [htmlUnescape] to every string value inside decoded JSON
/// (maps, lists, nested). Keys and non-string values are untouched.
Object? htmlUnescapeDeep(Object? v) {
  if (v is String) return htmlUnescape(v);
  if (v is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> e in v.entries)
        '${e.key}': htmlUnescapeDeep(e.value),
    };
  }
  if (v is List) {
    return <Object?>[for (final Object? e in v) htmlUnescapeDeep(e)];
  }
  return v;
}
