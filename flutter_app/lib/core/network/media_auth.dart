/// Session cookie for access-checked media (`/api/media.php`,
/// `/api/story_media.php`). Image widgets fetch on their own, outside Dio, so
/// the [ApiClient] keeps this copy of its cookie jar up to date. Public files
/// (`/uploads/...`) get no header. On the web the browser sends the cookie.
class MediaAuth {
  MediaAuth._();

  static Map<String, String> _cookies = const <String, String>{};

  static void update(Map<String, String> cookies) =>
      _cookies = Map<String, String>.unmodifiable(cookies);

  static bool isPrivate(String url) =>
      url.contains('/api/media.php') || url.contains('/api/story_media.php');

  /// Headers for loading [url]: the session cookie for private media only.
  static Map<String, String> headersFor(String url) {
    if (!isPrivate(url) || _cookies.isEmpty) return const <String, String>{};
    return <String, String>{
      'Cookie': _cookies.entries
          .map((MapEntry<String, String> e) => '${e.key}=${e.value}')
          .join('; '),
    };
  }
}
