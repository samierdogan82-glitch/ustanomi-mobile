# video_thumbnail (vendored)

Copy of [justsoft/video_thumbnail](https://github.com/justsoft/video_thumbnail) 0.5.6 (MIT).
Vendored because the published `android/build.gradle` calls `jcenter()`, which Gradle 9 removed,
so `flutter build apk` fails. Only `android/build.gradle` and the manifest changed; Dart, Java
and iOS sources are upstream. Drop this folder and return to the pub.dev package once a release
without `jcenter()` is published.
