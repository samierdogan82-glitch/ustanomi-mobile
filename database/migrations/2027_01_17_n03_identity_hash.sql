-- N03-SAKLAMA S-1: Track version of TCKN / VKN hash (1 = legacy unsalted SHA-256, 2 = keyed HMAC-SHA256).
ALTER TABLE user_kyc_identities
  ADD COLUMN tckn_hash_v TINYINT UNSIGNED NOT NULL DEFAULT 1 AFTER tckn_sha256;

ALTER TABLE pro_payout_profiles
  ADD COLUMN tax_id_hash_v TINYINT UNSIGNED NOT NULL DEFAULT 1 AFTER tax_id_hash;
