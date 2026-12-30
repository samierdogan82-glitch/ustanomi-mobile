# Android release imzalama

Play Store için yükleme anahtarıyla imzalı paket gerekir. Anahtar depoya eklenmez.
`flutter_app/android/.gitignore` `key.properties`, `*.jks` ve `*.keystore` dosyalarını zaten dışarıda tutar.

Yayın anahtarı yoksa release derlemesi durur. Yalnız test APK’sı için derleme sürecinde
`USTANOMI_ALLOW_DEBUG_APK=true` açıkça seçilebilir. Bu seçenek AAB üretimine izin vermez.
`flutter_app/pubspec.yaml` içindeki sürüm Android ve iOS için tek kaynaktır.

## 1. Keystore üretin (bir kez, kendi bilgisayarınızda)
Şifreyi komut size sorar; kimseyle paylaşmayın, sohbete yazmayın.
```
keytool -genkeypair -v -keystore upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```
**Keystore'u ve şifresini kaybederseniz uygulamayı bir daha güncelleyemezsiniz.** Dosyanın bir kopyasını ve
şifreyi şifre yöneticinizde (ve ayrı bir yedekte) saklayın. Play App Signing'e kaydolursanız Google asıl
imzalama anahtarını saklar; bu dosya "upload key" olur ve kaybedilirse Google üzerinden sıfırlanabilir.

## 2. Yerelde imzalı derleme (isteğe bağlı)
`flutter_app/android/key.properties` (commit edilmez):
```
storeFile=upload-keystore.jks
storePassword=<şifre>
keyAlias=upload
keyPassword=<şifre>
```
`storeFile` yolu `flutter_app/android/` klasörüne göredir. Anahtar dosyasını bu klasöre koyup aşağıdaki komutu çalıştırın.
```
bash tool/build_release.sh appbundle
```

Komutu `flutter_app/` altında çalıştırın. İmzalı CI ve mağaza derlemeleri aynı betiği kullanır.
Depo değişkenlerinde `USTANOMI_API_BASE=https://ustanomi.com` ve Firebase istemci değerleri
`USTANOMI_FCM_PROJECT_ID`, `USTANOMI_FCM_SENDER_ID`, `USTANOMI_FCM_API_KEY`,
`USTANOMI_FCM_ANDROID_APP_ID` gereklidir. İmzasız iOS işi `USTANOMI_FCM_IOS_APP_ID` kullanır.
Firebase hizmet hesabı anahtarı uygulamaya eklenmez. Sunucu ortamı ve ödeme modu ayrıca doğrulanır.

## 3. CI'da imzalı AAB
GitHub → Settings → Secrets and variables → Actions → New repository secret:

| Secret | Değer |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 upload-keystore.jks` çıktısı (PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks"))`) |
| `ANDROID_KEYSTORE_PASSWORD` | keystore şifresi |
| `ANDROID_KEY_ALIAS` | `upload` |
| `ANDROID_KEY_PASSWORD` | anahtar şifresi |

Dördü de tanımlıysa "Android APK" işi APK'yı release anahtarıyla imzalar ve ayrıca
`ustanomi-flutter-android-aab` adlı artifact'ı üretir (Play Console'a yüklenecek dosya). Biri eksikse AAB
adımı atlanır. Fork'lardan gelen PR'lar secret'lara erişemez; onlar debug imzalı kalır.

## 4. İmzayı doğrulama
```
apksigner verify --verbose --print-certs app-release.apk
```
"CN=Android Debug" görünüyorsa paket debug anahtarıyla imzalıdır.
