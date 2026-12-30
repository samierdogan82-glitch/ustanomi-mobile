# Ustanomi D-1812 Kanıtı (`M-1..M-5`, `K3-1..K3-5`, `D-1`, `D-3`, `D-4`)

- **Dal:** `ag/d-1812` (taban `13488c0` `ag/n03-parola`)
- **Tarih:** 2026-12-18

## Yapılan Düzeltmeler

### 1. Medya & Ödeme (`M-1..M-5`)
- **M-1 (Yüksek — 3DS WebView):** `payment_return.dart` ve `three_d_secure_screen.dart` başlangıç adresini `https://www.paytr.com/odeme/guvenli/...` ile sınırlı tutarken ana çerçeve banka ACS yönlendirmelerinde genel (localhost/IP dışı) HTTPS alan adlarına izin verir; dönüş denetimi `USTANOMI_API_BASE` yanında `USTANOMI_PUBLIC_BASE_URL` tabanını da kabul eder.
- **M-2 (Orta — EXIF Yönü):** `includes/safe-image.php` içindeki `apply_exif_orientation()` JPEG görselleri pikseller yeniden kodlanıp EXIF silinmeden önce yön etiketine (`Orientation 2..8`) göre döndürür.
- **M-3 (Orta — Sunucu Ön Koşulları):** `includes/health.php` (`health_media_capabilities()`) ve `api/health.php` yol/ikili sızdırmadan yalnız mantıksal `media: {imagesReady, videoReady, exifReady}` bilgisini döner.
  - CyberPanel G3 salt okunur denetimi (`lsphp83`): GD, JPEG, PNG, WebP, EXIF ve `exec` **etkin** (`disable_functions` boş); ancak `ffmpeg` ve `ffprobe` sunucuda **yok** (canlı video yükleme öncesi kurulum + OpenLiteSpeed `.htaccess` medya kuralı testi gerektirir).
- **M-4 (Düşük — O9):** `api/checkout.php:93`, `api/leads.php:186` ve `api/upload_document.php:41,76` içindeki uygulama `ADMIN` rolü sahiplik atlamaları kaldırıldı.
- **M-5 (Düşük — Medya İndeks & ffprobe):** `database/migrations/2027_01_16_d1812_media_indexes.sql` (`schema.sql` ile eşitlendi) ile `talent_posts` (`hls_dir`, `video_filename`, `poster_filename`) ve `talent_post_photos` (`filename, talent_post_id`) indeksleri eklendi. `probe_video()` (`includes/video-upload.php`) `proc_open` ile stderr'i stdout JSON'dan ayırdı (`2>&1` kaldırıldı).

### 2. K3 Dikey, Takvim, Atölye ve MariaDB (`K3-1..K3-5`)
- **K3-1:** `SERVICE_PROFESSIONS` ve Flutter `isKnownProfession()` ile katalog dışı/serbest metin meslekler reddedilir; `me.php` varsayılanı `'Tadilat & Dekorasyon'` yapıldı, `me_user_payload()` `professionMatched` döndürür, `api/admin/users.php?action=unmatched_professions` katalog dışı ustaları listeler. `ProfileEditScreen` ve `BecomeProScreen` katalog seçici (`ProfessionDropdown`) kullanır.
- **K3-2:** `includes/lead-schedule.php` (`LEAD_MAX_DURATION_SECONDS`) ve Flutter `LeadDraft.validate()` çok günlü randevulara 30 gün üst sınırı koydu.
- **K3-3:** `includes/payments/paytr_callback.php` (`paytr_fail_payment()`) başarısız veya süresi dolan `WORKSHOP` ödemesinde `lead_addresses` içindeki atölye adresi kopyasını siler (`CUSTOMER` adreslerine dokunmaz). *(Not: atölye/keşif yasal metin güncellemesi H1 hukukçu yanıtı beklemektedir.)*
- **K3-4 (MariaDB 10.11.19):** `cyberpanel` üzerindeki `10.11.19-MariaDB-log` örneğinde geçici tablolarla `CHECK` (redde `4025`), `GENERATED ALWAYS AS (NULLIF(phone, '')) STORED`, `UNIQUE KEY`, `REGEXP_REPLACE`, `COUNT(*) OVER`, `CAST(... COLLATE utf8mb4_unicode_ci)` ve `JSON_CONTAINS(..., JSON_QUOTE('Selçuklu'))` söz dizimleri doğrulandı; `tests/e2e/n03_auth_http.php` `3819`/`4025` CHECK kodlarını kabul edecek biçimde güncellendi. *(İzole G3 kopyasında tam migration tatbikatı dağıtım öncesi ayrı kapıdır.)*
- **K3-5:** `'Mobilya Montaj'` eş adı `'Özel Mobilya & İç Mimari'` listesinden çıkarıldı; Flutter kataloğundaki yinelenen `'Klima & Kombi'` kaldırılıp geriye dönük uyumlu takma ad haritasına alındı; `SERVICE_ALIASES` kök nedeni (`e()` sonrası JSON gidiş-dönüşü) kapatılıp `professionTitle` düzleştirildi; `WORKSHOP` modunda adresi olmayan kayıt reddedildi ve `HYBRID` ekranda uyarı gösterildi.

### 3. N03-DESTEK Kapanış Ekleri (`D-1`, `D-3`, `D-4`)
- **D-1:** `api/admin/users.php` `resolve_phone_review` (`release_phone`) öncesi `account_deletion_blocker()` çalıştırır; açık iş veya ödenmemiş hak ediş varsa `409` döner ve telefonu değiştirmez.
- **D-3:** `api/verify_otp.php` `PHONE_REVIEW_REQUIRED` döndürmeden önce `log_security_audit('PHONE_REVIEW_REQUIRED', 'LEAD_PHONE', substr($e164, -4), ...)` yazar.
- **D-4:** `includes/admin-rbac-policy.json` içine yalnız `["SUPER_ADMIN"]` için `"users.phone_review"` yetkisi eklendi (`api/admin/users.php`, `admin/admin-app.js` ve `docs/PHONE_REVIEW_RUNBOOK.md` güncellendi; `MODERATOR` 403 alır).

## Doğrulama (Yerel, D-1812 sonrası tam koşu)
- `php -l` (24 dosya): 0 hata
- `tests/php/*_test.php` (`pdo_sqlite` + `gd` + `exif`): **88/88 PASS**
- `node --test tests/*.test.mjs`: **75/75 PASS**
- `biome check .`: **41/41 temiz**
- `dart analyze`: **0 sorun** · `flutter test --no-pub`: **779/779 PASS**
- `tests/e2e/isolated.py` (MySQL 8.0.46 + FFmpeg): `n03_auth`, `pilot`, `payments`, `checkout_refund`, `appointment`, `job_completion` — **6/6 senaryo çıkış kodu 0 (tamamı PASS)**

### 4. Kapanış Ekleri (`ag/d1812-ek` — `D-6..D-9`, `P-1`, `P-2`)
- **D-6:** `api/verify_otp.php` tek eşleşmeli askıdaki hesabı (`user_is_suspended`) `PHONE_REVIEW_REQUIRED` öncesinde `OTP_LOGIN_SUSPENDED` ile reddeder; `api/admin/users.php` `resolve_phone_review` askıdaki hesaplarda (`is_suspended = 1`) `409 ACCOUNT_SUSPENDED` döner.
- **D-7 & D-2 notu:** `PHONE_REVIEW_RUNBOOK.md` ve `Ustanomi_N03_Destek_Kanit.md` kSupportEmail (`kvkk@ustanomi.com`) ile eşitlendi.
- **D-8:** `tests/e2e/n03_auth_http.php` tüm `resolve_phone_review` ret dallarını (`no CSRF`, `suspended`, `PHONE_ALREADY_VERIFIED`, `NO_PHONE_TO_RELEASE`, `USER_INACTIVE`, `ALREADY_VERIFIED`) ve `scripts/repair-otp-verified.php` CLI akışını (`dry-run` -> `--apply` -> yinelemeli tekrar, ham PII sızıntısız) izole MySQL 8.0.46 üzerinde gerçek `PHP_BINARY` alt süreciyle E2E sınar.
- **D-9:** `admin_public_user()` explicit `has_phone` döner; `admin-live-data.js` (`hasPhone`) ve `admin-app.js` telefonu olmayan hesapta `"İnceleme gerekli"` yerine `"Telefon yok"` gösterir ve aksiyon butonlarını gizler (`"ticket/arama"` -> `"destek/arama"`).
- **P-1 (G3 salt okunur denetim):** `cyberpanel` üzerindeki `testu_ustanomi` tablosunda `active_users = 0` ve `empty_phone = NULL` (`0` etkilenen satır) doğrulandı.
- **P-2:** `includes/admin-security.php` `admin_login_target()` içindeki `APP_KEY` / `DB_PASS` yedek anahtar düşüşü kaldırıldı.

### 5. `D-1812-B` Kapanışı (`ag/d1812-b` — `R-1`, `R-4..R-7`, `P-3`, `Q-1..Q-5`)
- **R-1:** `api/checkout.php` `requiresAction: true` yanıtına `returnBaseUrl` ekler; Flutter `CheckoutResult.fromJson` bunu `isPaymentReturnBase()` ile doğrulayıp `ThreeDSecureScreen(returnBaseUrl: r.returnBaseUrl)` içine geçirir (`offers_test.dart` ve `payment_return_test.dart` ile farklı API/dönüş tabanı doğrulandı).
- **R-4:** `api/me.php` ilk `pro_social_profiles` satırı oluşturulurken `professionTitle` zorunludur (`400`); sessiz `'Tadilat & Dekorasyon'` varsayılanı kaldırıldı (`k3_services_http.php` E2E doğrulaması).
- **R-5:** `tests/e2e/k3_services_http.php` içine ilçe dışı eşleşmeme adımı (`K3 Meram excluded outside coverage`) geri eklendi.
- **R-6:** `includes/profile.php` `me_user_payload()` katalog dışı eski `professionTitle` metinlerini `e()` ile kaçışlar (`profile_test.php`). `tests/php/profession_catalog_parity_test.php` PHP `SERVICE_PROFESSIONS` ile Dart `kProfessionClusters` arasında çift yönlü eşitliği doğrular.
- **R-7:** `includes/health.php` `health_find_binary()` kabuk çağırmadan `PATH` tarar (`health_test.php`); `api/escrow_jobs.php` ve `api/reviews.php` içindeki uygulama `ADMIN` dalları kaldırıldı (`n03_media_test.php`); `resolve_phone_review` engel iletisi yöneticiye uygun telefon serbest bırakma metnine çevrildi.
- **P-3 (BD-1 güncel):** `api/auth_kyc.php` kapalı `403 PILOT_OTP_ONLY` mezar taşı ucu olarak belgelendi (sıfır hesap sorgusu, parola denetimi veya oturum yazımı; CSRF ve `rate_limits` etkin; eski sıfırlama tokenları `S-4` `retention.php` kapsamındadır).
- **Q-1..Q-5:** `api/verify_otp.php` doğrulanmamış numarada askı gerekçesini gizler (`Q-1`); `scripts/repair-otp-verified.php` aday ve kilit sorgularında `is_suspended = 0` şartı arar (`Q-2`); `PHONE_REVIEW_RUNBOOK.md` askı bölümü ve `Ustanomi_N03_Destek_Kanit.md` yetki adı (`users.phone_review`) güncellendi (`Q-3`); `admin/admin-app.js` askıdaki hesapta telefon inceleme düğmelerini gizler (`Q-4`); `n03_auth_http.php` `CSRF_VALIDATION_FAILED`, `INVALID_RESOLUTION`, `USER_NOT_FOUND`, `INVALID_PHONE`, `Q-1` ve `Q-2` adımlarını E2E sınar (`Q-5`).
- **Doğrulama (`ag/d1812-b`):** `php -l` 291/291 temiz, PHP birim testleri **92/92 PASS** (`profession_catalog_parity_test.php` dahil), Node **75/75 PASS**, Biome **41/41 temiz**, `dart analyze` **0 sorun**, `flutter test` **780/780 PASS**, `isolated.py` **7/7 senaryo PASS** (`n03_auth`, `pilot`, `payments`, `checkout_refund`, `appointment`, `job_completion`, `payout_export`), `gitleaks` **0 sızıntı**. (`tests/e2e/lead_schedule_http.php` `R-7`/`O9` uyarınca uygulama `ADMIN` `escrow_jobs` için `403` bekleyecek biçimde güncellendi.)
