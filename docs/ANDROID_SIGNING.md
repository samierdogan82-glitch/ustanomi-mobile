# Android release imzalama

Play Store yalnızca kendi anahtarınızla imzalı paket kabul eder. Anahtar repoda **yoktur** ve olmamalıdır;
`flutter_app/android/.gitignore` `key.properties`, `*.jks` ve `*.keystore` dosyalarını zaten dışarıda tutar.

`android/key.properties` yoksa release derlemesi debug anahtarıyla imzalanır (yerel `flutter run --release`
ve secret'sız CI çalışmaya devam eder). Bu paket Play'e yüklenemez.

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
`storeFile`, `flutter_app/android/` klasörüne göredir; keystore'u oraya koyun. Sonra:
```
flutter build appbundle --release --dart-define=USTANOMI_API_BASE=https://ustanomi.com --dart-define=APP_BUILD=1.0.0+1
```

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
keytool -printcert -jarfile app-release.apk
```
"CN=Android Debug" görünüyorsa paket debug anahtarıyla imzalıdır.
