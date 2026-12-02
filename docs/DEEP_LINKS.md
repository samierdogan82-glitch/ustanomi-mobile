# Derin bağlantılar (App Links / Universal Links)

`https://ustanomi.com/pro/<kullanıcı>` uygulama kuruluysa profili uygulamada açar.

| Parça | Nerede | Durum |
|---|---|---|
| Android intent filter (`autoVerify`) | `flutter_app/android/app/src/main/AndroidManifest.xml` | Hazır |
| iOS associated domain | `flutter_app/ios/Runner/Runner.entitlements` | Hazır (imzalama profili Apple hesabıyla gelecek) |
| Uygulama rotası | `/pro/:handle` (`lib/app/router.dart`) | Hazır |
| `/.well-known/assetlinks.json` | `www/.well-known/` | Yükleme anahtarı eklendi (`E0:28:…:6E:4F`, CI çıktısından); Play App Signing anahtarı eklenecek |
| `/.well-known/apple-app-site-association` | `www/.well-known/` | **Team ID yer tutucu** |

## Android: parmak izini doğrulayın
`assetlinks.json` içindeki `sha256_cert_fingerprints`, uygulamayı imzalayan sertifikayla aynı olmalı; değilse
bağlantı uygulamayı açmaz, tarayıcıda kalır.

- CI'daki "Android APK" işinin **Signing certificate fingerprint** adımı yükleme anahtarının SHA-256 değerini yazar.
- **Play App Signing** kullanılırsa (varsayılan) mağazadan inen uygulamayı Google kendi anahtarıyla imzalar:
  Play Console → Kurulum → Uygulama imzalama → "Uygulama imzalama anahtarı sertifikası" SHA-256 değerini de
  `sha256_cert_fingerprints` listesine ekleyin. İkisi birlikte durabilir.
- Doğrulama (site yayındayken): `adb shell pm get-app-links com.ustanomi.app` → `ustanomi.com: verified`.

## iOS
`apple-app-site-association` içindeki `appIDs` değeri `<TEAM_ID>.com.ustanomi.app` olmalı. Şu anki
`USTANOMI26` gerçek bir Apple Team ID değildir; Apple Developer hesabı açılınca Membership sayfasındaki
10 karakterlik Team ID ile değiştirin. Dosya uzantısız ve `application/json` olarak, yönlendirmesiz sunulmalı.

## Sunucu
İki dosya `www/.well-known/` altından `https://ustanomi.com/.well-known/...` adresinde sunulur
(`.htaccess` HTTPS yönlendirmesini bu yol için atlar). Uygulama kurulu değilse `/pro/<kullanıcı>` adresi
tarayıcıda site ana sayfasını açar; profil için ayrı bir web sayfası yoktur.
