-- Sign in with Apple / Google: one row per provider account (provider_subject
-- is Apple's / Google's stable "sub"). A user created this way has no phone
-- (users.phone = '') and a placeholder or relay e-mail; api/apple_login.php
-- finds the user through this table, never through the e-mail.

CREATE TABLE IF NOT EXISTS user_identities (
  id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  provider ENUM('APPLE', 'GOOGLE') NOT NULL,
  provider_subject VARCHAR(255) NOT NULL,
  email VARCHAR(190) NULL,
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  last_login_at DATETIME NULL,
  UNIQUE KEY uq_identity_provider_subject (provider, provider_subject),
  INDEX idx_identity_user (user_id),
  CONSTRAINT fk_identity_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
