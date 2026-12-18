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
