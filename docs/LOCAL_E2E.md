# Yerel uçtan uca doğrulama (MySQL + PHP + Flutter web)

Yalnız bu makine. Canlı sunucuya, canlı veritabanına bağlanmaz.

## Ortam
- MySQL 8.0.46: `C:\Projeler\mysql-8.0.46-winx64`, veri `C:\Projeler\mysql-data-local-test`,
  yalnız `127.0.0.1:3307` (bkz. `PHP_MYSQL_LOCAL_SETUP_PLAN.md`). Kimlik bilgileri
  depodaki `ustanomi.env` içinde (git dışı); sohbete/koda yazılmaz.
- Test veritabanları: `ustanomi_e2e` (temiz kurulum: `schema.sql`),
  `ustanomi_upgrade_check` (önce `master` şeması, sonra bu dalın migration'ları).
  `ustanomi_db`'ye dokunulmaz.

## Migration
```
USTANOMI_ENV_FILE=C:/Projeler/ustanomi-mobile/ustanomi.env DB_NAME=ustanomi_e2e php scripts/migrate.php
```

## Sunucu (uygulama + API aynı kökenden, çerez tarayıcıda kalır)
```
flutter build web --profile --dart-define=USTANOMI_API_BASE=http://127.0.0.1:8766 --output ../web_preview_local
USTANOMI_ENV_FILE=... DB_NAME=ustanomi_e2e USTANOMI_REVIEW_PHONES=<yerel test numaraları> USTANOMI_REVIEW_OTP=<yerel kod> \
  php -d session.save_path=C:/Projeler/.tmp/php-sessions -S 127.0.0.1:8766 -t . scripts/dev-router.php
```
`scripts/dev-router.php` `.htaccess` yasaklarını taklit eder (`uploads/stories_private`, kod dosyaları).
Port 8090 bu makinede dinlenemedi (Windows izin hatası); 8766 kullanılır.

## HTTP testi (öne çıkanlar)
```
E2E_BASE=http://127.0.0.1:8766 E2E_PHONES=<4 numara> E2E_OTP=<kod> E2E_TMP=C:/Projeler/.tmp \
  DB_NAME=ustanomi_e2e php -d extension=curl tests/e2e/story_highlights_http.php
```
`send_otp` IP başına 5/5 dk sınırlıdır; art arda çalıştırmada 429 alınırsa 5 dk beklenir.

## Ders
- Web'de PHP oturum çerezi HttpOnly; uygulama göremez. `ApiAuthRepository.currentUser` web'de yerel çerez kontrolü yapmaz, sunucuya sorar (önceden sayfa yenilenince oturum düşüyordu).
