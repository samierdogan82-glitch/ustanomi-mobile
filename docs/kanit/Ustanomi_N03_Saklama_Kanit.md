# Ustanomi N03-SAKLAMA Kanıtı (`S-1..S-5`)

- **Dal Zinciri:** `ag/d1812-ek` -> `ag/n03-saklama-s1..s5`
- **Tarih:** 2026-12-18
- **Kapsam:** KVKK saklama, imha ve yedek şifreleme paketi (tüm değişiklikler yerel; canlı sunucuya/CyberPanel'e push/migration uygulanmadı).

## S-1 (`ag/n03-saklama-s1`) — TCKN/VKN Anahtarlı HMAC-SHA256 (`O8`)
- `includes/identity-hash.php`: `USTANOMI_ID_HASH_KEY` (base64 kodlu 32 bayt; eksik/geçersizse fail-closed `503 IDENTITY_HASH_KEY_MISSING`) ile `identity_hash()` (`hash_hmac('sha256', ...)`, sürüm `2`), `identity_legacy_hash()` (v1 okuma uyumluluğu) ve `identity_upgrade_v1_rows()` eklendi.
- `includes/kyc.php` (`tckn_hash`) ve `includes/payout.php` (`tax_id_hash`) yeni yardımcıya bağlandı; `api/me.php` (`become_pro`) ve `api/pro_payout_profile.php` v1/v2 geçişi bozmadan `tckn_hash_v = 2` / `tax_id_hash_v = 2` yazar.
- `database/migrations/2027_01_17_n03_identity_hash.sql` + `database/schema.sql` eşitlendi (`tckn_hash_v`, `tax_id_hash_v` varsayılan `1`).
- `scripts/upgrade-identity-hash.php`: varsayılanı dry-run, `--apply --input=<json>` ile ham TCKN/VKN doğrulayarak v1 -> v2 yükselten ve PII basmayan CLI aracı eklendi.
- `tests/php/kyc_test.php`, `tests/php/payout_test.php`, `tests/php/identity_hash_upgrade_test.php` ve `tests/e2e/isolated.py` (`USTANOMI_ID_HASH_KEY` ephemereal test anahtarı) güncellendi.

## S-2 (`ag/n03-saklama-s2`) — Eski `sub_merchants` Tablosunun Kaldırılması (`O6`)
- `cyberpanel` G3 salt okunur denetiminde (`testu_ustanomi`) `sub_merchants_rows = 0` ve `sub_merchants_fk_refs = 0` doğrulandı.
- `database/migrations/2027_01_18_drop_sub_merchants.sql` (`DROP TABLE IF EXISTS sub_merchants;`) eklendi; `database/schema.sql` içindeki kullanılmayan `CREATE TABLE IF NOT EXISTS sub_merchants` tanımı kaldırıldı ve yorum güncellendi (`pro_payout_profiles` açıklaması korundu).
- `scripts/master-pro-audit.mjs` içinden `"sub_merchants"` beklentisi kaldırıldı; `tests/php/n03_auth_test.php` içine şema + migration doğrulaması eklendi.

## S-3 (`ag/n03-saklama-s3`) — Sınıf A Hesap Silme İmha Kapsamı (`O4`)
- `includes/account-deletion.php` (`account_deletion_statements()` ve `account_deletion_files()`) genişletildi:
  - `uploaded_documents` temizliğine `MEB_MYK_CERTIFICATE` eklendi.
  - Yalnızca ödenmemiş taleplere ait (`service_request_id IS NULL` ve `leads.assigned_job_id IS NULL`) `LEAD_PHOTO` kayıtları ve disk dosyaları, `lead_addresses` satırları ve `leads.details` metni silinir/temizlenir.
  - Ödenmiş işlere bağlı `leads` (`details`), `lead_addresses`, `LEAD_PHOTO`, `service_requests`, `escrow_transactions`, `ledger_transactions`, `user_consents` ve `users` anonim kimliği korunur.
- `tests/php/account_deletion_test.php` sıra beklentisi ve SQLite davranış testiyle (ödenmiş vs ödenmemiş ayrımı) doğrulandı.

## S-4 (`ag/n03-saklama-s4`) — Saklama Süresi & Periyodik İmha Motoru (`O5`)
- `includes/retention.php`: 8 geçici sınıf için toplu (`LIMIT`) temizlik ve dry-run sayacı eklendi (`rate_limits` 7g, `password_reset_tokens` 30g, `auth_sessions` 90g, `admin_sessions` 90g, `crash_reports` 90g, sahipsiz `dm_media_uploads` + disk 7g, `security_audit_logs` 730g, `uploads/_removed/` 30g; symlink atlama ve boş alt dizin budama korumalı; defter/emanet/iş/kullanıcı/onay tablolarına dokunmaz).
- `scripts/retention-purge.php`: CLI-only, varsayılan dry-run, `--apply --batch=500` ile PII sızdırmadan sınıf özetleri ve `RETENTION_PURGE` audit kaydı üretir.
- `tests/php/retention_test.php`: SQLite + geçici disk üzerinde tüm 8 sınıf, dry-run/apply/idempotency ve korumalı tablo/symlink sınırları doğrulandı.

## S-5 (`ag/n03-saklama-s5`) — Yedeklerde `age` Akış Şifrelemesi (`O7`)
- `scripts/backup.sh` ve `scripts/restore.sh`: `BACKUP_AGE_RECIPIENT` / `BACKUP_AGE_RECIPIENT_FILE` ile diske şifresiz `.sql` / `.tar.gz` bırakmadan `mysqldump | gzip | age` ve `tar | age` boru şifrelemesi eklendi; `BACKUP_OFFSITE` açıkken alıcı anahtarı yoksa fail-closed durur. Geri yükleme (`restore.sh`) `.age` akışını `BACKUP_AGE_IDENTITY` ile açar ve eski `.sql.gz`/`.tar.gz` yedeklerle geriye dönük uyumludur.
- `docs/DEPLOY_CYBERPANEL.md` (`age` + `USTANOMI_ID_HASH_KEY` + `retention-purge.php` zamanlaması) ve `docs/OPEN_SOURCE_RADAR.md` (`FiloSottile/age`, BSD-3-Clause) güncellendi.
- CyberPanel ön kontrolü (`which age`): sunucuda `age` kurulu değildir (`no age`); sahip onayı olmadan kurulmadı.
- `tests/php/backup_encryption_test.php` eklendi.

## Tam Doğrulama (`ag/n03-saklama-s5` Üzerinde)
- `php -l` (`api/`, `includes/`, `scripts/`, `tests/`): **290 dosya temiz (0 hata)**
- `tests/php/*_test.php` (`pdo_sqlite` + `gd` + `exif`): **91/91 dosya PASS** (yeni `identity_hash_upgrade_test.php`, `retention_test.php`, `backup_encryption_test.php` ve güncellenen `kyc_test.php`, `payout_test.php`, `account_deletion_test.php`, `n03_auth_test.php` dahil)
- `node --test tests/*.test.mjs`: **75/75 PASS**
- `biome check .`: **41/41 temiz**
- `dart analyze` (`flutter_app/`): **0 sorun**
- `tests/e2e/isolated.py` (MySQL 8.0.46 + FFmpeg): `n03_auth`, `pilot`, `payments`, `checkout_refund`, `appointment`, `job_completion`, `payout_export` — **7/7 senaryo PASS**
- `gitleaks detect --no-git --source . --redact`: **0 sızıntı**

## Düzeltme Turu (`ag/n03-saklama-duzeltme` — `SD-1..SD-7`, `BD-1..BD-3`)
- **SD-1 (S-4):** `scripts/retention-purge.php` içinde tanımsız `upload_root_dir()` kaldırılıp `retention_uploads_root()` eklendi; canlı `PHP_BINARY` CLI ile MySQL üzerinde doğrulandı.
- **SD-2 (S-1):** `includes/identity-hash.php` §2.2 zincirli HMAC'e (`identity_hash(raw) = identity_hash_upgrade(identity_hash_v1(raw))`) geçti; `scripts/upgrade-identity-hash.php` düz metin `--input=` dosyası olmadan doğrudan veritabanı içi `v1 -> v2` yükseltme yapar, UNIQUE çakışmada `collision_user_ids` ile durur.
- **SD-3 (S-3):** `includes/account-deletion.php` Sınıf A(a) müşteri taleplerindeki **tüm** `lead_addresses` satırlarını ve A(b) ustanın atandığı `WORKSHOP` adres kopyalarını hesap silme anında siler (önceki "ödenmiş `lead_addresses` korunur" ifadesi düzeltildi; ödenmiş `leads.details` ve `LEAD_PHOTO` Sınıf B süresine kadar korunur).
- **SD-4 (S-4):** `RETENTION_DAYS` §2.5 ile eşitlendi (`security_audit_logs` 730, `admin_sessions` 30, `auth_sessions` 60, `password_reset_tokens` 30, `rate_limits` 1, `crash_reports` 90, `dm_media_orphans` 1, `quarantine_media` 30, `lead_addresses` 30, Sınıf B `deleted_job_records` 1095); `DEPLOY_CYBERPANEL.md` cron sırası yedekten sonraya (`03:15` yedek → `04:15` yorumda/onay sonrası `--apply`) alındı.
- **SD-5 (S-4):** `includes/media-quarantine.php` `quarantine_uploads()` taşıma sonrası dosya ve HLS alt dosyalarını `touch()` eder; 30 gün sayacı kaldırma anından başlar.
- **SD-6 (S-5):** `scripts/backup.sh` alıcı anahtarı veya `age` yokken hiçbir dosya yazmadan fail-closed çıkar (`BACKUP_ALLOW_PLAINTEXT` kaldırıldı).
- **SD-7:** `DEPLOY_CYBERPANEL.md` env şablonuna `USTANOMI_ID_HASH_KEY` eklendi; `tests/e2e/n03_saklama_http.php` (izole MySQL 8.0.46) ve `tests/php_db/n03_saklama_db_test.php` eklendi. *(Not: yerelde `age` ikilisi kurulu olmadığı için gerçek şifreli yedek/geri yükleme döngüsü CI veya G3 Linux ortamında ayrıca çalıştırılmalıdır.)*
- **BD-1..BD-3:** `api/auth_kyc.php` başlığı düzeltildi (`BD-1`); `api/b2b_proforma_tender.php:39,164` uygulama `ADMIN` dalları kaldırıldı ve `n03_media_test.php` tüm `api/*.php` dosyalarını tarar (`BD-2`); `includes/video-upload.php` ile `includes/health.php` aynı kabuksuz `health_locate_binary()` yardımcısını paylaşır (`BD-3`).
- **Doğrulama (`ag/n03-saklama-duzeltme`):** `php -l` **293/293** temiz, PHP birim testleri **92/92 PASS** (`pdo_sqlite` + `gd` + `exif`), `bash -n` iki yedek betiğinde temiz, Node **75/75 PASS**, Biome **41/41 temiz**, `isolated.py` **8/8 senaryo PASS** (`n03_saklama`, `n03_auth`, `pilot`, `payments`, `checkout_refund`, `appointment`, `job_completion`, `payout_export`), `gitleaks` **0 sızıntı**. *(Yerelde `age` ikilisi olmadığı için canlı şifreleme/çözme döngüsü Linux/CI veya G3 üzerinde çalıştırılacaktır.)*


## D-1912-B Kapanış Turu (`ag/d1912-b`, taban `c41713f`)

- **ND-1 (`backup_restore_age_test.php` + CI + belge):** `tests/e2e/backup_restore_age_test.php` eklendi (alıcısız fail-closed, çakışan `HOME/.my.cnf` ile gerçek `backup.sh`/`restore.sh`, sıfır düz metin `.gz`/`.tar.gz`, düz metinde canary olmaması, `manifest.txt` ve dosya doğrulaması, 1 bayt bozuk arşivde `sha256sum -c` reddi). `tests/e2e/isolated.py --scenario backup_restore` eklendi. `.github/workflows/php-api.yml` içinde `age` kurulumu, `USTANOMI_ID_HASH_KEY` ve `USTANOMI_REQUIRE_AGE=1` ile E2E adımı eklendi. `docs/DEPLOY_CYBERPANEL.md` içine çevrimdışı `age-keygen -o ustanomi-backup-age.key` adımı eklendi.
- **ND-2 (belge notu):** `docs/DEPLOY_CYBERPANEL.md` içine `e2c2b53..eb76304` ara sürümlerinin hiçbir ortama kurulmaması gerektiği (uyumsuz v2 TCKN/VKN özeti; kurulmuş ve `tckn_hash_v=2` yazılmışsa yeniden KYC gerekir) açıkça işlendi.
- **ND-3 (Sami Bey kararı, 19.12.2026 — iki taraf da):** Müşteri veya ustadan herhangi biri silinmişse 1095 gün sonunda iki tarafa ait metin ve kanıt dosyaları boşaltılır; mali/fatura satırları korunur. Davranış değişmedi; kural `includes/retention.php` başlık yorumuna yazıldı. Süre ve aydınlatma metni yansıması hukukçu (`H8`) teyidine bağlıdır.
- **ND-4 (`n03_saklama_db_test.php` + `n03_saklama_http.php`):** `tests/php_db/n03_saklama_db_test.php` gerçek MySQL S-1 (`identity_upgrade_v1_rows` + idempotent), S-3 (`account_delete_now` + `account_deletion_finish`: ödenmemiş talep, tamamlanmış iş, atölye A(b) adresi, `MEB_MYK_CERTIFICATE`, ilgisiz kullanıcı korunması) ve S-4 (10 kuralın her biri için 1 eski + 1 taze, kuru çalıştırma → `--apply` → 2. çalıştırma `total=0`) testine yükseltildi. `tests/e2e/n03_saklama_http.php` kalan 6 geçici sınıfı da ekleyerek **10/10** sınıfı uçtan uca sınadı.
- **ND-5 (`ffprobe` tek yardımcı):** `includes/health.php` içine `health_locate_ffprobe()` eklendi (`USTANOMI_FFPROBE` → `ffmpeg` yanındaki dosya → `PATH`; geçersiz açık env `null` döner). `/api/health.php` ve `includes/video-upload.php` `ffprobe_binary()` aynı yardımcıyı kullanıyor; `tests/php/health_test.php` 4 öncelik senaryosunu doğruluyor.
- **ND-6 (`--defaults-file`):** `scripts/backup.sh` (`:95,104,108`) ve `scripts/restore.sh` (`:73,85,88`) içinde tüm 6 `--defaults-extra-file="$CNF"` çağrısı `--defaults-file="$CNF"` (ilk argüman) yapıldı; `CR=0` (saf LF). `tests/php/backup_encryption_test.php` bu kuralı ve `age-keygen`/`ND-2` belge notlarını denetler.
- **Ek gerçek hata giderildi (`includes/account-deletion.php`):** `n03_saklama_db_test.php` sırasında `account_delete_upload_files()` ve `account_deletion_finish()` işlevlerinin `USTANOMI_UPLOAD_ROOT` yerine sabit `uploads/` kullandığı yakalandı; ikisi de isteğe bağlı `$uploadRoot` + `USTANOMI_UPLOAD_ROOT` uyumlu hale getirildi.
- **CI profil düzeltmesi (`.github/workflows/php-api.yml`):** `db-tests` işi `ustanomi_test_ci` + `../.ustanomi-profile` (`test`) + `USTANOMI_ENV=test` + `USTANOMI_UPLOAD_ROOT=$PWD/uploads` + `USTANOMI_PAYMENT_PROVIDER=fake` + `USTANOMI_SMS_PROVIDER=fake` ile hizalandı (`payout_test_mode()` / `runtime-environment.php` uyumu).

### Doğrulama Komutları ve Çıktıları (`ag/d1912-b`, yerel)
- `bash -n` (`backup.sh`, `restore.sh`, `server-deploy.sh`, `run-all.sh`): **4/4 temiz**, `CR=0`.
- `php -l` (`api/`, `includes/`, `scripts/`, `tests/`): **294/294 temiz**, `BOM_FAIL=0` (sonrasında düzenlenen `includes/account-deletion.php` ve `tests/php_db/n03_saklama_db_test.php` tekrar `php -l` temiz).
- PHP birim testleri (`pdo_sqlite` + `gd` + `exif`): **92/92 PASS** (`backup_encryption_test.php`: `SKIP: age binary not installed locally`, Windows'ta beklenen; `account_deletion_test.php` düzeltme sonrası tekrar `All tests passed.`).
- Node (`node --test tests/*.test.mjs`): **75/75 PASS** · Biome (`biome check .`): **41/41 temiz** · Gitleaks (`detect --no-git`): **0 sızıntı**.
- `isolated.py` (geçici MySQL 8.0.46 + FFmpeg):
  - `backup_restore`: `EXIT=0` (`PASS isolated MySQL schema`, **`SKIPPED: age binary not available`** — gerçek `age` koşusu Linux CI veya G3 üzerinde).
  - `n03_saklama`: `EXIT=0` (`36` PASS satırı, **10/10** saklama sınıfı).
  - `n03_auth`: `EXIT=0` (`74` PASS satırı) · `pilot`: `EXIT=0` (`371` PASS satırı).
- `bash tests/php_db/run-all.sh` (birebir CI `ustanomi_test_ci` izole test profili): **`passed: 30  skipped: 4  failed: 0`** (`RUN_ALL_EXIT=0`; `PASS  n03_saklama_db_test.php`, `PASS  t1_checkout_refund_test.php`). Atlanan 4 test: `avatar_upload_test.php`, `business_admin_test.php`, `dispute_four_eyes_test.php`, `g7_dashboard_revenue_test.php` (mevcut koşullu atlamalar).
- **Sınır:** Yalnız yerel commit; push, PR, G3/canlı sunucu işlemi ve cron etkinleştirmesi yapılmadı.
