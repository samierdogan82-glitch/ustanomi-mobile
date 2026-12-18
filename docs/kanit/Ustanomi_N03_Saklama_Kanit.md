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
