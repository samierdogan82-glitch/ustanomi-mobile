-- 18+ gate and consent records. verify_otp.php refuses a sign-in unless the
-- client confirmed the user is an adult and accepted the current terms
-- version (includes/consent.php). Every acceptance is kept in user_consents
-- (one row per document) so a later version change can be proven; the users
-- columns hold the latest state for me.php's needsConsent.

ALTER TABLE users
  ADD COLUMN birth_date DATE NULL,
  ADD COLUMN age_confirmed_at DATETIME NULL,
  ADD COLUMN terms_version VARCHAR(16) NULL,
  ADD COLUMN terms_accepted_at DATETIME NULL;

CREATE TABLE IF NOT EXISTS user_consents (
  id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  doc_slug VARCHAR(40) NOT NULL,
  version VARCHAR(16) NOT NULL,
  accepted_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  ip VARCHAR(45) NULL,
  INDEX idx_consent_user_doc (user_id, doc_slug, accepted_at),
  CONSTRAINT fk_consent_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
