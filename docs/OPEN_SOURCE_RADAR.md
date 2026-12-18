# Open-source radar (MIT only)

Searched 2026-11-28 with the GitHub API (`license:mit`, sorted by stars); every row's
licence is the `spdx_id` GitHub reports for the repo. ★ = stars at search time.

**Rule for this project:** add a dependency only when it replaces code we would otherwise
write, has recent commits, and does not overlap something already in use. Popular is not a
reason. Many top results are apps or demos (not libraries) or alternatives to what we
already use; those are listed so nobody re-evaluates them later.

Legend: ✅ in use · 🟢 recommended, add when the feature lands · ⚪ not needed (reason)

## Flutter / Dart — libraries

| ★ | Repo | Verdict |
|---:|---|---|
| 12 842 | cfug/dio | ✅ HTTP client (`lib/core/network`) |
| 700 | justsoft/video_thumbnail | ✅ cover frame for uploads — vendored at `flutter_app/third_party/video_thumbnail` (pub release calls `jcenter()`, removed in Gradle 9) (MediaMetadataRetriever / AVAssetImageGenerator); server falls back to ffmpeg (`includes/video-upload.php`) |
| 1 400 | fluttercommunity/flutter_launcher_icons | ✅ dev-only; launcher icons from `assets/brand` (test: `brand_assets_test.dart`) |
| 1 200 | jonbhanson/flutter_native_splash | ✅ dev-only; native splash from `assets/brand` (same test) |
| 7 432 | rrousselGit/riverpod | ✅ state management |
| 12 490 | felangel/bloc | ⚪ alternative to Riverpod — mixing state libraries adds confusion |
| 11 192 | jonataslaw/getx | ⚪ alternative to Riverpod + go_router; global singletons, hard to test |
| 5 249 | rrousselGit/provider | ⚪ superseded by Riverpod |
| 3 329 | rrousselGit/flutter_hooks | ⚪ not needed with ConsumerStatefulWidget |
| 3 708 | lukepighetti/fluro | ⚪ we use go_router |
| 7 191 | alibaba/flutter_boost | ⚪ for native+Flutter hybrid apps; ours is pure Flutter |
| 5 500 | fzyzcjy/flutter_rust_bridge | ⚪ no Rust code |
| 3 304 | simolus3/drift | 🟢 offline cache for feed/messages (SQLite) when offline mode is planned |
| 3 266 | zino-hofmann/graphql-flutter | ⚪ backend is REST |
| 7 596 | imaNNeo/fl_chart | 🟢 pro earnings / statistics charts |
| 1 856 | media-kit/media-kit | 🟢 candidate if `video_player` hits limits (HLS/ABR, many codecs) |
| 2 067 | fluttercommunity/chewie | ⚪ adds stock player controls; our feed has its own UI |
| 1 715 | befovy/fijkplayer | ⚪ last push 2024-08 |
| 791 | CaiJingLong/flutter_ijkplayer | ⚪ unmaintained (2022) |
| 197 | abdelaziz-mahdy/flutter_meedu_videoplayer | ⚪ wrapper around players we already have |
| 1 300 | xvrh/lottie-flutter | 🟢 for designed empty states / onboarding once we have Lottie files |
| 1 541 | rive-app/rive-flutter | ⚪ overlaps Lottie; pick one — Lottie has more free assets |
| 35 | LottieFiles/dotlottie-flutter | ⚪ use lottie-flutter |
| 1 770 | aagarwal1012/Animated-Text-Kit | ⚪ text effects not in the design |
| 1 674 | The-ring-io/flutter_staggered_animations | ⚪ we built `EntranceAnimation` (no dep, reduce-motion aware); last push 2023 |
| 3 149 | jogboms/flutter_spinkit | ⚪ skeletons replace spinners |
| 1 587 | NearHuscarl/flutter_login | ⚪ our login is OTP-specific |
| — | aboutyou/dart_packages (sign_in_with_apple) | ✅ (MIT) Sign in with Apple sheet (`features/auth/apple_sign_in.dart`); hidden unless built with `USTANOMI_APPLE_SIGNIN=true`, token verified server-side (`api/apple_login.php`) |
| — | dart-lang/core (crypto) | ✅ (BSD-3-Clause) SHA-256 of the Apple sign-in nonce (`features/auth/apple_sign_in.dart`); already a transitive dependency |
| — | flutter/packages (webview_flutter) | ✅ (BSD-3-Clause) 3DS checkout webview (`features/payments/three_d_secure_screen.dart`) once a payment provider answers `requiresAction` (docs/ROADMAP.md:727); FakeGateway never does, so it ships untested-by-widget-test, verified instead by the Android/iOS build CI jobs actually compiling it |
| — | dnfield/flutter_svg | ✅ (MIT; pulls flutter/packages vector_graphics, BSD-3-Clause) live-gift icons drawn in-house as SVG (`flutter_app/assets/gifts/`, `features/live/live_gifts.dart`) |
| 2 063 | fluttercandies/extended_image | 🟢 avatars/thumbnails with cache, zoom and crop (one dep for three needs) |
| 79 | humblerookie/optimized_cached_image | ⚪ last push 2023 |
| 31 | CHRISTOPANANJICKAL/fast_cached_network_image | ⚪ low adoption |
| — | flutter/packages (path_provider) | ✅ (BSD-3-Clause) app documents folder for video drafts (`features/upload/drafts.dart`); was already a transitive dependency |
| — | flutter/packages (camera) | ✅ (BSD-3-Clause; camera_android_camerax, camera_avfoundation, camera_web, camera_platform_interface, stream_transform all BSD-3-Clause) in-app video recorder (`features/upload/recorder_screen.dart`): flip, torch, countdown, 60 s limit. Chosen over CamerAwesome: first-party, fewer dependencies, no filter engine we do not use yet |
| 1 222 | Apparence-io/CamerAwesome | ⚪ superseded by flutter/packages camera for recording; revisit only for live filters |
| 99 | LeGoffMael/insta_assets_picker | 🟢 multi-select gallery picker for Stories |
| 3 210 | letsar/flutter_staggered_grid_view | 🟢 masonry Explore grid |
| 4 072 | xuelongqy/flutter_easy_refresh | ⚪ RefreshIndicator is enough |
| 3 519 | best-flutter/flutter_swiper | ⚪ PageView covers it; unmaintained |
| 2 914 | singerdmx/flutter-quill | ⚪ no rich text editing |
| 390 | SimformSolutionsPvtLtd/chatview | ⚪ chat UI is built and tested; would replace working code |
| 444 | fayeed/dash_chat | ⚪ same; last push 2023 |
| 252 | SebastienBtr/Dash-Chat-2 | ⚪ same |
| 612 | cometchat/cometchat-uikit-flutter | ⚪ tied to a paid backend |
| 7 | v-chat-sdk/v_story_viewer | ⚪ very low adoption — Stories viewer will be built in-house |
| 11 | furkansarihan/story_viewer | ⚪ same |
| 1 248 | flutter-webrtc/flutter-webrtc-demo | ⚪ demo app; library itself is the plugin |
| 169 | 100mslive/100ms-flutter | ⚪ tied to 100ms paid service |
| 152 | januscaler/flutter_janus_client | 🟢 if live streaming uses a self-hosted Janus server |
| 115 | Blancduman/mediasoup-client-flutter | ⚪ last push 2023 |
| 109 | cdnbye/flutter-p2p-engine | ⚪ P2P CDN; not needed at this scale |
| 4 838 | ionicfirebaseapp/getwidget | ⚪ generic widget kit; conflicts with our design system |
| 3 422 | LianjiaTech/bruno | ⚪ same |
| 5 536 | btwld/fvm | 🟢 dev tool: pin the Flutter version per project (team setups) |
| 4 239 | sass/dart-sass | ⚪ no Sass |
| 10 825 | flame-engine/flame | ⚪ game engine |

## Flutter — apps & samples (reference only, not dependencies)

| ★ | Repo | Note |
|---:|---|---|
| 4 521 | gskinnerTeam/flutter-wonderous-app | ⚪ best-in-class motion reference; read, do not copy |
| 4 739 | gskinnerTeam/flutter_vignettes | ⚪ animation experiments |
| 3 930 | gskinnerTeam/flutter-folio | ⚪ adaptive layout reference |
| 4 739 | lohanidamodar/flutter_ui_challenges | ⚪ UI samples |
| 7 120 | abuanwar072/Flutter-Responsive-Admin-Panel-or-Dashboard | ⚪ our admin is web |
| 1 241 | CharlyKeleb/SocialMedia-App | ⚪ Firebase-based sample |
| 4 237 | TheAlphamerc/flutter_twitter_clone | ⚪ clone app |
| 3 199 | fluttergems/awesome-open-source-flutter-apps | ⚪ index of apps |
| 3 417 | CarGuo/gsy_flutter_demo | ⚪ samples |
| 3 200 | diegoveloper/flutter-samples | ⚪ samples |
| 4 768 | FilledStacks/flutter-tutorials | ⚪ tutorials |
| 6 581 | 2d-inc/HistoryOfEverything | ⚪ demo |
| 2 961 | 2d-inc/developer_quest | ⚪ demo |
| 9 319 | Anxcye/anx-reader | ⚪ unrelated app |
| 8 660 | wgh136/PicaComic | ⚪ unrelated app |
| 5 618 | ComicSparks/jasmine | ⚪ unrelated app |
| 6 932 | mylxsw/aidea | ⚪ unrelated app |
| 4 913 | bepass-org/oblivion | ⚪ unrelated app |
| 2 876 | yubo725/flutter-osc | ⚪ unrelated app |

## PHP backend

| ★ | Repo | Verdict |
|---:|---|---|
| 14 173 | phpstan/phpstan | ✅ static analysis in CI (report-only job, see `.github/workflows/php-api.yml`) |
| 5 935 | vimeo/psalm | ⚪ overlaps PHPStan |
| 2 618 | phpmetrics/PhpMetrics | ⚪ nice-to-have |
| 370 | designsecurity/progpilot | 🟢 security taint analysis — try after PHPStan is green |
| 4 544 | cakephp/phinx | 🟢 versioned DB migrations (we now have 3 hand-run .sql files) |
| 179 | lulco/phoenix | ⚪ use Phinx |
| 274 | symfony/rate-limiter | 🟢 replace the hand-rolled `enforce_waf_rate_limit` with a token bucket backed by Redis when traffic grows |
| 73 | sunspikes/php-ratelimiter | ⚪ use Symfony's |
| 957 | web-token/jwt-framework | ⚪ app uses session + CSRF; JWT only if we move to stateless auth |
| 11 472 | tymondesigns/jwt-auth | ⚪ Laravel-only |
| 2 604 | lexik/LexikJWTAuthenticationBundle | ⚪ Symfony-only |
| 21 403 | Seldaek/monolog | 🟢 structured logs (JSON) instead of `error_log` |
| 23 443 | guzzle/guzzle | 🟢 when the backend calls FCM / payment APIs |
| 16 584 | briannesbitt/Carbon | ⚪ UTC handling is solved with plain DateTime; avoid another clock abstraction |
| 14 393 | Intervention/image | 🟢 avatar/thumbnail resizing on upload |
| 26 602 | fzaninotto/Faker | ⚪ archived — use FakerPHP if test data is needed |
| 29 594 | composer/composer | 🟢 introduce `composer.json` when the first PHP library above is added |
| 35 220 | laravel/framework | ⚪ would mean rewriting the whole API |
| 31 479 | symfony/symfony | ⚪ same (individual components are fine) |
| 32 594 | filamentphp/filament | ⚪ Laravel admin; ours is plain PHP + JS |
| 23 600 | livewire/livewire | ⚪ Laravel-only |
| 28 426 | bagisto/bagisto | ⚪ full e-commerce platform |
| 24 226 | krayin/laravel-crm | ⚪ full CRM |
| 18 150 | bcit-ci/CodeIgniter | ⚪ framework, legacy |
| 30 676 | blueimp/jQuery-File-Upload | ⚪ archived; uploads are handled |
| 15 055 | erusev/parsedown | ⚪ no Markdown |
| 14 018 | PHPOffice/PhpSpreadsheet | 🟢 if finance wants .xlsx exports (CSV today) |
| 22 179 | DesignPatternsPHP/DesignPatternsPHP | ⚪ learning resource |
| 75 009 | danielmiessler/SecLists | 🟢 wordlists for security testing of our own API (not shipped) |

## Admin panel (web)

| ★ | Repo | Verdict |
|---:|---|---|
| 7 826 | tabulator-tables/tabulator | ✅ admin tables |
| 7 246 | jspreadsheet/ce | ⚪ overlaps Tabulator |
| 1 541 | future-architect/cheetah-grid | ⚪ only for 100k+ row grids |
| 4 973 | coreui/coreui-free-react-admin-template | ⚪ React; our admin is vanilla JS and works |
| 2 915 | horizon-ui/horizon-ui-chakra | ⚪ same |
| 1 758 | flatlogic/react-material-admin | ⚪ same |
| 1 310 | TailAdmin/free-react-tailwind-admin-dashboard | ⚪ same |
| 1 107 | robbins23/daisyui-admin-dashboard-template | ⚪ same |

## Infrastructure & tooling

| ★ | Repo | Verdict |
|---:|---|---|
| 10 180 | gwuhaolin/livego | 🟢 self-hosted RTMP→HLS server for live streaming (Go, single binary) |
| 3 025 | q191201771/lal | ⚪ alternative to livego |
| 335 | josephnhtam/live-streaming-server-net | ⚪ .NET |
| 28 312 | locustio/locust | 🟢 load-test the API before launch |
| 25 258 | tsenart/vegeta | ⚪ pick one load tester (Locust scripts are easier to read) |
| 3 400 | deepfence/SecretScanner | ⚪ gitleaks already runs in the pre-commit hook |
| 1 159 | techjacker/repo-security-scanner | ⚪ same |
| 18 000 | FiloSottile/age | ✅ (BSD-3-Clause) streaming encryption (`BACKUP_AGE_RECIPIENT`) in `scripts/backup.sh` and `scripts/restore.sh` |
| 1 678 | C0nw0nk/Nginx-Lua-Anti-DDoS | ⚪ use the hosting provider's DDoS protection first |

## AI agent skills

| ★ | Repo | Verdict |
|---:|---|---|
| 676 | evanca/flutter-ai-rules | ✅ vendored 4 skills after reading them: `riverpod`, `flutter-errors`, `testing`, `accessibility` (`.claude/skills/`) |
| 3 962 | dickwu/apple-design-skill | 🟢 iOS HIG review — read before vendoring |
| 471 | erkamyaman/unslop-anything | ⚪ overlaps our own design system |
| 414 | ai-dashboad/flutter-skill | ⚪ ships 253 MCP tools; too broad to vet |
| 312 326 | affaan-m/ECC | ⚪ general harness tweaks; not project-specific |
| 50 483 | sickn33/agentic-awesome-skills | ⚪ 3 000+ unvetted skills — skills change agent behaviour, so only small reviewed sets |
| 43 001 | wshobson/agents | ⚪ same |

Rows marked 🟢 are added one at a time, with tests, when the feature that needs them is built.
