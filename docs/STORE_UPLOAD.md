# Mağazaya yükleme (fastlane)

İskelet hazır; gerçek bir yükleme henüz **yapılmadı** (mağaza hesapları bekleniyor).

| Lane | Ne yapar | Yayına etkisi |
|---|---|---|
| `android validate` | AAB'yi Google Play'e doğrulatır | Hiçbir şey yayınlanmaz |
| `android internal` | AAB'yi dahili test kanalına **taslak** olarak yükler | Taslak; Play Console'da siz yayınlarsınız |
| `android listing` | `fastlane/metadata` altındaki Türkçe metinleri yükler | Mağaza sayfası taslağı değişir |
| `ios beta` | İmzalı IPA'yı TestFlight'a yükler | Dış test kullanıcılarına bildirim gitmez |

`validate` ve `internal` mağaza metinlerine dokunmaz.

## Derleme denetimi

`store-upload.yml` ve `flutter-app.yml` imzalı Android paketlerini `flutter_app/tool/build_release.sh` ile üretir. [Android imzalama](ANDROID_SIGNING.md) belgesindeki üretim adresi ve Firebase istemci değerleri eksikse imzalı derleme başlatılmaz. G3 yalnız test içindir.

**MR-O6 · Apple ile Giriş** kapalı kalır. `USTANOMI_APPLE_SIGNIN` açılmadan önce hesap silmede Apple belirtecinin iptali ve aynı hesaba Android’den giriş ayrı bir görevde uygulanıp sınanmalıdır.

## Google Play
1. Play Console hesabı açın, uygulamayı (`com.ustanomi.app`) oluşturun. İlk AAB'yi Play Console'dan elle
   yüklemeniz gerekir; Google, API ile yüklemeyi ancak ondan sonra kabul eder.
2. Play Console → Kurulum → API erişimi → hizmet hesabı oluşturun, "Sürüm yöneticisi" yetkisi verin, JSON
   anahtarını indirin. Dosyayı repoya koymayın, sohbete yapıştırmayın.
3. GitHub → Settings → Secrets → `PLAY_SERVICE_ACCOUNT_JSON` = JSON dosyasının tüm içeriği.
4. GitHub → Actions → **Store upload (manual)** → Run workflow → önce `validate`, sorun yoksa `internal`.

Yerelde (isteğe bağlı): `cd flutter_app/android && bundle install && SUPPLY_JSON_KEY=/yol/play.json bundle exec fastlane android validate`

## App Store (Apple Developer hesabı gelince)
1. App Store Connect → Users and Access → Integrations → App Store Connect API anahtarı (.p8).
2. `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_CONTENT` (.p8 dosyasının base64'ü).
3. İmzalı IPA: `flutter build ipa --release` (sertifika ve profil hesaptan üretilir; henüz hazır değil).
4. macOS'ta: `cd flutter_app/ios && bundle install && bundle exec fastlane ios beta`

## Metinler
`flutter_app/android/fastlane/metadata/android/tr-TR/` ve `flutter_app/ios/fastlane/metadata/tr/` altındaki
metinler `STORE_LISTING_TR.md`'den alındı. Yüklemeden önce gözden geçirin: metin uygulamada şu an olmayan
özelliklerden söz ediyorsa (ör. PDF sözleşme, B2B proforma) mağaza incelemesi reddedebilir.

## Sürüm numarası
`flutter_app/pubspec.yaml` içindeki `version: A.B.C+N`. Her yüklemede `+N` (build numarası) artmalıdır;
aynı numara ikinci kez yüklenemez.
