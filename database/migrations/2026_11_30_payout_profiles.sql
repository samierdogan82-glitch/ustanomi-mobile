-- Pro payout profile (includes/payout.php, api/pro_payout_profile.php): the
-- legal name (unvan / ad soyad), a SHA-256 of the TCKN or VKN and the IBAN
-- encrypted with AES-256-GCM under USTANOMI_PAYOUT_KEY (12-byte nonce +
-- 16-byte tag + ciphertext). Only iban_masked / iban_last4 are ever returned.
-- A pro may bid (api/pro_offers.php) only with a READY or ACTIVE row.
--
-- Relation to sub_merchants: that legacy table (plaintext iban, seeded
-- sub_merchant_key) is left untouched and no longer read by the offer flow.
-- pro_offers.sub_merchant_id now comes from pro_payout_profiles.sub_merchant_key
-- once a payment provider onboarded the pro (provider IYZICO/PAYTR, Package 3);
-- while provider is NONE the old 'IYZ-SM-<user id>' placeholder is kept.
CREATE TABLE IF NOT EXISTS pro_payout_profiles (
  user_id INT UNSIGNED PRIMARY KEY,
  legal_name VARCHAR(150) NOT NULL,
  tax_id_hash CHAR(64) NOT NULL,
  iban_encrypted VARBINARY(255) NOT NULL,
  iban_masked VARCHAR(34) NOT NULL,
  iban_last4 CHAR(4) NOT NULL,
  provider ENUM('NONE', 'IYZICO', 'PAYTR') NOT NULL DEFAULT 'NONE',
  sub_merchant_key VARCHAR(64) NULL,
  status ENUM('DRAFT', 'READY', 'PROVIDER_PENDING', 'ACTIVE', 'REJECTED') NOT NULL DEFAULT 'READY',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  INDEX idx_payout_tax_hash (tax_id_hash),
  CONSTRAINT fk_payout_profile_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
