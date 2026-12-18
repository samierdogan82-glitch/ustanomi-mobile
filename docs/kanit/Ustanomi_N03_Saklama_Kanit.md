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
