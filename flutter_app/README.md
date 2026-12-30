# Ustanomi — Flutter (iOS & Android)

Single Dart codebase for both stores. Native rendering, so the vertical video feed
runs at native frame rate on iOS and Android.

## Stack (permissive licenses only)
| Concern | Package | License |
|---|---|---|
| State | flutter_riverpod | MIT |
| Routing | go_router | BSD-3 |
| HTTP | dio | MIT |
| Video | video_player | BSD-3 |
| Share | share_plus | BSD-3 |
| Widgets | material_ui | BSD-3 |

## Layout
```
lib/app/        app, router (4-tab shell), theme tokens
lib/core/       domain rules (escrow, filters) + network/api_client.dart
lib/features/   feed (video pool, pager), explore, requests, profile
```

## Run
```
flutter pub get
flutter run                                        # demo content
flutter run --dart-define=USTANOMI_API_BASE=https://ustanomi-web-production.up.railway.app \
            --dart-define=USTANOMI_FEED_PATH=/api/<feed-route>
```
Without `USTANOMI_API_BASE` the app uses built-in demo content. The live feed route
is not confirmed yet (`/api/talent_feed.php` returns 404 on production).

## Push notifications
Off unless the build gets the Firebase project's public client settings (no
`google-services.json` / `GoogleService-Info.plist` in the repo):
```
--dart-define=USTANOMI_FCM_PROJECT_ID=<project id>
--dart-define=USTANOMI_FCM_SENDER_ID=<project number>
--dart-define=USTANOMI_FCM_API_KEY=<web API key from the Android/iOS app>
--dart-define=USTANOMI_FCM_ANDROID_APP_ID=1:<number>:android:<hash>
--dart-define=USTANOMI_FCM_IOS_APP_ID=1:<number>:ios:<hash>
```
iOS also needs the APNs key uploaded in the Firebase console and the Push
Notifications capability on the App ID. The server side is
`scripts/push-worker.php` (cron) with `USTANOMI_FCM_SERVICE_ACCOUNT`.

## Verify
`dart format --set-exit-if-changed lib test && flutter analyze && flutter test`

iOS builds need macOS; CI builds an unsigned iOS app on `macos-latest`
(`.github/workflows/flutter-app.yml`).
